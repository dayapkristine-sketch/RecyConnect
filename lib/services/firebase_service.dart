import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';

import 'media_service.dart';
import '../models/user_model.dart';
import '../models/activity_log.dart';
import '../models/feedback_model.dart';

class FirebaseService {
  FirebaseService._();

  static final FirebaseAuth auth = FirebaseAuth.instance;
  static final FirebaseFirestore db = FirebaseFirestore.instance;
  static final FirebaseStorage storage = FirebaseStorage.instance;

  static Future<Map<String, List<String>>?> loadSystemSettings() async {
    final snapshot = await db
        .collection('appConfig')
        .doc('systemSettings')
        .get();
    if (!snapshot.exists) return null;
    final data = snapshot.data()!;
    return {
      'materialCategories': _stringList(data, 'materialCategories'),
      'measurementUnits': _stringList(data, 'measurementUnits'),
      'cancellationReasons': _stringList(data, 'cancellationReasons'),
    };
  }

  static Stream<Map<String, List<String>>?> watchSystemSettings() => db
      .collection('appConfig')
      .doc('systemSettings')
      .snapshots()
      .map((snapshot) {
        if (!snapshot.exists) return null;
        final data = snapshot.data()!;
        return {
          'materialCategories': _stringList(data, 'materialCategories'),
          'measurementUnits': _stringList(data, 'measurementUnits'),
          'cancellationReasons': _stringList(data, 'cancellationReasons'),
        };
      });

  static List<String> _stringList(Map<String, dynamic> data, String key) {
    final value = data[key];
    if (value is! List || value.any((item) => item is! String)) {
      throw StateError('The system setting "$key" is invalid.');
    }
    return value.cast<String>();
  }

  static Future<void> saveSystemSettings({
    required List<String> materialCategories,
    required List<String> measurementUnits,
    required List<String> cancellationReasons,
  }) async {
    final uid = auth.currentUser?.uid;
    if (uid == null) throw StateError('An administrator must be signed in.');
    await db.collection('appConfig').doc('systemSettings').set({
      'materialCategories': materialCategories,
      'measurementUnits': measurementUnits,
      'cancellationReasons': cancellationReasons,
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedByUid': uid,
    });
  }

  static String _role(UserRole value) => value.name;
  static String _idType(IdType value) => value.name;

  static Future<void> registerUser({required AppUser user}) async {
    // Check file sizes before the account is created, so a rejected upload
    // never leaves a half-registered account behind. Photos are compressed
    // automatically; PDF and Word files must already be small.
    for (final doc in [
      user.idDocument,
      user.idBackDocument,
      user.permitDocument,
    ]) {
      if (doc != null &&
          !MediaService.isImageExtension(doc.extension) &&
          doc.bytes.length > MediaService.maxFirestoreBytes) {
        throw FirebaseAuthException(
          code: 'document-too-large',
          message:
              '"${doc.name}" is too large. PDF and Word files must be under '
              '${MediaService.maxFirestoreBytes ~/ 1024} KB. Take a photo of '
              'the document (JPG/PNG) instead.',
        );
      }
    }
    final credential = await auth.createUserWithEmailAndPassword(
      email: user.email,
      password: user.password,
    );
    final firebaseUser = credential.user;
    if (firebaseUser == null) {
      throw FirebaseAuthException(
        code: 'user-null',
        message: 'Account creation failed.',
      );
    }

    await firebaseUser.updateDisplayName(user.fullName);
    await firebaseUser.sendEmailVerification();

    // Create the pending profile before uploading documents. This prevents a
    // slow/unstable connection from leaving an Auth account with no Firestore
    // profile, which would make it invisible to the admin approval list.
    final profile = <String, dynamic>{
      'uid': firebaseUser.uid,
      'fullName': user.fullName,
      'username': user.username,
      'email': user.email,
      'emailVerified': false,
      'role': _role(user.role),
      'idType': _idType(user.idType),
      'phone': user.phone,
      'address': user.address,
      'status': user.status.name,
      'createdAt': FieldValue.serverTimestamp(),
      'lastActive': FieldValue.serverTimestamp(),
      'documentsSubmitted': false,
      'idDocumentName': user.idDocument?.name,
      'idBackDocumentName': user.idBackDocument?.name,
      'permitDocumentName': user.permitDocument?.name,
    };

    await db.collection('users').doc(firebaseUser.uid).set(profile);

    // Upload the ID front, ID back and permit at the same time so the
    // documents are saved before the person leaves the screen.
    final documentData = <String, dynamic>{};
    await Future.wait([
      _uploadDocument(
        uid: firebaseUser.uid,
        document: user.idDocument,
        key: 'idFront',
        output: documentData,
      ),
      _uploadDocument(
        uid: firebaseUser.uid,
        document: user.idBackDocument,
        key: 'idBack',
        output: documentData,
      ),
      _uploadDocument(
        uid: firebaseUser.uid,
        document: user.permitDocument,
        key: 'permit',
        output: documentData,
      ),
    ]);
    await db.collection('users').doc(firebaseUser.uid).set({
      ...documentData,
      'documentsSubmitted': true,
    }, SetOptions(merge: true));
    await auth.signOut();
  }

