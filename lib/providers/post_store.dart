import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../models/recyclable_post.dart';
import '../services/firebase_service.dart';

/// Firestore-backed store for posts, offers, notifications, messages, and
/// Suki contacts. Lists are UI caches; Firestore is the durable source of
/// truth and snapshot listeners keep them current.
class PostStore extends ChangeNotifier {
  final List<RecyclablePost> _posts = [];
  final List<AppNotification> _notifications = [];
  final List<SukiContact> _suki = [];
  final List<PostMessage> _messages = [];
  final List<DirectMessage> _directMessages = [];
  final Set<String> _providers = {};
  String _username = '';
  final List<StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>
  _postSubscriptions = [];
  final Map<String, StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>
  _offerSubscriptions = {};
  final Map<
    String,
    List<StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>
  >
  _messageSubscriptions = {};
  final Map<String, Map<String, List<PostMessage>>> _messageSnapshots = {};
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
  _notificationSubscription;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
  _directConversationSubscription;
  final Map<
    String,
    List<StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>
  >
  _directMessageSubscriptions = {};
  final Map<String, Map<String, List<DirectMessage>>> _directMessageSnapshots =
      {};
  final Map<String, Set<String>> _postSourceIds = {};
  final Set<String> _privateDetailLoads = {};
  int _nextId = 0;

  FirebaseFirestore get _db => FirebaseService.db;
  String? get _uid => FirebaseAuth.instance.currentUser?.uid;

  String newId(String prefix) =>
      '$prefix-${DateTime.now().microsecondsSinceEpoch}-${_nextId++}';

  List<RecyclablePost> forHousehold(String username) =>
      _posts.where((p) => p.householdUsername == username).toList();

  List<RecyclablePost> openPosts() =>
      _posts.where((p) => p.status == PostStatus.posted).toList();

  List<RecyclablePost> acceptedFor(String username) => _posts
      .where(
        (p) =>
            p.collectorUsername == username && p.status == PostStatus.accepted,
      )
      .toList();

  List<RecyclablePost> offeredBy(String username) => _posts
      .where((p) => p.offers.any((o) => o.collectorUsername == username))
      .toList();

  List<RecyclablePost> historyFor(String username) => _posts
      .where((p) => p.collectorUsername == username && p.status.isClosed)
      .toList();

  List<RecyclablePost> postsForUser(String username) => _posts
      .where(
        (p) =>
            p.householdUsername == username ||
            p.collectorUsername == username ||
            p.offers.any((o) => o.collectorUsername == username),
      )
      .toList();

  RecyclablePost? postById(String id) {
    for (final post in _posts) {
      if (post.id == id) return post;
    }
    return null;
  }

  List<AppNotification> notificationsFor(String username) =>
      _notifications.where((n) => n.toUsername == username).toList()
        ..sort((a, b) => b.sentAt.compareTo(a.sentAt));

  int unreadFor(String username) =>
      _notifications.where((n) => n.toUsername == username && !n.read).length;

  Future<String?> addPost(RecyclablePost post) async {
    final uid = _uid;
    if (uid == null) return 'Your session has expired. Please log in again.';
    post.householdUid = uid;
    post.privateDetailsLoaded = true;
    _posts.add(post);
    try {
      await _savePost(post);
    } catch (error) {
      _posts.remove(post);
      notifyListeners();
      return 'Could not save your post. Please try again. $error';
    }

    // Every approved collector and junk shop is notified for every post.
    // The old implementation only notified the in-memory providers and only
    // when highValue was true, which made notifications incomplete and late.
    unawaited(_notifyAllProviders(post));
    notifyListeners();
    return null;
  }

  Future<String?> migrateLegacyPostsForCurrentHousehold() async {
    final uid = _uid;
    if (uid == null) return 'Your session has expired. Please log in again.';
    final legacyPosts = _posts
        .where(
          (post) => post.householdUid == uid && post.requiresPrivacyMigration,
        )
        .toList();
    if (legacyPosts.isEmpty) return null;
    if (legacyPosts.any((post) => !post.privateDetailsLoaded)) {
      return 'Wait for your existing pickup details to finish loading, then try again.';
    }

    try {
      for (var start = 0; start < legacyPosts.length; start += 200) {
        final batch = _db.batch();
        final end = start + 200 < legacyPosts.length
            ? start + 200
            : legacyPosts.length;
        for (final post in legacyPosts.sublist(start, end)) {
          final postRef = _db.collection('posts').doc(post.id);
          final privateRef = postRef.collection('private').doc('details');
          batch.set(privateRef, {
            'householdName': post.householdName,
            'householdPhone': post.householdPhone,
            'latitude': post.location.latitude,
            'longitude': post.location.longitude,
            'address': post.address,
            'updatedAt': FieldValue.serverTimestamp(),
          });
          batch.update(postRef, {
            'schemaVersion': 2,
            'anonymous': post.anonymous,
            'householdName': post.anonymous
                ? 'Anonymous household'
                : 'Household',
            'areaLabel': 'Approximate pickup area',
            'approxLatitude': post.approxLocation.latitude,
            'approxLongitude': post.approxLocation.longitude,
            'householdPhone': FieldValue.delete(),
            'latitude': FieldValue.delete(),
            'longitude': FieldValue.delete(),
            'address': FieldValue.delete(),
          });
        }
        await batch.commit();
      }
      for (final post in legacyPosts) {
        post.requiresPrivacyMigration = false;
        post.privateDetailsLoaded = true;
      }
      notifyListeners();
      return null;
    } catch (error) {
      return 'Could not secure existing posts. Please try again. $error';
    }
  }

