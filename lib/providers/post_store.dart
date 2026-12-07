import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../models/recyclable_post.dart';
import '../services/firebase_service.dart';
import '../services/media_service.dart';
import '../utils/barangays.dart';
import '../utils/location_helper.dart';
import '../utils/friendly_error.dart';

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
  String? _syncError;

  /// Last live-listener failure (e.g. permission-denied). Shown in a banner
  /// so a blocked query does not silently look like "no data".
  String? get syncError => _syncError;

  void _reportSyncError(String where, Object error) {
    debugPrint('$where failed: $error');
    _syncError = '$where: ${friendlyError(error)}';
    notifyListeners();
    _scheduleReconnect();
  }

  // A Firestore listener stops for good after an error (for example when
  // the phone was offline or the login token was not ready yet). Instead of
  // waiting for the user to log in again, reconnect automatically.
  Timer? _reconnectTimer;
  int _reconnectAttempts = 0;
  bool _reloading = false;

  void _scheduleReconnect() {
    if (_reconnectTimer?.isActive == true || _reconnectAttempts >= 6) return;
    if (FirebaseAuth.instance.currentUser == null) return;
    _reconnectAttempts++;
    final delay = Duration(seconds: 3 * _reconnectAttempts);
    _reconnectTimer = Timer(delay, () async {
      if (FirebaseAuth.instance.currentUser == null || _reloading) return;
      _reloading = true;
      try {
        await loadForCurrentUser();
      } catch (error) {
        debugPrint('Reconnect failed: $error');
      } finally {
        _reloading = false;
      }
    });
  }

  /// Called when data arrives successfully, so later errors retry again.
  void _markHealthy() {
    _reconnectAttempts = 0;
    if (_syncError != null) {
      _syncError = null;
    }
  }

  /// Stops all listeners and forgets the previous account's data (logout).
  void clear() {
    _reconnectTimer?.cancel();
    _reconnectAttempts = 0;
    _stopRealtimeListeners();
    _posts.clear();
    _messages.clear();
    _directMessages.clear();
    _notifications.clear();
    _suki.clear();
    _username = '';
    _syncError = null;
    notifyListeners();
  }

  FirebaseFirestore get _db => FirebaseService.db;
  String? get _uid => FirebaseAuth.instance.currentUser?.uid;

  String newId(String prefix) =>
      '$prefix-${DateTime.now().microsecondsSinceEpoch}-${_nextId++}';

  List<RecyclablePost> forHousehold(String username) =>
      _newestFirst(_posts.where((p) => p.householdUsername == username));

  List<RecyclablePost> openPosts() =>
      _newestFirst(_posts.where((p) => p.status == PostStatus.posted));

  List<RecyclablePost> acceptedFor(String username) =>
      _posts
          .where(
            (p) =>
                p.collectorUsername == username &&
                p.status == PostStatus.accepted,
          )
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  /// Offers this collector or junk shop sent that are still waiting for the
  /// household. Accepted offers move to "Accepted jobs", declined or closed
  /// ones disappear, so the "Pending Offers" count stays correct.
  List<RecyclablePost> offeredBy(String username) =>
      _posts
          .where(
            (p) =>
                p.status == PostStatus.posted &&
                !p.takenByOther &&
                p.offers.any(
                  (o) =>
                      o.collectorUsername == username &&
                      o.status == OfferStatus.pending,
                ),
          )
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  List<RecyclablePost> historyFor(String username) =>
      _posts
          .where((p) => p.collectorUsername == username && p.status.isClosed)
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  /// The newest finished pickup (collected or sold) between the signed-in
  /// user and [otherUid]. Ratings are allowed only when this exists.
  RecyclablePost? completedWith(String? otherUid) {
    final me = _uid;
    if (me == null || otherUid == null) return null;
    final done = _posts
        .where(
          (p) =>
              (p.status == PostStatus.collected ||
                  p.status == PostStatus.sold) &&
              ((p.householdUid == me && p.acceptedProviderUid == otherUid) ||
                  (p.acceptedProviderUid == me && p.householdUid == otherUid)),
        )
        .toList();
    if (done.isEmpty) return null;
    done.sort(
      (a, b) => (b.completedAt ?? b.createdAt).compareTo(
        a.completedAt ?? a.createdAt,
      ),
    );
    return done.first;
  }

  List<RecyclablePost> _newestFirst(Iterable<RecyclablePost> posts) =>
      posts.toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  List<RecyclablePost> postsForUser(String username) => _posts
      .where(
        (p) =>
            p.householdUsername == username ||
            p.collectorUsername == username ||
            p.offers.any((o) => o.collectorUsername == username),
      )
      .toList();

  /// Household posts that are still open and have offers waiting.
  List<RecyclablePost> postsWithOffers(String householdUsername) =>
      forHousehold(householdUsername)
          .where((p) => p.status == PostStatus.posted && p.offers.isNotEmpty)
          .toList();

  /// Number of offers a household has not answered yet.
  int pendingOfferCount(String householdUsername) =>
      forHousehold(householdUsername)
          .where((p) => p.status == PostStatus.posted)
          .fold(
            0,
            (total, p) =>
                total +
                p.offers.where((o) => o.status == OfferStatus.pending).length,
          );

  /// Every active (accepted) collection the user takes part in. These always
  /// have a chat, even before the first message is sent.
  List<RecyclablePost> conversationPosts(String username) =>
      _chatPosts(username, (status) => status == PostStatus.accepted);

  /// Finished or cancelled collections that had an accepted offer. Their
  /// chat stays visible (read-only) so messages never disappear.
  List<RecyclablePost> pastConversationPosts(String username) =>
      _chatPosts(username, (status) => status.isClosed);

  List<RecyclablePost> _chatPosts(
    String username,
    bool Function(PostStatus status) statusOk,
  ) {
    final uid = _uid;
    return _posts
        .where(
          (p) =>
              statusOk(p.status) &&
              p.acceptedProviderUid != null &&
              (p.householdUid == uid ||
                  p.acceptedProviderUid == uid ||
                  p.householdUsername == username ||
                  p.collectorUsername == username),
        )
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  /// People the signed-in user finished a pickup with (collected or sold),
  /// in both directions: households see their collectors and junk shops,
  /// collectors and junk shops see the households they collected from.
  /// Newest first. Used for the automatic Suki list.
  List<({String uid, int pickups, DateTime last})> pickupPartners() {
    final me = _uid;
    if (me == null) return const [];
    final byUid = <String, ({String uid, int pickups, DateTime last})>{};
    for (final p in _posts) {
      if (p.status != PostStatus.collected && p.status != PostStatus.sold) {
        continue;
      }
      final String? other;
      if (p.householdUid == me) {
        other = p.acceptedProviderUid;
      } else if (p.acceptedProviderUid == me) {
        other = p.householdUid;
      } else {
        other = null;
      }
      if (other == null || other == me) continue;
      final when = p.completedAt ?? p.createdAt;
      final old = byUid[other];
      byUid[other] = (
        uid: other,
        pickups: (old?.pickups ?? 0) + 1,
        last: old == null || when.isAfter(old.last) ? when : old.last,
      );
    }
    return byUid.values.toList()..sort((a, b) => b.last.compareTo(a.last));
  }

  RecyclablePost? postById(String id) {
    for (final post in _posts) {
      if (post.id == id) return post;
    }
    return null;
  }

  // FIX: the Firestore listener already returns only the signed-in user's
  // notifications (where toUid == uid), so don't filter again by username.
  // A username mismatch used to hide every notification.
  List<AppNotification> notificationsFor(String username) =>
      _notifications.toList()..sort((a, b) => b.sentAt.compareTo(a.sentAt));

  int unreadFor(String username) => _notifications.where((n) => !n.read).length;

  Future<String?> addPost(RecyclablePost post) async {
    final uid = _uid;
    if (uid == null) return 'Your session has expired. Please log in again.';
    post.householdUid = uid;
    post.privateDetailsLoaded = true;
    _posts.add(post);
    try {
      await _savePost(post, isNew: true);
    } catch (error) {
      _posts.remove(post);
      notifyListeners();
      return 'Could not save your post. Please try again. ${friendlyError(error)}';
    }

    try {
      await _notifyAllProviders(post);
    } catch (error) {
      debugPrint('Provider notification fan-out failed: $error');
      notifyListeners();
      return 'Your post was saved, but some collectors may not have been notified yet.';
    }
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
      return 'Could not secure existing posts. Please try again. ${friendlyError(error)}';
    }
  }

  Future<void> _notifyAllProviders(RecyclablePost post) async {
    final senderUid = _uid;
    if (senderUid == null) return;
    // Public profiles only: other users' private account data is not
    // readable any more.
    final providers = await _db
        .collection('publicProfiles')
        .where('verified', isEqualTo: true)
        .get();
    for (final provider in providers.docs) {
      if (provider.id == senderUid) continue;
      final data = provider.data();
      if (data['role'] != 'collector' && data['role'] != 'junkShop') continue;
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
  }

  void registerProvider(String username) {
    if (username.trim().isNotEmpty) _providers.add(username);
  }

  List<PostMessage> messagesFor(String postId, String username) =>
      _messages.where((m) => m.postId == postId).toList()
        ..sort((a, b) => a.sentAt.compareTo(b.sentAt));

  /// FIX: the other party's uid comes straight from the post instead of a
  /// username query (which the security rules always rejected).
  String? _otherPartyUid(RecyclablePost post) {
    final myUid = _uid;
    if (myUid == null) return null;
    return myUid == post.householdUid
        ? post.acceptedProviderUid
        : post.householdUid;
  }

  Future<String?> sendMessage({
    required RecyclablePost post,
    required String fromUsername,
    required String fromName,
    required String text,
    String? recipientUsername,
  }) async {
    if (post.status != PostStatus.accepted) {
      return 'Messaging becomes available after an offer is accepted.';
    }
    final acceptedUsername = post.acceptedOffer?.collectorUsername;
    if (fromUsername != post.householdUsername &&
        fromUsername != acceptedUsername &&
        fromUsername != post.collectorUsername) {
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
    final toUid = _otherPartyUid(post);
    if (toUid == null) {
      return 'The other account could not be verified.';
    }
    final message = PostMessage(
      id: newId('message'),
      postId: post.id,
      fromUsername: fromUsername,
      fromName: fromName,
      toUsername: toUsername,
      text: clean,
    );
    try {
      await _savePostMessage(message, toUid: toUid);
      _messages.add(message);
    } catch (error) {
      debugPrint('Post message write failed: $error');
      return 'Could not send the message. Please try again.';
    }
    try {
      await _sendNotification(
        toUid: toUid,
        toUsername: toUsername,
        message: 'New message from $fromName about ${post.material}.',
        postId: post.id,
      );
    } catch (error) {
      debugPrint('Post message notification failed: $error');
      notifyListeners();
      return 'Your message was sent, but the recipient may not be notified yet.';
    }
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
    final acceptedUsername =
        post.acceptedOffer?.collectorUsername ?? post.collectorUsername;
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
    final toUid = _otherPartyUid(post);
    if (toUid == null) {
      return 'The other account could not be verified.';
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
      await _savePostMessage(message, toUid: toUid, photoBytes: bytes);
    } catch (error) {
      debugPrint('Post photo message write failed: $error');
      return 'Could not send the photo. Please try again.';
    }
    _messages.add(message);
    try {
      await _sendNotification(
        toUid: toUid,
        toUsername: toUsername,
        message: 'New photo from $fromName about ${post.material}.',
        postId: post.id,
      );
    } catch (error) {
      debugPrint('Post photo notification failed: $error');
      notifyListeners();
      return 'Your photo was sent, but the recipient may not be notified yet.';
    }
    notifyListeners();
    return null;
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

  Future<String?> sendDirectMessage({
    required String fromUsername,
    required String fromName,
    required String toUsername,
    required String text,
  }) async {
    final clean = text.trim();
    if (clean.isEmpty) return 'Message cannot be empty.';
    if (fromUsername == toUsername) return 'You cannot message yourself.';
    final message = DirectMessage(
      id: newId('direct-message'),
      fromUsername: fromUsername,
      fromName: fromName,
      toUsername: toUsername,
      text: clean,
    );
    try {
      await _saveDirectMessage(message);
      _directMessages.add(message);
    } catch (error) {
      debugPrint('Direct message write failed: $error');
      return 'Could not send the message. Please try again.';
    }
    try {
      await _notify(toUsername, 'New message from $fromName.');
    } catch (error) {
      debugPrint('Direct message notification failed: $error');
      notifyListeners();
      return 'Your message was sent, but the recipient may not be notified yet.';
    }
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
    } catch (error) {
      debugPrint('Direct photo message write failed: $error');
      return 'Could not send the photo. Please try again.';
    }
    _directMessages.add(message);
    try {
      await _notify(toUsername, 'New photo from $fromName.');
    } catch (error) {
      debugPrint('Direct photo notification failed: $error');
      notifyListeners();
      return 'Your photo was sent, but the recipient may not be notified yet.';
    }
    notifyListeners();
    return null;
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
    if (!amount.isFinite || amount <= 0) return 'Enter a valid offer price.';
    if (!kOfferUnits.contains(unit)) return 'Choose a valid price unit.';
    if (message.trim().length > 500) return 'Offer notes are too long.';
    if (_uid == null || post.householdUid == null) {
      return 'Your session or the household account could not be verified.';
    }
    if (post.offerBy(collectorUsername) != null) {
      return 'You already sent an offer.';
    }
    post.offers.add(
      PriceOffer(
        id: 'offer-${_uid!}',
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
      await _saveOffer(post, offer, isNew: true);
    } catch (error) {
      post.offers.remove(offer);
      notifyListeners();
      return 'Could not save your offer. Please try again. ${friendlyError(error)}';
    }
    // FIX: every offer gets its own notification document. The old fixed id
    // made a second collector's offer overwrite the first one's notification,
    // which the rules rejected.
    try {
      await _sendNotification(
        toUid: post.householdUid!,
        toUsername: post.householdUsername,
        message: '$collectorName sent an offer for your ${post.material} post.',
        postId: post.id,
      );
    } catch (error) {
      debugPrint('Offer notification failed: $error');
      notifyListeners();
      return 'Your offer was saved, but the household may not be notified yet.';
    }
    notifyListeners();
    return null;
  }

  Future<String?> respondOffer(
    RecyclablePost post,
    PriceOffer offer, {
    required bool accept,
  }) async {
    if (offer.status != OfferStatus.pending) {
      return 'This offer is no longer pending.';
    }
    final uid = _uid;
    if (uid == null || uid != post.householdUid) {
      return 'Only the household owner can respond to this offer.';
    }
    final providerUid =
        offer.providerUid ?? await _uidForUsername(offer.collectorUsername);
    if (providerUid == null) {
      return 'The offerer account could not be verified.';
    }

    final batch = _db.batch();
    final offerRef = _db
        .collection('posts')
        .doc(post.id)
        .collection('offers')
        .doc(offer.id);
    final collectionRef = _db.collection('collections').doc(post.id);
    try {
      if (accept) {
        batch.update(offerRef, {
          'status': OfferStatus.accepted.name,
          'updatedAt': FieldValue.serverTimestamp(),
        });
        // Only one offer can win: every other pending offer is declined in
        // the same batch, and those providers are told right away.
        for (final other in post.offers) {
          if (other.id != offer.id && other.status == OfferStatus.pending) {
            batch.update(
              _db
                  .collection('posts')
                  .doc(post.id)
                  .collection('offers')
                  .doc(other.id),
              {
                'status': OfferStatus.declined.name,
                'updatedAt': FieldValue.serverTimestamp(),
              },
            );
            final otherUid = other.providerUid;
            if (otherUid != null && otherUid != providerUid) {
              _batchNotification(
                batch,
                id: 'offer-${post.id}-${other.id}-closed',
                fromUid: uid,
                toUid: otherUid,
                toUsername: other.collectorUsername,
                message:
                    'The household chose another offer for the ${post.material} post.',
                postId: post.id,
              );
            }
          }
        }
        batch.update(_db.collection('posts').doc(post.id), {
          'status': PostStatus.accepted.name,
          'acceptedOfferId': offer.id,
          'acceptedProviderUid': providerUid,
          'collectorUsername': offer.collectorUsername,
          'updatedAt': FieldValue.serverTimestamp(),
        });
        batch.set(collectionRef, {
          'postId': post.id,
          'offerId': offer.id,
          'householdId': uid,
          'providerId': providerUid,
          'status': 'scheduled',
          'cancelReason': null,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
        _batchNotification(
          batch,
          id: 'offer-${post.id}-${offer.id}-household',
          fromUid: uid,
          toUid: uid,
          toUsername: post.householdUsername,
          message:
              'You already accepted ${offer.collectorName}\'s offer for your '
              '${post.material} post. The post is now hidden from other '
              'collectors and junk shops. Open the chat to arrange the pickup.',
          postId: post.id,
        );
        _batchNotification(
          batch,
          id: 'offer-${post.id}-${offer.id}-provider',
          fromUid: uid,
          toUid: providerUid,
          toUsername: offer.collectorUsername,
          message:
              'Your offer for ${post.material} was accepted. Open the chat to '
              'arrange the pickup.',
          postId: post.id,
        );
      } else {
        batch.update(offerRef, {
          'status': OfferStatus.declined.name,
          'updatedAt': FieldValue.serverTimestamp(),
        });
        _batchNotification(
          batch,
          id: 'offer-${post.id}-${offer.id}-declined',
          fromUid: uid,
          toUid: providerUid,
          toUsername: offer.collectorUsername,
          message: 'Your offer for ${post.material} was declined.',
          postId: post.id,
        );
      }
      await batch.commit();
    } catch (error) {
      debugPrint('Offer response write failed: $error');
      return 'Could not update the offer. Please try again.';
    }

    offer.status = accept ? OfferStatus.accepted : OfferStatus.declined;
    if (accept) {
      post
        ..status = PostStatus.accepted
        ..acceptedOfferId = offer.id
        ..acceptedProviderUid = providerUid
        ..collectorUsername = offer.collectorUsername;
      for (final other in post.offers) {
        if (other.id != offer.id && other.status == OfferStatus.pending) {
          other.status = OfferStatus.declined;
        }
      }
    }
    notifyListeners();
    return null;
  }

  void _batchNotification(
    WriteBatch batch, {
    required String id,
    required String fromUid,
    required String toUid,
    required String toUsername,
    required String message,
    required String postId,
  }) {
    batch.set(_db.collection('notifications').doc(id), {
      'fromUid': fromUid,
      'toUid': toUid,
      'toUsername': toUsername,
      'message': message,
      'postId': postId,
      'read': false,
      'sentAt': FieldValue.serverTimestamp(),
      'createdAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<String?> cancelPost(
    RecyclablePost post, {
    required String reason,
    String? by,
  }) async {
    if (post.status.isClosed) return 'This post is already closed.';
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty || cleanReason.length > 200) {
      return 'A valid cancellation reason is required.';
    }
    final uid = _uid;
    if (uid == null) {
      return 'Your session has expired. Please log in again.';
    }
    if (uid != post.householdUid && uid != post.acceptedProviderUid) {
      return 'Only the household or accepted provider can cancel this collection.';
    }

    final batch = _db.batch();
    batch.update(_db.collection('posts').doc(post.id), {
      'status': PostStatus.cancelled.name,
      'cancelReason': cleanReason,
      'cancelledBy': by,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    // Only accepted collections have a collection record.
    if (post.acceptedProviderUid != null) {
      batch.set(_db.collection('collections').doc(post.id), {
        'status': 'cancelled',
        'cancelReason': cleanReason,
        'cancelledBy': uid,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }
    // An open post: tell every collector and junk shop that sent an offer.
    if (post.status == PostStatus.posted && uid == post.householdUid) {
      for (final offer in post.offers) {
        final offerUid = offer.providerUid;
        if (offerUid == null || offer.status == OfferStatus.declined) continue;
        _batchNotification(
          batch,
          id: 'post-${post.id}-cancelled-$offerUid',
          fromUid: uid,
          toUid: offerUid,
          toUsername: offer.collectorUsername,
          message:
              'The household cancelled the ${post.material} post you sent an '
              'offer for. Reason: $cleanReason',
          postId: post.id,
        );
      }
    }
    if (post.acceptedProviderUid != null) {
      _batchNotification(
        batch,
        id: 'collection-${post.id}-cancelled',
        fromUid: uid,
        toUid: uid == post.householdUid
            ? post.acceptedProviderUid!
            : post.householdUid!,
        toUsername: uid == post.householdUid
            ? post.collectorUsername ?? 'Accepted provider'
            : post.householdUsername,
        message:
            'The ${post.material} collection was cancelled. Reason: $cleanReason',
        postId: post.id,
      );
    }
    try {
      await batch.commit();
    } catch (error) {
      debugPrint('Collection cancellation failed: $error');
      return 'Could not cancel the collection. Please try again.';
    }
    post.status = PostStatus.cancelled;
    post.cancelReason = cleanReason;
    post.cancelledBy = by;
    notifyListeners();
    return null;
  }

  Future<String?> completeCollection(
    RecyclablePost post, {
    required bool sold,
  }) async {
    if (post.status != PostStatus.accepted) {
      return 'This collection is no longer active.';
    }
    final uid = _uid;
    if (uid == null) {
      return 'Your session has expired. Please log in again.';
    }
    if (uid != post.acceptedProviderUid) {
      return 'Only the accepted provider can complete this collection.';
    }
    final newStatus = sold ? PostStatus.sold : PostStatus.collected;
    final completedAt = DateTime.now();
    final batch = _db.batch();
    batch.update(_db.collection('posts').doc(post.id), {
      'status': newStatus.name,
      'completedAt': Timestamp.fromDate(completedAt),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    batch.set(_db.collection('collections').doc(post.id), {
      'status': newStatus.name,
      'completedAt': Timestamp.fromDate(completedAt),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    if (post.householdUid != null) {
      _batchNotification(
        batch,
        id: 'collection-${post.id}-complete',
        fromUid: uid,
        toUid: post.householdUid!,
        toUsername: post.householdUsername,
        message:
            'The ${post.material} collection was marked ${newStatus.label}.',
        postId: post.id,
      );
    }
    try {
      await batch.commit();
    } catch (error) {
      debugPrint('Collection completion failed: $error');
      return 'Could not update the collection. Please try again.';
    }
    post.status = newStatus;
    post.completedAt = completedAt;
    notifyListeners();
    return null;
  }

  void markAllRead(String username) {
    for (final n in _notifications.where((n) => !n.read)) {
      n.read = true;
      unawaited(
        _db
            .collection('notifications')
            .doc(n.id)
            .update({'read': true})
            .catchError(
              (Object e) => debugPrint('Mark read failed for ${n.id}: $e'),
            ),
      );
    }
    notifyListeners();
  }

  void markRead(AppNotification notification) {
    notification.read = true;
    unawaited(
      _db
          .collection('notifications')
          .doc(notification.id)
          .update({'read': true})
          .catchError(
            (Object e) =>
                debugPrint('Mark read failed for ${notification.id}: $e'),
          ),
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

  Future<bool> notifySuki(SukiContact contact, String message) async {
    if (contact.linkedUsername == null) return false;
    await _notify(contact.linkedUsername!, message);
    notifyListeners();
    return true;
  }

  /// Sends a notification to a user identified only by username.
  Future<void> _notify(
    String username,
    String message, {
    String? postId,
  }) async {
    final toUid = await _uidForUsername(username);
    if (toUid == null) {
      throw StateError('The notification recipient could not be verified.');
    }
    await _sendNotification(
      toUid: toUid,
      toUsername: username,
      message: message,
      postId: postId,
    );
  }

  /// FIX: writes a new notification document with an auto-generated id, so
  /// two senders never collide on the same document.
  Future<void> _sendNotification({
    required String toUid,
    required String toUsername,
    required String message,
    String? postId,
  }) async {
    final fromUid = _uid;
    if (fromUid == null) {
      throw StateError(
        'A signed-in account is required to send notifications.',
      );
    }
    await _db.collection('notifications').doc().set({
      'fromUid': fromUid,
      'toUid': toUid,
      'toUsername': toUsername,
      'message': message,
      'postId': postId,
      'read': false,
      'sentAt': FieldValue.serverTimestamp(),
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  /// Used only for the "new post" fan-out. The fixed id (one per post per
  /// provider) stops the login retry from creating duplicates.
  Future<void> _saveNotificationForUid(
    String toUid,
    String toUsername,
    String message, {
    String? postId,
    required String fromUid,
  }) async {
    final id = 'notification-${postId ?? 'general'}-provider-$toUid';
    final notificationRef = _db.collection('notifications').doc(id);
    await notificationRef.set({
      'fromUid': fromUid,
      'toUid': toUid,
      'toUsername': toUsername,
      'message': message,
      'postId': postId,
      'sentAt': FieldValue.serverTimestamp(),
      'createdAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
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
    } catch (error) {
      debugPrint('Provider notification retry failed: $error');
    }
  }

  Future<void> loadForCurrentUser() async {
    final uid = _uid;
    if (uid == null) return;
    final profile = await _db.collection('users').doc(uid).get();
    final profileData = profile.data();
    _username = (profileData?['username'] as String?) ?? '';
    final role = profileData?['role'] as String?;
    // FIX: publish this user's username -> uid entry so others can find them.
    if (_username.isNotEmpty) unawaited(_ensureUsernameEntry(uid, _username));
    _stopRealtimeListeners();
    _syncError = null;
    _posts.clear();
    _messages.clear();
    _directMessages.clear();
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
          .listen(
            _replaceNotifications,
            onError: (Object error) => _reportSyncError('Notifications', error),
          );
      try {
        await _loadSuki(uid);
      } catch (error) {
        debugPrint('Suki contacts failed to load: $error');
      }
      _watchDirectConversations(uid);
      if (role == 'household') {
        unawaited(_retryProviderNotifications(uid));
      }
      notifyListeners();
    } catch (error) {
      debugPrint('Could not start Firestore listeners: $error');
    }
  }

  void _watchPosts(String source, Query<Map<String, dynamic>> query) {
    _postSubscriptions.add(
      query.snapshots().listen((snapshot) {
        if (!snapshot.metadata.isFromCache) _markHealthy();
        final ids = snapshot.docs.map((doc) => doc.id).toSet();
        _postSourceIds[source] = ids;
        for (final change in snapshot.docChanges) {
          if (change.type == DocumentChangeType.removed) {
            if (!_postSourceIds.values.any(
              (set) => set.contains(change.doc.id),
            )) {
              final index = _posts.indexWhere((p) => p.id == change.doc.id);
              final gone = index == -1 ? null : _posts[index];
              // A post I sent an offer on stays visible as "not available"
              // instead of disappearing.
              if (gone != null &&
                  gone.householdUid != _uid &&
                  gone.offers.any((o) => o.providerUid == _uid)) {
                gone.takenByOther = true;
              } else {
                _posts.removeWhere((post) => post.id == change.doc.id);
              }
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
            // Keep the offer listener writing into the current post object.
            final sub = _offerSubscriptions.remove(post.id);
            if (sub != null) unawaited(sub.cancel());
          }
          if (!post.requiresPrivacyMigration &&
              !post.privateDetailsLoaded &&
              (post.householdUid == _uid || post.acceptedProviderUid == _uid)) {
            unawaited(_loadPrivateDetails(post));
          }
          _watchOffers(post);
          // Keep loading the chat after the pickup is finished or
          // cancelled, so the conversation history never disappears.
          if ((post.status == PostStatus.accepted || post.status.isClosed) &&
              post.acceptedProviderUid != null &&
              (post.householdUid == _uid || post.acceptedProviderUid == _uid)) {
            _watchPostMessages(post.id, _uid!);
          }
        }
        notifyListeners();
      }, onError: (Object error) => _reportSyncError('Posts ($source)', error)),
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
    if (post.householdUid != uid) {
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
    }, onError: (Object error) => _reportSyncError('Offers', error));
  }

  PostMessage _postMessageFromDoc(
    String postId,
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data();
    return PostMessage(
      id: doc.id,
      postId: postId,
      fromUsername: (data['fromUsername'] as String?) ?? '',
      fromName: (data['fromName'] as String?) ?? '',
      toUsername: (data['toUsername'] as String?) ?? '',
      text: (data['text'] as String?) ?? '',
      photoUrl: data['photoUrl'] as String?,
      read: data['read'] == true,
      sentAt: _date(data['sentAt']),
    );
  }

  /// Replaces one side (sent or received) of a post chat. Only the two
  /// people in the collection can read it, so no username filter is needed.
  void _setMessageSide(String postId, String side, List<PostMessage> list) {
    final sides = _messageSnapshots.putIfAbsent(postId, () => {});
    sides[side] = list;
    _messages.removeWhere((message) => message.postId == postId);
    final seen = <String>{};
    for (final part in sides.values) {
      for (final message in part) {
        if (seen.add(message.id)) _messages.add(message);
      }
    }
    notifyListeners();
  }

  /// Loads the saved chat of a collection once (also after the pickup is
  /// collected, sold or cancelled) and keeps it live. Returns an error
  /// message, or null when it worked.
  Future<String?> loadPostMessages(String postId) async {
    final uid = _uid;
    if (uid == null) return null;
    _watchPostMessages(postId, uid);
    final ref = _db
        .collection('conversations')
        .doc(postId)
        .collection('messages');
    try {
      final snaps = await Future.wait([
        ref.where('fromUid', isEqualTo: uid).get(),
        ref.where('toUid', isEqualTo: uid).get(),
      ]);
      _setMessageSide(
        postId,
        'from',
        snaps[0].docs.map((doc) => _postMessageFromDoc(postId, doc)).toList(),
      );
      _setMessageSide(
        postId,
        'to',
        snaps[1].docs.map((doc) => _postMessageFromDoc(postId, doc)).toList(),
      );
      return null;
    } catch (error) {
      debugPrint('Loading messages for $postId failed: $error');
      return 'Could not load the messages: ${friendlyError(error)}';
    }
  }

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
      _setMessageSide(
        postId,
        direction,
        snapshot.docs.map((doc) => _postMessageFromDoc(postId, doc)).toList(),
      );
    }

    subscriptions.add(
      ref
          .where('fromUid', isEqualTo: uid)
          .snapshots()
          .listen(
            (snapshot) => onSnapshot('from', snapshot),
            onError: (Object e) => _reportSyncError('Messages', e),
          ),
    );
    subscriptions.add(
      ref
          .where('toUid', isEqualTo: uid)
          .snapshots()
          .listen(
            (snapshot) => onSnapshot('to', snapshot),
            onError: (Object e) => _reportSyncError('Messages', e),
          ),
    );
    _messageSubscriptions[postId] = subscriptions;
  }

  void _replaceNotifications(QuerySnapshot<Map<String, dynamic>> snapshot) {
    if (!snapshot.metadata.isFromCache) _markHealthy();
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
        .listen(
          (snapshot) {
            for (final doc in snapshot.docs) {
              _watchDirectMessages(doc.id, uid);
            }
          },
          onError: (Object e) =>
              debugPrint('Direct conversation listener failed: $e'),
        );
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
          .listen(
            (snapshot) => onSnapshot('from', snapshot),
            onError: (Object e) =>
                debugPrint('Direct messages (from) failed: $e'),
          ),
    );
    subscriptions.add(
      ref
          .where('toUid', isEqualTo: uid)
          .snapshots()
          .listen(
            (snapshot) => onSnapshot('to', snapshot),
            onError: (Object e) =>
                debugPrint('Direct messages (to) failed: $e'),
          ),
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
    _reconnectTimer?.cancel();
    _stopRealtimeListeners();
    super.dispose();
  }

  Future<void> _savePost(RecyclablePost post, {bool isNew = false}) async {
    final uid = _uid;
    if (uid == null) {
      throw StateError('A signed-in account is required to save this post.');
    }
    post.householdUid ??= uid;
    var photoUrl = post.photoUrl;
    if (post.photo != null && (photoUrl == null || photoUrl.isEmpty)) {
      // A failed photo upload must never stop the post from being saved
      // (Firebase Storage needs the Blaze plan). MediaService falls back to
      // Firestore for small photos.
      try {
        photoUrl = await MediaService.upload(
          storagePath: 'posts/${post.householdUid}/${post.id}/photo.jpg',
          mediaId: 'post_${post.id}',
          bytes: post.photo!,
          extension: 'jpg',
        );
      } catch (error) {
        debugPrint('Post photo upload failed, saving without photo: $error');
        photoUrl = null;
      }
    }
    final postRef = _db.collection('posts').doc(post.id);
    final isOwner = uid == post.householdUid;
    final publicData = <String, dynamic>{
      'householdUid': post.householdUid,
      'householdUsername': post.householdUsername,
      'householdName': post.anonymous ? 'Anonymous household' : 'Household',
      'material': post.material,
      'quantity': post.quantity,
      'unit': post.unit,
      // Only the barangay is public. The coordinates are the city center,
      // so nobody can find the house before an offer is accepted.
      'areaLabel': areaLabelFor(post.barangay),
      'approxLatitude': oroquietaCenter.latitude,
      'approxLongitude': oroquietaCenter.longitude,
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
      'createdAt': isNew
          ? FieldValue.serverTimestamp()
          : Timestamp.fromDate(post.createdAt),
      'updatedAt': FieldValue.serverTimestamp(),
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

  Future<void> _saveOffer(
    RecyclablePost post,
    PriceOffer offer, {
    required bool isNew,
  }) async {
    final uid = _uid;
    if (uid == null) {
      throw StateError('A signed-in account is required to save this offer.');
    }
    if (post.householdUid == null) {
      throw StateError('The household account could not be verified.');
    }
    await _db
        .collection('posts')
        .doc(post.id)
        .collection('offers')
        .doc(offer.id)
        .set({
          'postId': post.id,
          'householdId': post.householdUid,
          'offererId': uid,
          'offererRole': offer.isJunkShop ? 'junkShop' : 'collector',
          'price': offer.amount,
          'createdAt': isNew
              ? FieldValue.serverTimestamp()
              : Timestamp.fromDate(offer.sentAt),
          'collectorUsername': offer.collectorUsername,
          'providerUid': uid,
          'collectorName': offer.collectorName,
          'collectorPhone': offer.collectorPhone,
          'isJunkShop': offer.isJunkShop,
          'amount': offer.amount,
          'unit': offer.unit,
          'message': offer.message,
          'status': offer.status.name,
          'sentAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
  }

  /// FIX: takes the recipient uid directly instead of looking it up by
  /// username (that query was always denied by the security rules).
  Future<void> _savePostMessage(
    PostMessage message, {
    required String toUid,
    Uint8List? photoBytes,
  }) async {
    final uid = _uid;
    if (uid == null) {
      throw StateError('A signed-in account is required to send messages.');
    }
    String? photoUrl;
    if (photoBytes != null) {
      photoUrl = await MediaService.upload(
        storagePath: 'messages/${message.postId}/${message.id}.jpg',
        mediaId: 'msg_${message.id}',
        bytes: photoBytes,
        extension: 'jpg',
      );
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
          'sentAt': FieldValue.serverTimestamp(),
          'createdAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
  }

  Future<void> _saveDirectMessage(
    DirectMessage message, {
    Uint8List? photoBytes,
  }) async {
    final uid = _uid;
    if (uid == null) {
      throw StateError('A signed-in account is required to send messages.');
    }
    final toUid = await _uidForUsername(message.toUsername);
    if (toUid == null) {
      throw StateError('The direct-message recipient could not be verified.');
    }
    final conversationId = [message.fromUsername, message.toUsername]..sort();
    final conversationKey = conversationId.join('__');
    await _db.collection('directConversations').doc(conversationKey).set({
      'memberUids': [uid, toUid]..sort(),
      'memberUsernames': conversationId,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    String? photoUrl;
    if (photoBytes != null) {
      photoUrl = await MediaService.upload(
        storagePath: 'messages/$conversationKey/${message.id}.jpg',
        mediaId: 'dm_${message.id}',
        bytes: photoBytes,
        extension: 'jpg',
      );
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
          'sentAt': FieldValue.serverTimestamp(),
          'createdAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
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
      'addedAt': FieldValue.serverTimestamp(),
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
      debugPrint('Private pickup details failed: $error');
      post.privateDetailsError =
          'Could not load private pickup details. Please try again. '
          '${friendlyError(error)}';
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
          : (data['areaLabel'] as String?) ?? 'Oroquieta City',
      barangay: ((data['areaLabel'] as String?) ?? '')
          .replaceAll(', Oroquieta City', '')
          .replaceAll('Oroquieta City', '')
          .replaceAll('Approximate pickup area', '')
          .trim(),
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
    final amount = ((data['price'] ?? data['amount']) as num?)?.toDouble();
    if (amount == null) return null;
    return PriceOffer(
      id: id,
      postId: postId,
      collectorUsername: (data['collectorUsername'] as String?) ?? '',
      collectorName: (data['collectorName'] as String?) ?? '',
      collectorPhone: (data['collectorPhone'] as String?) ?? '',
      isJunkShop:
          data['isJunkShop'] == true || data['offererRole'] == 'junkShop',
      providerUid:
          (data['offererId'] as String?) ?? data['providerUid'] as String?,
      amount: amount,
      unit: (data['unit'] as String?) ?? 'total',
      message: (data['message'] as String?) ?? '',
      status: OfferStatus.values.firstWhere(
        (value) => value.name == data['status'],
        orElse: () => OfferStatus.pending,
      ),
      sentAt: _date(data['createdAt']) ?? _date(data['sentAt']),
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

  /// FIX: creates this user's public username -> uid entry once.
  Future<void> _ensureUsernameEntry(String uid, String username) async {
    try {
      final ref = _db.collection('usernames').doc(username);
      if (!(await ref.get()).exists) await ref.set({'uid': uid});
    } catch (error) {
      debugPrint('Username directory update failed: $error');
    }
  }

  /// FIX: looks up the public username directory first. The old version
  /// queried the users collection by username, which the rules always denied
  /// because household profiles are private.
  Future<String?> _uidForUsername(String username) async {
    try {
      final entry = await _db.collection('usernames').doc(username).get();
      final uid = entry.data()?['uid'] as String?;
      if (uid != null) return uid;
    } catch (error) {
      debugPrint('Username directory lookup failed: $error');
    }
    // Fallback for users who haven't logged in since the directory existed.
    final result = await _db
        .collection('publicProfiles')
        .where('username', isEqualTo: username)
        .limit(1)
        .get();
    return result.docs.isEmpty ? null : result.docs.first.id;
  }
}