  static Future<AppUser> signIn({
    required String identity,
    required String password,
  }) async {
    var email = identity.trim().toLowerCase();
    if (!email.contains('@')) {
      throw FirebaseAuthException(
        code: 'invalid-email',
        message: 'Please log in using the email address used to register.',
      );
    }

    final result = await auth.signInWithEmailAndPassword(
      email: email,
      password: password,
    );
    final firebaseUser = result.user;
    if (firebaseUser == null) {
      throw FirebaseAuthException(code: 'user-null');
    }
    await firebaseUser.reload();
    final refreshedUser = auth.currentUser;
    if (refreshedUser == null) {
      throw FirebaseAuthException(code: 'user-null');
    }
    final profileSnapshot = await db
        .collection('users')
        .doc(refreshedUser.uid)
        .get();
    if (!profileSnapshot.exists) {
      await auth.signOut();
      throw FirebaseAuthException(
        code: 'profile-missing',
        message: 'Your account profile is not ready. Please contact the administrator.',
      );
    }
    final profile = profileSnapshot.data() ?? <String, dynamic>{};
    await db.collection('users').doc(refreshedUser.uid).set({
      'lastActive': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    if (refreshedUser.emailVerified && profile['emailVerified'] != true) {
      await markEmailVerified();
      profile['emailVerified'] = true;
    }

    return AppUser(
      firebaseUid: refreshedUser.uid,
      fullName:
          (profile['fullName'] as String?) ??
          refreshedUser.displayName ??
          'RecyConnect user',
      username: (profile['username'] as String?) ?? email,
      password: '',
      email: refreshedUser.email ?? email,
      role: UserRole.values.firstWhere(
        (value) => value.name == profile['role'],
        orElse: () => UserRole.household,
      ),
      idType: IdType.values.firstWhere(
        (value) => value.name == profile['idType'],
        orElse: () => IdType.other,
      ),
      phone: (profile['phone'] as String?) ?? '',
      address: (profile['address'] as String?) ?? '',
      profilePhotoUrl: profile['profilePhotoUrl'] as String?,
      dropOffLatitude: (profile['dropOffLatitude'] as num?)?.toDouble(),
      dropOffLongitude: (profile['dropOffLongitude'] as num?)?.toDouble(),
      emailVerified: profile['emailVerified'] == true,
      status: AccountStatus.values.firstWhere(
        (value) => value.name == profile['status'],
        orElse: () => AccountStatus.pending,
      ),
      lastActive: _timestampDate(profile['lastActive']),
    );
  }

  /// Restores the signed-in Firebase session after an app/browser refresh.
  static Future<AppUser?> loadCurrentUserProfile() async {
    final firebaseUser = auth.currentUser;
    if (firebaseUser == null) return null;
    await firebaseUser.reload();
    final refreshedUser = auth.currentUser;
    if (refreshedUser == null) return null;
    final snapshot = await db.collection('users').doc(refreshedUser.uid).get();
    if (!snapshot.exists) return null;
    final data = snapshot.data() ?? <String, dynamic>{};
    return AppUser(
      firebaseUid: refreshedUser.uid,
      fullName:
          (data['fullName'] as String?) ??
          refreshedUser.displayName ??
          'RecyConnect user',
      username: (data['username'] as String?) ?? refreshedUser.email ?? '',
      password: '',
      email: refreshedUser.email ?? (data['email'] as String?) ?? '',
      role: UserRole.values.firstWhere(
        (value) => value.name == data['role'],
        orElse: () => UserRole.household,
      ),
      idType: IdType.values.firstWhere(
        (value) => value.name == data['idType'],
        orElse: () => IdType.other,
      ),
      phone: (data['phone'] as String?) ?? '',
      address: (data['address'] as String?) ?? '',
      profilePhotoUrl: data['profilePhotoUrl'] as String?,
      dropOffLatitude: (data['dropOffLatitude'] as num?)?.toDouble(),
      dropOffLongitude: (data['dropOffLongitude'] as num?)?.toDouble(),
      emailVerified: data['emailVerified'] == true,
      status: AccountStatus.values.firstWhere(
        (value) => value.name == data['status'],
        orElse: () => AccountStatus.pending,
      ),
      lastActive: _timestampDate(data['lastActive']),
    );
  }

  static Future<void> sendEmailVerification() async {
    final user = auth.currentUser;
    if (user == null) {
      throw FirebaseAuthException(
        code: 'no-current-user',
        message: 'No signed-in user was found.',
      );
    }
    await user.sendEmailVerification();
  }

  static Future<bool> reloadEmailVerification() async {
    final user = auth.currentUser;
    if (user == null) return false;
    await user.reload();
    final verified = auth.currentUser?.emailVerified ?? false;
    if (verified) await markEmailVerified();
    return verified;
  }

  /// Copies "email verified" from Firebase Auth to the profile so the admin's
  /// automatic checks can see it. The rules only accept `true` when the
  /// sign-in token itself says the email is verified.
  static Future<void> markEmailVerified() async {
    final user = auth.currentUser;
    if (user == null || !user.emailVerified) return;
    try {
      await user.getIdToken(true);
      await db.collection('users').doc(user.uid).set({
        'emailVerified': true,
      }, SetOptions(merge: true));
    } catch (error) {
      debugPrint('Could not save email verification: $error');
    }
  }

  static Future<void> sendPasswordReset(String email) {
    return auth.sendPasswordResetEmail(email: email.trim().toLowerCase());
  }

  static Future<void> signOut() => auth.signOut();

  static Future<void> saveActivityLog({
    required LogType type,
    required String message,
  }) async {
    final actorUid = auth.currentUser?.uid;
    if (actorUid == null) return;
    await db.collection('activityLogs').add({
      'actorUid': actorUid,
      'type': type.name,
      // The rules accept at most 500 characters.
      'message': message.length > 500 ? message.substring(0, 500) : message,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  static Future<List<ActivityLog>> loadActivityLogs({int limit = 200}) async {
    final snapshot = await db
        .collection('activityLogs')
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .get();
    return snapshot.docs.map((doc) {
      final data = doc.data();
      final type = LogType.values.firstWhere(
        (value) => value.name == data['type'],
        orElse: () => LogType.settings,
      );
      final timestamp = data['createdAt'];
      return ActivityLog(
        type: type,
        message: (data['message'] as String?) ?? 'Activity recorded',
        time: timestamp is Timestamp ? timestamp.toDate() : null,
      );
    }).toList();
  }

  static Future<String?> updateProfile({
    required String uid,
    String? fullName,
    String? phone,
    String? address,
    Uint8List? profilePhoto,
    String profilePhotoExtension = 'jpg',
    double? dropOffLatitude,
    double? dropOffLongitude,
  }) async {
    final values = <String, dynamic>{
      'fullName': ?fullName,
      'phone': ?phone,
      'address': ?address,
      'dropOffLatitude': ?dropOffLatitude,
      'dropOffLongitude': ?dropOffLongitude,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    String? photoUrl;
    if (profilePhoto != null) {
      if (profilePhoto.length >= 5 * 1024 * 1024) {
        throw ArgumentError('Profile photos must be smaller than 5 MiB.');
      }
      final extension = profilePhotoExtension.toLowerCase();
      if (!MediaService.isImageExtension(extension)) {
        throw ArgumentError('Choose a JPG, PNG, GIF, or WEBP image.');
      }
      photoUrl = await MediaService.upload(
        storagePath: 'users/$uid/profile/profile_image',
        mediaId: 'profile_$uid',
        bytes: profilePhoto,
        extension: extension,
        // Profile pictures are shown small, so 512 px is plenty and fast.
        maxSide: 512,
      );
      values['profilePhotoPath'] = 'users/$uid/profile/profile_image';
      values['profilePhotoUrl'] = photoUrl;
    }
    await db.collection('users').doc(uid).set(values, SetOptions(merge: true));
    return photoUrl;
  }

  // ---------------------------------------------------------------------
  // Public profiles: the only part of an account other users can see
  // (username, photo, role, verified check, member since, drop-off pin).
  // Full name, phone, address, email and documents stay private.
  // ---------------------------------------------------------------------

  static Map<String, dynamic> _publicProfileData(AppUser user) => {
    'uid': user.firebaseUid,
    'username': user.username,
    'role': user.role.name,
    'photoUrl': user.profilePhotoUrl,
    'verified': user.status == AccountStatus.approved,
    'dropOffLatitude': user.dropOffLatitude,
    'dropOffLongitude': user.dropOffLongitude,
    'memberSince': Timestamp.fromDate(user.createdAt),
    'updatedAt': FieldValue.serverTimestamp(),
  };

  /// Writes the public profile of [user]. Called when the user signs in or
  /// edits the profile, and by the admin when the status changes.
  static Future<void> syncPublicProfile(AppUser user) async {
    final uid = user.firebaseUid;
    if (uid == null || user.role == UserRole.admin) return;
    try {
      await db
          .collection('publicProfiles')
          .doc(uid)
          .set(_publicProfileData(user));
    } catch (error) {
      debugPrint('Public profile sync failed: $error');
    }
  }

  /// Admin only: creates or refreshes the public profiles of all accounts,
  /// so accounts made before this update appear in the directory.
  static Future<void> syncPublicProfiles(Iterable<AppUser> users) async {
    var batch = db.batch();
    var count = 0;
    for (final user in users) {
      final uid = user.firebaseUid;
      if (uid == null || user.role == UserRole.admin) continue;
      batch.set(
        db.collection('publicProfiles').doc(uid),
        _publicProfileData(user),
      );
      if (++count % 400 == 0) {
        await batch.commit();
        batch = db.batch();
      }
    }
    if (count % 400 != 0) await batch.commit();
  }

  static Future<void> deletePublicProfile(String uid) =>
      db.collection('publicProfiles').doc(uid).delete();

  /// Verified (approved) households, collectors and junk shops.
  static Future<List<AppUser>> loadPublicProfiles() async {
    final snapshot = await db
        .collection('publicProfiles')
        .where('verified', isEqualTo: true)
        .get();
    return snapshot.docs.map(_appUserFromPublic).toList();
  }

  static AppUser _appUserFromPublic(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data();
    final username = (data['username'] as String?) ?? 'user';
    return AppUser(
      firebaseUid: doc.id,
      // Other users only ever see the username.
      fullName: username,
      username: username,
      password: '',
      role: UserRole.values.firstWhere(
        (value) => value.name == data['role'],
        orElse: () => UserRole.household,
      ),
      profilePhotoUrl: data['photoUrl'] as String?,
      status: data['verified'] == true
          ? AccountStatus.approved
          : AccountStatus.pending,
      dropOffLatitude: (data['dropOffLatitude'] as num?)?.toDouble(),
      dropOffLongitude: (data['dropOffLongitude'] as num?)?.toDouble(),
      createdAt: _timestampDate(data['memberSince']),
    );
  }

  static Future<List<Rating>> loadRatings() async {
    final snapshot = await db.collectionGroup('ratings').get();
    return snapshot.docs.map(_ratingFromDoc).toList();
  }

  /// Live ratings so averages update without a manual refresh.
  static Stream<List<Rating>> watchRatings() => db
      .collectionGroup('ratings')
      .snapshots()
      .map((snapshot) => snapshot.docs.map(_ratingFromDoc).toList());

  static Rating _ratingFromDoc(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data();
    final targetUid = doc.reference.parent.parent?.id ?? '';
    final fromUid = (data['fromUid'] as String?) ?? doc.id;
    final toUid = (data['toUid'] as String?) ?? targetUid;
    return Rating(
      firebaseId: doc.id,
      from: _feedbackUser(data, 'from', fromUid),
      to: _feedbackUser(data, 'to', toUid),
      stars: (data['stars'] as num?)?.toInt() ?? 0,
      comment: (data['comment'] as String?) ?? '',
      createdAt: _timestampDate(data['createdAt']) ?? DateTime.now(),
    );
  }

  static Query<Map<String, dynamic>> _reportsQuery({
    required String reporterUid,
    required bool forAdmin,
  }) => forAdmin
      ? db.collection('reports')
      : db.collection('reports').where('reporterUid', isEqualTo: reporterUid);

  static Future<List<UserReport>> loadReports({
    required String reporterUid,
    required bool forAdmin,
  }) async {
    final snapshot = await _reportsQuery(
      reporterUid: reporterUid,
      forAdmin: forAdmin,
    ).get();
    return _reportsFromDocs(snapshot.docs);
  }

  /// Live reports so the admin list updates as soon as one is filed,
  /// resolved, or removed together with a deleted account.
  static Stream<List<UserReport>> watchReports({
    required String reporterUid,
    required bool forAdmin,
  }) => _reportsQuery(
    reporterUid: reporterUid,
    forAdmin: forAdmin,
  ).snapshots().map((snapshot) => _reportsFromDocs(snapshot.docs));

  static List<UserReport> _reportsFromDocs(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    final reports = docs.map((doc) {
      final data = doc.data();
      final statusName = data['status'] as String? ?? 'open';
      return UserReport(
        firebaseId: doc.id,
        reporter: _feedbackUser(
          data,
          'reporter',
          (data['reporterUid'] as String?) ?? '',
        ),
        reported: _feedbackUser(
          data,
          'reported',
          (data['reportedUid'] as String?) ?? '',
        ),
        reason: (data['reason'] as String?) ?? 'Other',
        details: (data['details'] as String?) ?? '',
        status: ReportStatus.values.firstWhere(
          (value) => value.name == statusName,
          orElse: () => ReportStatus.open,
        ),
        adminNote: data['adminNote'] as String?,
        createdAt: _timestampDate(data['createdAt']) ?? DateTime.now(),
      );
    }).toList();
    reports.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return reports;
  }

  /// FIX: the rules require names/usernames/roles to match the user
  /// documents exactly, so read them from Firestore instead of trusting the
  /// local AppUser objects (which can be stale or built from offer data).
  /// Saves a rating. Allowed only after a finished pickup between the two
  /// accounts ([postId] is that collection), in both directions: households
  /// rate collectors and junk shops, and they rate households back.
  /// Only usernames are stored, so reviews never show a full name.
  static Future<void> saveRating({
    required AppUser from,
    required AppUser to,
    required int stars,
    required String comment,
    required String postId,
  }) async {
    final fromUid = auth.currentUser?.uid;
    final toUid = to.firebaseUid;
    if (fromUid == null || toUid == null || fromUid == toUid) {
      throw StateError(
        'A valid signed-in user and rating target are required.',
      );
    }
    final snaps = await Future.wait([
      db.collection('users').doc(fromUid).get(),
      db.collection('publicProfiles').doc(toUid).get(),
    ]);
    final me = snaps[0].data();
    final target = snaps[1].data();
    if (me == null || target == null) {
      throw StateError('Could not load the account details for this rating.');
    }
    if (target['verified'] != true) {
      throw StateError('This account is not active, so it cannot be rated.');
    }
    await db
        .collection('users')
        .doc(toUid)
        .collection('ratings')
        .doc(fromUid)
        .set({
          'fromUid': fromUid,
          'fromName': me['username'],
          'fromUsername': me['username'],
          'fromRole': me['role'],
          'toUid': toUid,
          'toName': target['username'],
          'toUsername': target['username'],
          'toRole': target['role'],
          'postId': postId,
          'stars': stars.clamp(1, 5),
          'comment': comment.length > 200 ? comment.substring(0, 200) : comment,
          'createdAt': FieldValue.serverTimestamp(),
        });
  }

  static Future<void> deleteRating(Rating rating) async {
    final fromUid = rating.from.firebaseUid;
    final toUid = rating.to.firebaseUid;
    if (fromUid == null || toUid == null) {
      throw StateError('The rating is missing its account identifiers.');
    }
    await db
        .collection('users')
        .doc(toUid)
        .collection('ratings')
        .doc(fromUid)
        .delete();
  }

  static Future<String> createReport(UserReport report) async {
    final reporterUid = auth.currentUser?.uid;
    final reportedUid = report.reported.firebaseUid;
    if (reporterUid == null ||
        reportedUid == null ||
        reporterUid == reportedUid) {
      throw StateError('A valid signed-in reporter and target are required.');
    }
    final reporterReports = await db
        .collection('reports')
        .where('reporterUid', isEqualTo: reporterUid)
        .get();
    final hasOpenReport = reporterReports.docs.any((doc) {
      final data = doc.data();
      return data['reportedUid'] == reportedUid &&
          data['status'] == ReportStatus.open.name;
    });
    if (hasOpenReport) throw const DuplicateReportException();

    // The rules check these values against the saved accounts, so read
    // them from Firestore instead of trusting possibly stale local copies.
    final snaps = await Future.wait([
      db.collection('users').doc(reporterUid).get(),
      db.collection('publicProfiles').doc(reportedUid).get(),
    ]);
    final me = snaps[0].data() ?? const <String, dynamic>{};
    final target = snaps[1].data() ?? const <String, dynamic>{};
    final details = report.details.trim();
    final reason = report.reason.trim();
    final ref = db.collection('reports').doc();
    await ref.set({
      'reporterUid': reporterUid,
      'reporterName': me['fullName'] ?? report.reporter.fullName,
      'reporterUsername': me['username'] ?? report.reporter.username,
      'reporterRole': me['role'] ?? report.reporter.role.name,
      'reportedUid': reportedUid,
      'reportedName': target['username'] ?? report.reported.username,
      'reportedUsername': target['username'] ?? report.reported.username,
      'reportedRole': target['role'] ?? report.reported.role.name,
      'reason': reason.length > 80 ? reason.substring(0, 80) : reason,
      'details': details.length > 300 ? details.substring(0, 300) : details,
      'status': ReportStatus.open.name,
      'adminNote': null,
      'createdAt': FieldValue.serverTimestamp(),
    });
    return ref.id;
  }

  static Future<void> updateReportStatus({
    required String reportId,
    required ReportStatus status,
    required String? adminNote,
  }) async {
    await db.collection('reports').doc(reportId).update({
      'status': status.name,
      'adminNote': adminNote,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  static AppUser _feedbackUser(
    Map<String, dynamic> data,
    String prefix,
    String uid,
  ) {
    final roleName = data['${prefix}Role'] as String?;
    return AppUser(
      firebaseUid: uid,
      fullName: (data['${prefix}Name'] as String?) ?? 'RecyConnect user',
      username: (data['${prefix}Username'] as String?) ?? uid,
      password: '',
      role: UserRole.values.firstWhere(
        (value) => value.name == roleName,
        orElse: () => UserRole.household,
      ),
      status: AccountStatus.approved,
    );
  }

  static Future<List<AppUser>> loadUsersForAdmin() async {
    final snapshots = await Future.wait([
      db.collection('users').get(),
      // Keep older deployments visible while their records are migrated to
      // the canonical `users` collection.
      db.collection('user').get(),
    ]);
    final byUid = <String, AppUser>{};
    for (final snapshot in snapshots) {
      for (final doc in snapshot.docs) {
        final user = _appUserFromDoc(doc);
        byUid[user.firebaseUid ?? doc.id] = user;
      }
    }
    return byUid.values.toList();
  }

  /// Streams user changes so the admin approval list stays current while open.
  static Stream<List<AppUser>> watchUsersForAdmin() {
    return db
        .collection('users')
        .snapshots()
        .map((snapshot) => snapshot.docs.map(_appUserFromDoc).toList());
  }

  static AppUser _appUserFromDoc(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data();
    return AppUser(
      firebaseUid: (data['uid'] as String?) ?? doc.id,
      fullName: (data['fullName'] as String?) ?? 'RecyConnect user',
      username: (data['username'] as String?) ?? doc.id,
      password: '',
      email: (data['email'] as String?) ?? '',
      role: UserRole.values.firstWhere(
        (value) => value.name == data['role'],
        orElse: () => UserRole.household,
      ),
      idType: IdType.values.firstWhere(
        (value) => value.name == data['idType'],
        orElse: () => IdType.other,
      ),
      phone: (data['phone'] as String?) ?? '',
      address: (data['address'] as String?) ?? '',
      profilePhotoUrl: data['profilePhotoUrl'] as String?,
      dropOffLatitude: (data['dropOffLatitude'] as num?)?.toDouble(),
      dropOffLongitude: (data['dropOffLongitude'] as num?)?.toDouble(),
      emailVerified: data['emailVerified'] == true,
      status: AccountStatus.values.firstWhere(
        (value) => value.name == data['status'],
        orElse: () => AccountStatus.pending,
      ),
      rejectionReason: data['rejectionReason'] as String?,
      // Older registrations required documents in the app but did not save
      // a metadata flag. Keep those existing pending/approved profiles
      // actionable after migrating the admin list to Firestore.
      documentsSubmitted:
          data['documentsSubmitted'] == true ||
          data['status'] == AccountStatus.pending.name ||
          data['status'] == AccountStatus.approved.name,
      idDocument: _uploadedDocFromData(data, 'idFront'),
      idBackDocument: _uploadedDocFromData(data, 'idBack'),
      permitDocument: _uploadedDocFromData(data, 'permit'),
      createdAt: _timestampDate(data['createdAt']),
      lastActive: _timestampDate(data['lastActive']),
    );
  }

  static Future<void> updateUserAdminFields({
    required String uid,
    AccountStatus? status,
    String? rejectionReason,
    UserRole? role,
  }) async {
    final values = <String, dynamic>{
      'updatedAt': FieldValue.serverTimestamp(),
      if (status != null) ...{
        'status': status.name,
        'rejectionReason': rejectionReason,
      },
      if (role != null) 'role': role.name,
    };
    await db.collection('users').doc(uid).set(values, SetOptions(merge: true));
  }

  /// FIX: deletes the profile AND everything that points at it (reports by
  /// or about the user, ratings given or received, the username entry), so
  /// a deleted account no longer shows up in the admin reports list.
  /// Removes an account and the data that belongs to it (PIT item 20).
  ///
  /// Removed: profile, public profile, username, ratings given and received,
  /// reports, uploaded photos and ID documents, push tokens, notifications,
  /// favourites, offers made, the contact details and address of every post,
  /// and open or cancelled posts with the offers on them.
  ///
  /// Kept on purpose: finished pickups and chat messages, because the other
  /// person still needs their own history. Without a profile document every
  /// rule refuses the account, so it can no longer use the app. The login
  /// record in Firebase Authentication can only be removed in the Firebase
  /// Console (the admin dialog says so).
  static Future<void> deleteUserProfile(String uid) async {
    final userRef = db.collection('users').doc(uid);
    final refs = <String, DocumentReference<Map<String, dynamic>>>{};

    void add(DocumentReference<Map<String, dynamic>> ref) =>
        refs[ref.path] = ref;
    void addAll(QuerySnapshot<Map<String, dynamic>> snap) {
      for (final doc in snap.docs) {
        add(doc.reference);
      }
    }

    // One failed lookup must not stop the account from being removed.
    Future<void> collect(String what, Future<void> Function() job) async {
      try {
        await job();
      } catch (error) {
        debugPrint('Delete account: could not collect $what: $error');
      }
    }

    await Future.wait([
      collect('reports', () async {
        addAll(
          await db
              .collection('reports')
              .where('reporterUid', isEqualTo: uid)
              .get(),
        );
        addAll(
          await db
              .collection('reports')
              .where('reportedUid', isEqualTo: uid)
              .get(),
        );
      }),
      collect('ratings', () async {
        addAll(await userRef.collection('ratings').get());
        final all = await db.collectionGroup('ratings').get();
        for (final doc in all.docs) {
          if (doc.data()['fromUid'] == uid) add(doc.reference);
        }
      }),
      collect('uploaded files', () async {
        addAll(
          await db.collection('media').where('ownerUid', isEqualTo: uid).get(),
        );
      }),
      collect('push tokens', () async {
        addAll(await userRef.collection('devices').get());
      }),
      collect('notifications', () async {
        addAll(
          await db
              .collection('notifications')
              .where('toUid', isEqualTo: uid)
              .get(),
        );
      }),
      collect('favourites', () async {
        addAll(
          await db
              .collection('favorites')
              .where('ownerUid', isEqualTo: uid)
              .get(),
        );
      }),
      collect('offers', () async {
        final all = await db.collectionGroup('offers').get();
        for (final doc in all.docs) {
          if (doc.data()['offererId'] == uid) add(doc.reference);
        }
      }),
      collect('posts', () async {
        final posts = await db
            .collection('posts')
            .where('householdUid', isEqualTo: uid)
            .get();
        for (final post in posts.docs) {
          // Address and phone are always removed.
          addAll(await post.reference.collection('private').get());
          final status = post.data()['status'];
          if (status == 'posted' || status == 'cancelled') {
            add(post.reference);
            addAll(await post.reference.collection('offers').get());
          }
        }
      }),
    ]);

    final profile = await userRef.get();
    final username = profile.data()?['username'] as String?;
    if (username != null && username.isNotEmpty) {
      add(db.collection('usernames').doc(username));
    }
    add(db.collection('publicProfiles').doc(uid));
    add(userRef); // last, so a half-finished delete can be repeated

    final all = refs.values.toList();
    for (var i = 0; i < all.length; i += 400) {
      final batch = db.batch();
      for (final ref in all.skip(i).take(400)) {
        batch.delete(ref);
      }
      await batch.commit();
    }
  }

  static DateTime? _timestampDate(dynamic value) =>
      value is Timestamp ? value.toDate() : null;

  static Future<void> _uploadDocument({
    required String uid,
    required UploadedDoc? document,
    required String key,
    required Map<String, dynamic> output,
  }) async {
    if (document == null) return;
    final extension = document.extension.isEmpty ? 'bin' : document.extension;
    final path =
        'users/$uid/verification/${key}_${DateTime.now().microsecondsSinceEpoch}.$extension';
    // Falls back to Firestore (private, admin + owner only) when Firebase
    // Storage is not available on the free plan.
    final url = await MediaService.upload(
      storagePath: path,
      mediaId: 'doc_${uid}_$key',
      bytes: document.bytes,
      extension: extension,
      private: true,
    );
    output['${key}DocumentName'] = document.name;
    output['${key}DocumentPath'] = path;
    output['${key}DocumentUrl'] = url;
    output['${key}DocumentSize'] = document.bytes.length;
  }

  static UploadedDoc? _uploadedDocFromData(
    Map<String, dynamic> data,
    String key,
  ) {
    final name = data['${key}DocumentName'] as String?;
    final url = data['${key}DocumentUrl'] as String?;
    if (name == null || url == null) return null;
    return UploadedDoc(
      name: name,
      bytes: Uint8List(0),
      remoteUrl: url,
      sizeBytes: (data['${key}DocumentSize'] as num?)?.toInt(),
    );
  }
}

class DuplicateReportException implements Exception {
  const DuplicateReportException();
}