  Future<void> _notifyAllProviders(RecyclablePost post) async {
    final senderUid = _uid;
    if (senderUid == null) return;
    try {
      final providers = await _db
          .collection('users')
          .where('role', whereIn: ['collector', 'junkShop'])
          .where('status', isEqualTo: 'approved')
          .get();
      for (final provider in providers.docs) {
        if (provider.id == senderUid) continue;
        final data = provider.data();
        final username = data['username'] as String?;
        if (username == null || username.isEmpty) continue;
        await _saveNotificationForUid(
          provider.id,
          username,
          'New ${post.material} post is available. You may send an offer.',
          postId: post.id,
          fromUid: senderUid,
        );
      }
    } catch (_) {
      // The post is already durable. The retry on the next authenticated
      // session will complete provider notification fan-out if needed.
    }
  }

  void registerProvider(String username) {
    if (username.trim().isNotEmpty) _providers.add(username);
  }

  List<PostMessage> messagesFor(String postId, String username) =>
      _messages
          .where(
            (m) =>
                m.postId == postId &&
                (m.fromUsername == username || m.toUsername == username),
          )
          .toList()
        ..sort((a, b) => a.sentAt.compareTo(b.sentAt));

  String? sendMessage({
    required RecyclablePost post,
    required String fromUsername,
    required String fromName,
    required String text,
    String? recipientUsername,
  }) {
    if (post.status != PostStatus.accepted) {
      return 'Messaging becomes available after an offer is accepted.';
    }
    final acceptedUsername = post.acceptedOffer?.collectorUsername;
    if (fromUsername != post.householdUsername &&
        fromUsername != acceptedUsername) {
      return 'Only the household and accepted provider can use this conversation.';
    }
    final clean = text.trim();
    if (clean.isEmpty) return 'Message cannot be empty.';
    final toUsername =
        recipientUsername ??
        (fromUsername == post.householdUsername
            ? post.collectorUsername
            : post.householdUsername);
    if (toUsername == null || toUsername.isEmpty) {
      return 'Send an offer first so the household can identify the provider.';
    }
    _messages.add(
      PostMessage(
        id: newId('message'),
        postId: post.id,
        fromUsername: fromUsername,
        fromName: fromName,
        toUsername: toUsername,
        text: clean,
      ),
    );
    unawaited(_savePostMessage(_messages.last));
    _notify(
      toUsername,
      'New message from $fromName about ${post.material}.',
      postId: post.id,
    );
    notifyListeners();
    return null;
  }

  Future<String?> sendPostPhotoMessage({
    required RecyclablePost post,
    required String fromUsername,
    required String fromName,
    required Uint8List bytes,
    String? recipientUsername,
  }) async {
    if (post.status != PostStatus.accepted) {
      return 'Messaging becomes available after an offer is accepted.';
    }
    final acceptedUsername = post.acceptedOffer?.collectorUsername;
    if (fromUsername != post.householdUsername &&
        fromUsername != acceptedUsername) {
      return 'Only the household and accepted provider can use this conversation.';
    }
    final toUsername =
        recipientUsername ??
        (fromUsername == post.householdUsername
            ? acceptedUsername
            : post.householdUsername);
    if (toUsername == null || toUsername.isEmpty) {
      return 'The accepted provider could not be identified.';
    }
    final message = PostMessage(
      id: newId('message'),
      postId: post.id,
      fromUsername: fromUsername,
      fromName: fromName,
      toUsername: toUsername,
      text: '',
    );
    try {
      await _savePostMessage(message, photoBytes: bytes);
      _messages.add(message);
      _notify(
        toUsername,
        'New photo from $fromName about ${post.material}.',
        postId: post.id,
      );
      notifyListeners();
      return null;
    } catch (error) {
      return 'Could not upload the photo. Please try again. $error';
    }
  }

  List<DirectMessage> directMessagesFor(
    String username,
    String otherUsername,
  ) =>
      _directMessages
          .where(
            (m) =>
                (m.fromUsername == username && m.toUsername == otherUsername) ||
                (m.fromUsername == otherUsername && m.toUsername == username),
          )
          .toList()
        ..sort((a, b) => a.sentAt.compareTo(b.sentAt));

  Set<String> directContactsFor(String username) => _directMessages
      .where((m) => m.fromUsername == username || m.toUsername == username)
      .map((m) => m.fromUsername == username ? m.toUsername : m.fromUsername)
      .toSet();

  String? sendDirectMessage({
    required String fromUsername,
    required String fromName,
    required String toUsername,
    required String text,
  }) {
    final clean = text.trim();
    if (clean.isEmpty) return 'Message cannot be empty.';
    if (fromUsername == toUsername) return 'You cannot message yourself.';
    _directMessages.add(
      DirectMessage(
        id: newId('direct-message'),
        fromUsername: fromUsername,
        fromName: fromName,
        toUsername: toUsername,
        text: clean,
      ),
    );
    unawaited(_saveDirectMessage(_directMessages.last));
    _notify(toUsername, 'New message from $fromName.');
    notifyListeners();
    return null;
  }

  Future<String?> sendDirectPhotoMessage({
    required String fromUsername,
    required String fromName,
    required String toUsername,
    required Uint8List bytes,
  }) async {
    if (fromUsername == toUsername) return 'You cannot message yourself.';
    final message = DirectMessage(
      id: newId('direct-message'),
      fromUsername: fromUsername,
      fromName: fromName,
      toUsername: toUsername,
      text: '',
    );
    try {
      await _saveDirectMessage(message, photoBytes: bytes);
      _directMessages.add(message);
      _notify(toUsername, 'New photo from $fromName.');
      notifyListeners();
      return null;
    } catch (error) {
      return 'Could not upload the photo. Please try again. $error';
    }
  }

  Future<void> markPostMessagesRead(String postId) async {
    final uid = _uid;
    if (uid == null) return;
    final snapshot = await _db
        .collection('conversations')
        .doc(postId)
        .collection('messages')
        .where('toUid', isEqualTo: uid)
        .where('read', isEqualTo: false)
        .get();
    final batch = _db.batch();
    for (final doc in snapshot.docs) {
      batch.update(doc.reference, {'read': true});
    }
    if (snapshot.docs.isNotEmpty) await batch.commit();
    for (final message in _messages.where(
      (m) => m.postId == postId && m.toUsername == _username,
    )) {
      message.read = true;
    }
    notifyListeners();
  }

  Future<String?> sendOffer(
    RecyclablePost post, {
    required String collectorUsername,
    required String collectorName,
    required String collectorPhone,
    required bool isJunkShop,
    required double amount,
    required String unit,
    String message = '',
  }) async {
    if (post.status != PostStatus.posted) return 'This post is no longer open.';
    if (post.offerBy(collectorUsername) != null) {
      return 'You already sent an offer.';
    }
    post.offers.add(
      PriceOffer(
        id: newId('offer'),
        postId: post.id,
        collectorUsername: collectorUsername,
        collectorName: collectorName,
        collectorPhone: collectorPhone,
        isJunkShop: isJunkShop,
        providerUid: _uid,
        amount: amount,
        unit: unit,
        message: message,
      ),
    );
    final offer = post.offers.last;
    try {
      await _saveOffer(post, offer);
    } catch (error) {
      post.offers.remove(offer);
      notifyListeners();
      return 'Could not save your offer. Please try again. $error';
    }
    _notify(
      post.householdUsername,
      '$collectorName sent an offer for your ${post.material} post.',
      postId: post.id,
    );
    notifyListeners();
    return null;
  }

  Future<void> respondOffer(
    RecyclablePost post,
    PriceOffer offer, {
    required bool accept,
  }) async {
    if (offer.status != OfferStatus.pending) return;
    offer.status = accept ? OfferStatus.accepted : OfferStatus.declined;
    await _saveOffer(post, offer);
    if (accept) {
      post.status = PostStatus.accepted;
      post.acceptedOfferId = offer.id;
      post.acceptedProviderUid = offer.providerUid;
      post.collectorUsername = offer.collectorUsername;
      _notify(
        offer.collectorUsername,
        'Your offer for ${post.material} was accepted.',
        postId: post.id,
      );
      for (final other in post.offers) {
        if (other.id != offer.id && other.status == OfferStatus.pending) {
          other.status = OfferStatus.declined;
          await _saveOffer(post, other);
        }
      }
    } else {
      _notify(
        offer.collectorUsername,
        'Your offer for ${post.material} was declined.',
        postId: post.id,
      );
    }
    await _savePost(post);
    notifyListeners();
  }

  String? cancelPost(
    RecyclablePost post, {
    required String reason,
    String? by,
  }) {
    if (post.status.isClosed) return 'This post is already closed.';
    post.status = PostStatus.cancelled;
    post.cancelReason = reason;
    post.cancelledBy = by;
    unawaited(_savePost(post));
    notifyListeners();
    return null;
  }

  void completeCollection(RecyclablePost post, {required bool sold}) {
    if (post.status != PostStatus.accepted) return;
    post.status = sold ? PostStatus.sold : PostStatus.collected;
    post.completedAt = DateTime.now();
    unawaited(_savePost(post));
    notifyListeners();
  }

  void markAllRead(String username) {
    for (final n in _notifications.where((n) => n.toUsername == username)) {
      n.read = true;
      unawaited(
        _db.collection('notifications').doc(n.id).update({'read': true}),
      );
    }
    notifyListeners();
  }

  void markRead(AppNotification notification) {
    notification.read = true;
    unawaited(
      _db.collection('notifications').doc(notification.id).update({
        'read': true,
      }),
    );
    notifyListeners();
  }

  List<SukiContact> sukiFor(String owner) =>
      _suki.where((c) => c.ownerUsername == owner).toList();

  void addSuki({
    required String owner,
    required String name,
    required String phone,
    String address = '',
    String? linkedUsername,
  }) {
    _suki.add(
      SukiContact(
        id: newId('suki'),
        ownerUsername: owner,
        name: name,
        phone: phone,
        address: address,
        linkedUsername: linkedUsername?.trim().isEmpty == true
            ? null
            : linkedUsername?.trim(),
      ),
    );
    unawaited(_saveSuki(_suki.last));
    notifyListeners();
  }

  void removeSuki(SukiContact contact) {
    _suki.remove(contact);
    unawaited(_db.collection('favorites').doc(contact.id).delete());
    notifyListeners();
  }

  bool notifySuki(SukiContact contact, String message) {
    if (contact.linkedUsername == null) return false;
    _notify(contact.linkedUsername!, message);
    notifyListeners();
    return true;
  }

  void _notify(String username, String message, {String? postId}) {
    final notification = AppNotification(
      id: newId('notification'),
      toUsername: username,
      message: message,
      postId: postId,
    );
    _notifications.add(notification);
    unawaited(_saveNotification(notification));
  }

  Future<void> _saveNotificationForUid(
    String toUid,
    String toUsername,
    String message, {
    String? postId,
    required String fromUid,
  }) async {
    final id = 'post-${postId ?? 'general'}-provider-$toUid';
    final notification = AppNotification(
      id: id,
      toUsername: toUsername,
      message: message,
      postId: postId,
    );
    _notifications.add(notification);
    // Do not overwrite `read` on retry. An omitted read field is treated as
    // unread by the client and lets a durable retry use merge semantics.
    await _db.collection('notifications').doc(id).set({
      'fromUid': fromUid,
      'toUid': toUid,
      'toUsername': toUsername,
      'message': message,
      'postId': postId,
      'sentAt': Timestamp.fromDate(notification.sentAt),
    }, SetOptions(merge: true));
  }

  Future<void> _saveNotification(AppNotification notification) async {
    final fromUid = _uid;
    if (fromUid == null) return;
    final toUid = await _uidForUsername(notification.toUsername);
    if (toUid == null) return;
    await _db.collection('notifications').doc(notification.id).set({
      'fromUid': fromUid,
      'toUid': toUid,
      'toUsername': notification.toUsername,
      'message': notification.message,
      'postId': notification.postId,
      'read': notification.read,
      'sentAt': Timestamp.fromDate(notification.sentAt),
    });
  }

  Future<void> _retryProviderNotifications(String householdUid) async {
    try {
      final posts = await _db
          .collection('posts')
          .where('householdUid', isEqualTo: householdUid)
          .where('status', isEqualTo: PostStatus.posted.name)
          .where('schemaVersion', isEqualTo: 2)
          .get();
      for (final doc in posts.docs) {
        final post = _postFromMap(doc.id, doc.data());
        if (post != null) await _notifyAllProviders(post);
      }
    } catch (_) {
      // A later online session will retry the fan-out.
    }
  }

  Future<void> loadForCurrentUser() async {
    final uid = _uid;
    if (uid == null) return;
    final profile = await _db.collection('users').doc(uid).get();
    final profileData = profile.data();
    _username = (profileData?['username'] as String?) ?? '';
    final role = profileData?['role'] as String?;
    _stopRealtimeListeners();
    _posts.clear();
    _messages.clear();
    _notifications.clear();
    _suki.clear();
    try {
      if (role == 'collector' || role == 'junkShop' || role == 'admin') {
        _watchPosts(
          'open',
          _db
              .collection('posts')
              .where('status', isEqualTo: 'posted')
              .where('schemaVersion', isEqualTo: 2),
        );
      }
      _watchPosts(
        'mine',
        _db.collection('posts').where('householdUid', isEqualTo: uid),
      );
      _watchPosts(
        'accepted',
        _db.collection('posts').where('acceptedProviderUid', isEqualTo: uid),
      );
      _notificationSubscription = _db
          .collection('notifications')
          .where('toUid', isEqualTo: uid)
          .snapshots()
          .listen(_replaceNotifications);
      await _loadSuki(uid);
      _watchDirectConversations(uid);
      unawaited(_retryProviderNotifications(uid));
      notifyListeners();
    } catch (_) {
      // The local cache remains usable when Firestore is temporarily offline.
    }
  }

  void _watchPosts(String source, Query<Map<String, dynamic>> query) {
    _postSubscriptions.add(
      query.snapshots().listen((snapshot) {
        final ids = snapshot.docs.map((doc) => doc.id).toSet();
        _postSourceIds[source] = ids;
        for (final change in snapshot.docChanges) {
          if (change.type == DocumentChangeType.removed) {
            if (!_postSourceIds.values.any(
              (set) => set.contains(change.doc.id),
            )) {
              _posts.removeWhere((post) => post.id == change.doc.id);
            }
            continue;
          }
          final data = change.doc.data();
          if (data == null) continue;
          final post = _postFromMap(
            change.doc.id,
            data,
            includeLegacyPrivateDetails: source != 'open',
          );
          if (post == null) continue;
          final index = _posts.indexWhere((item) => item.id == post.id);
          if (index == -1) {
            _posts.add(post);
          } else {
            final previous = _posts[index];
            post.offers.addAll(previous.offers);
            if (previous.privateDetailsLoaded && !post.privateDetailsLoaded) {
              post
                ..householdName = previous.householdName
                ..householdPhone = previous.householdPhone
                ..location = previous.location
                ..address = previous.address
                ..privateDetailsLoaded = true;
            }
            post.privateDetailsError = previous.privateDetailsError;
            _posts[index] = post;
          }
          if (!post.requiresPrivacyMigration &&
              !post.privateDetailsLoaded &&
              (post.householdUid == _uid || post.acceptedProviderUid == _uid)) {
            unawaited(_loadPrivateDetails(post));
          }
          _watchOffers(post);
          _watchPostMessages(post.id, _uid!);
        }
        notifyListeners();
      }),
    );
  }

  void _watchOffers(RecyclablePost post) {
    if (_offerSubscriptions.containsKey(post.id)) return;
    final uid = _uid;
    if (uid == null) return;
    Query<Map<String, dynamic>> query = _db
        .collection('posts')
        .doc(post.id)
        .collection('offers');
    if (post.householdUsername != _currentUsername) {
      query = query.where('providerUid', isEqualTo: uid);
    }
    _offerSubscriptions[post.id] = query.snapshots().listen((snapshot) {
      post.offers
        ..clear()
        ..addAll(
          snapshot.docs
              .map((doc) => _offerFromMap(doc.id, post.id, doc.data()))
              .whereType<PriceOffer>(),
        );
      notifyListeners();
    });
  }

  String get _currentUsername => _username;

  void _watchPostMessages(String postId, String uid) {
    if (_messageSubscriptions.containsKey(postId)) return;
    final ref = _db
        .collection('conversations')
        .doc(postId)
        .collection('messages');
    final subscriptions =
        <StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>[];
    void onSnapshot(
      String direction,
      QuerySnapshot<Map<String, dynamic>> snapshot,
    ) {
      final postMessages = <PostMessage>[];
      for (final doc in snapshot.docs) {
        final data = doc.data();
        postMessages.add(
          PostMessage(
            id: doc.id,
            postId: postId,
            fromUsername: (data['fromUsername'] as String?) ?? '',
            fromName: (data['fromName'] as String?) ?? '',
            toUsername: (data['toUsername'] as String?) ?? '',
            text: (data['text'] as String?) ?? '',
            photoUrl: data['photoUrl'] as String?,
            read: data['read'] == true,
            sentAt: _date(data['sentAt']),
          ),
        );
      }
      final sides = _messageSnapshots.putIfAbsent(postId, () => {});
      sides[direction] = postMessages;
      _messages.removeWhere(
        (message) =>
            message.postId == postId &&
            (message.fromUsername == _currentUsername ||
                message.toUsername == _currentUsername),
      );
      for (final side in sides.values) {
        _messages.addAll(side);
      }
      notifyListeners();
    }

    subscriptions.add(
      ref
          .where('fromUid', isEqualTo: uid)
          .snapshots()
          .listen((snapshot) => onSnapshot('from', snapshot)),
    );
    subscriptions.add(
      ref
          .where('toUid', isEqualTo: uid)
          .snapshots()
          .listen((snapshot) => onSnapshot('to', snapshot)),
    );
    _messageSubscriptions[postId] = subscriptions;
  }

  void _replaceNotifications(QuerySnapshot<Map<String, dynamic>> snapshot) {
    _notifications
      ..clear()
      ..addAll(
        snapshot.docs.map((doc) {
          final data = doc.data();
          final notification = AppNotification(
            id: doc.id,
            toUsername: (data['toUsername'] as String?) ?? '',
            message: (data['message'] as String?) ?? '',
            postId: data['postId'] as String?,
            sentAt: _date(data['sentAt']),
          );
          notification.read = data['read'] == true;
          return notification;
        }),
      );
    notifyListeners();
  }

  void _watchDirectConversations(String uid) {
    _directConversationSubscription = _db
        .collection('directConversations')
        .where('memberUids', arrayContains: uid)
        .snapshots()
        .listen((snapshot) {
          for (final doc in snapshot.docs) {
            _watchDirectMessages(doc.id, uid);
          }
        });
  }

  void _watchDirectMessages(String conversationId, String uid) {
    if (_directMessageSubscriptions.containsKey(conversationId)) return;
    final ref = _db
        .collection('conversations')
        .doc(conversationId)
        .collection('messages');
    final subscriptions =
        <StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>[];
    void onSnapshot(
      String direction,
      QuerySnapshot<Map<String, dynamic>> snapshot,
    ) {
      final messages = snapshot.docs.map((doc) {
        final data = doc.data();
        return DirectMessage(
          id: doc.id,
          fromUsername: (data['fromUsername'] as String?) ?? '',
          fromName: (data['fromName'] as String?) ?? '',
          toUsername: (data['toUsername'] as String?) ?? '',
          text: (data['text'] as String?) ?? '',
          photoUrl: data['photoUrl'] as String?,
          read: data['read'] == true,
          sentAt: _date(data['sentAt']),
        );
      }).toList();
      final sides = _directMessageSnapshots.putIfAbsent(
        conversationId,
        () => {},
      );
      sides[direction] = messages;
      final usernames = sides.values
          .expand((items) => items)
          .map(
            (message) => message.fromUsername == _username
                ? message.toUsername
                : message.fromUsername,
          )
          .toSet();
      _directMessages.removeWhere(
        (message) => usernames.contains(
          message.fromUsername == _username
              ? message.toUsername
              : message.fromUsername,
        ),
      );
      for (final side in sides.values) {
        _directMessages.addAll(side);
      }
      notifyListeners();
    }

    subscriptions.add(
      ref
          .where('fromUid', isEqualTo: uid)
          .snapshots()
          .listen((snapshot) => onSnapshot('from', snapshot)),
    );
    subscriptions.add(
      ref
          .where('toUid', isEqualTo: uid)
          .snapshots()
          .listen((snapshot) => onSnapshot('to', snapshot)),
    );
    _directMessageSubscriptions[conversationId] = subscriptions;
  }

  void _stopRealtimeListeners() {
    for (final subscription in _postSubscriptions) {
      unawaited(subscription.cancel());
    }
    _postSubscriptions.clear();
    for (final subscription in _offerSubscriptions.values) {
      unawaited(subscription.cancel());
    }
    _offerSubscriptions.clear();
    for (final subscriptions in _messageSubscriptions.values) {
      for (final subscription in subscriptions) {
        unawaited(subscription.cancel());
      }
    }
    _messageSubscriptions.clear();
    _messageSnapshots.clear();
    for (final subscriptions in _directMessageSubscriptions.values) {
      for (final subscription in subscriptions) {
        unawaited(subscription.cancel());
      }
    }
    _directMessageSubscriptions.clear();
    _directMessageSnapshots.clear();
    unawaited(_notificationSubscription?.cancel() ?? Future<void>.value());
    _notificationSubscription = null;
    unawaited(
      _directConversationSubscription?.cancel() ?? Future<void>.value(),
    );
    _directConversationSubscription = null;
    _postSourceIds.clear();
    _privateDetailLoads.clear();
  }

  @override
  void dispose() {
    _stopRealtimeListeners();
    super.dispose();
  }

  Future<void> _savePost(RecyclablePost post) async {
    final uid = _uid;
    if (uid == null) return;
    post.householdUid ??= uid;
    var photoUrl = post.photoUrl;
    if (post.photo != null) {
      final path = 'posts/${post.householdUid}/${post.id}/photo.jpg';
      final ref = FirebaseService.storage.ref(path);
      await ref.putData(
        post.photo!,
        SettableMetadata(contentType: 'image/jpeg'),
      );
      photoUrl = await ref.getDownloadURL();
    }
    final postRef = _db.collection('posts').doc(post.id);
    final isOwner = uid == post.householdUid;
    final publicData = <String, dynamic>{
      'householdUid': post.householdUid,
      'householdUsername': post.householdUsername,
      'householdName': post.anonymous
          ? 'Anonymous household'
          : 'Household',
      'material': post.material,
      'quantity': post.quantity,
      'unit': post.unit,
      'areaLabel': 'Approximate pickup area',
      'approxLatitude': post.approxLocation.latitude,
      'approxLongitude': post.approxLocation.longitude,
      'scheduleLabel': post.scheduleLabel,
      'scheduledAt': post.scheduledAt == null
          ? null
          : Timestamp.fromDate(post.scheduledAt!),
      'notes': post.notes,
      'photoUrl': photoUrl,
      'priceRequested': post.priceRequested,
      'highValue': post.highValue,
      'anonymous': post.anonymous,
      'status': post.status.name,
      'acceptedOfferId': post.acceptedOfferId,
      'acceptedProviderUid':
          post.acceptedProviderUid ?? post.acceptedOffer?.providerUid,
      'collectorUsername': post.collectorUsername,
      'cancelReason': post.cancelReason,
      'cancelledBy': post.cancelledBy,
      'completedAt': post.completedAt == null
          ? null
          : Timestamp.fromDate(post.completedAt!),
      'createdAt': Timestamp.fromDate(post.createdAt),
      'schemaVersion': 2,
    };

    final batch = _db.batch();
    if (post.requiresPrivacyMigration) {
      // Preserve unmigrated legacy fields until the household explicitly
      // confirms migration; ordinary status changes must not expose schema v2.
      publicData.remove('schemaVersion');
      publicData.remove('approxLatitude');
      publicData.remove('approxLongitude');
      publicData.remove('areaLabel');
      publicData['householdPhone'] = post.householdPhone;
      publicData['latitude'] = post.location.latitude;
      publicData['longitude'] = post.location.longitude;
      publicData['address'] = post.address;
    } else {
      if (isOwner && post.privateDetailsLoaded) {
        batch.set(postRef.collection('private').doc('details'), {
          'householdName': post.householdName,
          'householdPhone': post.householdPhone,
          'latitude': post.location.latitude,
          'longitude': post.location.longitude,
          'address': post.address,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }
    }
    batch.set(postRef, publicData, SetOptions(merge: true));
    await batch.commit();
  }

  Future<void> _saveOffer(RecyclablePost post, PriceOffer offer) async {
    final uid = _uid;
    if (uid == null) return;
    await _db
        .collection('posts')
        .doc(post.id)
        .collection('offers')
        .doc(offer.id)
        .set({
          'collectorUsername': offer.collectorUsername,
          'providerUid': offer.providerUid ?? uid,
          'collectorName': offer.collectorName,
          'collectorPhone': offer.collectorPhone,
          'isJunkShop': offer.isJunkShop,
          'amount': offer.amount,
          'unit': offer.unit,
          'message': offer.message,
          'status': offer.status.name,
          'sentAt': Timestamp.fromDate(offer.sentAt),
        }, SetOptions(merge: true));
  }

  Future<void> _savePostMessage(
    PostMessage message, {
    Uint8List? photoBytes,
  }) async {
    final uid = _uid;
    if (uid == null) return;
    final toUid = await _uidForUsername(message.toUsername);
    String? photoUrl;
    if (photoBytes != null) {
      final ref = FirebaseService.storage.ref(
        'messages/${message.postId}/${message.id}.jpg',
      );
      await ref.putData(
        photoBytes,
        SettableMetadata(contentType: 'image/jpeg'),
      );
      photoUrl = await ref.getDownloadURL();
    }
    await _db
        .collection('conversations')
        .doc(message.postId)
        .collection('messages')
        .doc(message.id)
        .set({
          'fromUid': uid,
          'fromUsername': message.fromUsername,
          'fromName': message.fromName,
          'toUsername': message.toUsername,
          'toUid': toUid,
          'text': message.text,
          'photoUrl': photoUrl,
          'read': false,
          'sentAt': Timestamp.fromDate(message.sentAt),
        });
  }

  Future<void> _saveDirectMessage(
    DirectMessage message, {
    Uint8List? photoBytes,
  }) async {
    final uid = _uid;
    if (uid == null) return;
    final toUid = await _uidForUsername(message.toUsername);
    if (toUid == null) return;
    final conversationId = [message.fromUsername, message.toUsername]..sort();
    final conversationKey = conversationId.join('__');
    await _db.collection('directConversations').doc(conversationKey).set({
      'memberUids': [uid, toUid],
      'memberUsernames': conversationId,
      'updatedAt': Timestamp.fromDate(message.sentAt),
    }, SetOptions(merge: true));
    String? photoUrl;
    if (photoBytes != null) {
      final ref = FirebaseService.storage.ref(
        'messages/$conversationKey/${message.id}.jpg',
      );
      await ref.putData(
        photoBytes,
        SettableMetadata(contentType: 'image/jpeg'),
      );
      photoUrl = await ref.getDownloadURL();
    }
    await _db
        .collection('conversations')
        .doc(conversationKey)
        .collection('messages')
        .doc(message.id)
        .set({
          'fromUid': uid,
          'fromUsername': message.fromUsername,
          'fromName': message.fromName,
          'toUsername': message.toUsername,
          'toUid': toUid,
          'text': message.text,
          'photoUrl': photoUrl ?? message.photoUrl,
          'read': false,
          'sentAt': Timestamp.fromDate(message.sentAt),
        });
  }

  Future<void> _saveSuki(SukiContact contact) async {
    final uid = _uid;
    if (uid == null) return;
    await _db.collection('favorites').doc(contact.id).set({
      'ownerUid': uid,
      'ownerUsername': contact.ownerUsername,
      'name': contact.name,
      'phone': contact.phone,
      'address': contact.address,
      'linkedUsername': contact.linkedUsername,
      'addedAt': Timestamp.fromDate(contact.addedAt),
    });
  }

  Future<void> _loadPrivateDetails(RecyclablePost post) async {
    if (!_privateDetailLoads.add(post.id)) return;
    try {
      final snapshot = await _db
          .collection('posts')
          .doc(post.id)
          .collection('private')
          .doc('details')
          .get();
      final data = snapshot.data();
      final latitude = (data?['latitude'] as num?)?.toDouble();
      final longitude = (data?['longitude'] as num?)?.toDouble();
      if (data == null || latitude == null || longitude == null) {
        post.privateDetailsError =
            'Private pickup details are unavailable. Please contact support.';
        notifyListeners();
        _privateDetailLoads.remove(post.id);
        return;
      }
      post
        ..householdName =
            (data['householdName'] as String?) ?? post.householdName
        ..householdPhone = (data['householdPhone'] as String?) ?? ''
        ..location = LatLng(latitude, longitude)
        ..address = (data['address'] as String?) ?? ''
        ..privateDetailsLoaded = true
        ..privateDetailsError = null;
      notifyListeners();
    } catch (error) {
      post.privateDetailsError =
          'Could not load private pickup details. Please try again. $error';
      notifyListeners();
    } finally {
      _privateDetailLoads.remove(post.id);
    }
  }

  RecyclablePost? _postFromMap(
    String id,
    Map<String, dynamic> data, {
    bool includeLegacyPrivateDetails = false,
  }) {
    final schemaVersion = (data['schemaVersion'] as num?)?.toInt() ?? 1;
    final isLegacy = schemaVersion < 2;
    final exactLatitude = (data['latitude'] as num?)?.toDouble();
    final exactLongitude = (data['longitude'] as num?)?.toDouble();
    final latitude =
        (data['approxLatitude'] as num?)?.toDouble() ??
        (isLegacy && includeLegacyPrivateDetails
            ? exactLatitude
            : exactLatitude == null
            ? null
            : (exactLatitude * 100).round() / 100);
    final longitude =
        (data['approxLongitude'] as num?)?.toDouble() ??
        (isLegacy && includeLegacyPrivateDetails
            ? exactLongitude
            : exactLongitude == null
            ? null
            : (exactLongitude * 100).round() / 100);
    if (latitude == null || longitude == null) return null;
    final hasPrivateLegacyDetails = isLegacy && includeLegacyPrivateDetails;
    final createdAt = _date(data['createdAt']) ?? DateTime.now();
    final post = RecyclablePost(
      id: id,
      householdUid: data['householdUid'] as String?,
      acceptedProviderUid: data['acceptedProviderUid'] as String?,
      householdUsername: (data['householdUsername'] as String?) ?? '',
      householdName: (data['householdName'] as String?) ?? 'Household',
      householdPhone: hasPrivateLegacyDetails
          ? (data['householdPhone'] as String?) ?? ''
          : '',
      material: (data['material'] as String?) ?? 'Material',
      quantity: (data['quantity'] as num?)?.toDouble() ?? 0,
      unit: (data['unit'] as String?) ?? 'kg',
      location: LatLng(latitude, longitude),
      address: hasPrivateLegacyDetails
          ? (data['address'] as String?) ?? ''
          : (data['areaLabel'] as String?) ?? 'Approximate pickup area',
      scheduleLabel: (data['scheduleLabel'] as String?) ?? '',
      scheduledAt: _date(data['scheduledAt']),
      notes: (data['notes'] as String?) ?? '',
      photoUrl: data['photoUrl'] as String?,
      priceRequested: data['priceRequested'] == true,
      highValue: data['highValue'] == true,
      anonymous: data['anonymous'] == true,
      requiresPrivacyMigration: isLegacy,
      privateDetailsLoaded: hasPrivateLegacyDetails,
      createdAt: createdAt,
    );
    if (isLegacy && !hasPrivateLegacyDetails) {
      post.householdName = post.anonymous
          ? 'Anonymous household'
          : post.householdName;
    }
    post.status = PostStatus.values.firstWhere(
      (value) => value.name == data['status'],
      orElse: () => PostStatus.posted,
    );
    post.acceptedOfferId = data['acceptedOfferId'] as String?;
    post.collectorUsername = data['collectorUsername'] as String?;
    post.cancelReason = data['cancelReason'] as String?;
    post.cancelledBy = data['cancelledBy'] as String?;
    post.completedAt = _date(data['completedAt']);
    return post;
  }

  PriceOffer? _offerFromMap(
    String id,
    String postId,
    Map<String, dynamic> data,
  ) {
    final amount = (data['amount'] as num?)?.toDouble();
    if (amount == null) return null;
    return PriceOffer(
      id: id,
      postId: postId,
      collectorUsername: (data['collectorUsername'] as String?) ?? '',
      collectorName: (data['collectorName'] as String?) ?? '',
      collectorPhone: (data['collectorPhone'] as String?) ?? '',
      isJunkShop: data['isJunkShop'] == true,
      providerUid: data['providerUid'] as String?,
      amount: amount,
      unit: (data['unit'] as String?) ?? 'total',
      message: (data['message'] as String?) ?? '',
      status: OfferStatus.values.firstWhere(
        (value) => value.name == data['status'],
        orElse: () => OfferStatus.pending,
      ),
      sentAt: _date(data['sentAt']),
    );
  }

  DateTime? _date(dynamic value) => value is Timestamp ? value.toDate() : null;

  Future<void> _loadSuki(String uid) async {
    final snapshot = await _db
        .collection('favorites')
        .where('ownerUid', isEqualTo: uid)
        .get();
    for (final doc in snapshot.docs) {
      final data = doc.data();
      _suki.add(
        SukiContact(
          id: doc.id,
          ownerUsername: (data['ownerUsername'] as String?) ?? '',
          name: (data['name'] as String?) ?? '',
          phone: (data['phone'] as String?) ?? '',
          address: (data['address'] as String?) ?? '',
          linkedUsername: data['linkedUsername'] as String?,
          addedAt: _date(data['addedAt']),
        ),
      );
    }
  }

  Future<String?> _uidForUsername(String username) async {
    final result = await _db
        .collection('users')
        .where('username', isEqualTo: username)
        .limit(1)
        .get();
    return result.docs.isEmpty ? null : result.docs.first.id;
  }
}
