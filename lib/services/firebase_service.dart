import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';

import '../models/user_model.dart';
import '../models/activity_log.dart';

class FirebaseService {
  FirebaseService._();

  static final FirebaseAuth auth = FirebaseAuth.instance;
  static final FirebaseFirestore db = FirebaseFirestore.instance;
  static final FirebaseStorage storage = FirebaseStorage.instance;

  static String _role(UserRole value) => value.name;
  static String _idType(IdType value) => value.name;

  static Future<void> registerUser({required AppUser user}) async {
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
      'failedLoginAttempts': 0,
      'documentsSubmitted': false,
      'idDocumentName': user.idDocument?.name,
      'idBackDocumentName': user.idBackDocument?.name,
      'permitDocumentName': user.permitDocument?.name,
    };

    await db.collection('users').doc(firebaseUser.uid).set(profile);

    final documentData = <String, dynamic>{};
    await _uploadDocument(
      uid: firebaseUser.uid,
      document: user.idDocument,
      key: 'idFront',
      output: documentData,
    );
    await _uploadDocument(
      uid: firebaseUser.uid,
      document: user.idBackDocument,
      key: 'idBack',
      output: documentData,
    );
    await _uploadDocument(
      uid: firebaseUser.uid,
      document: user.permitDocument,
      key: 'permit',
      output: documentData,
    );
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

    return AppUser(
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
      status: AccountStatus.values.firstWhere(
        (value) => value.name == profile['status'],
        orElse: () => AccountStatus.pending,
      ),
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
      status: AccountStatus.values.firstWhere(
        (value) => value.name == data['status'],
        orElse: () => AccountStatus.pending,
      ),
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
    return auth.currentUser?.emailVerified ?? false;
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
      'message': message,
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

  static Future<void> updateProfile({
    required String uid,
    String? fullName,
    String? phone,
    String? address,
    Uint8List? profilePhoto,
  }) async {
    final values = <String, dynamic>{
      'fullName': ?fullName,
      'phone': ?phone,
      'address': ?address,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    await db.collection('users').doc(uid).set(values, SetOptions(merge: true));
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

  static Future<void> deleteUserProfile(String uid) {
    return db.collection('users').doc(uid).delete();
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
    final ref = storage.ref(path);
    await ref.putData(
      document.bytes,
      SettableMetadata(contentType: _contentType(document.extension)),
    );
    output['${key}DocumentName'] = document.name;
    output['${key}DocumentPath'] = path;
    output['${key}DocumentUrl'] = await ref.getDownloadURL();
    output['${key}DocumentSize'] = document.bytes.length;
  }

  static String _contentType(String extension) => switch (extension) {
    'jpg' || 'jpeg' => 'image/jpeg',
    'png' => 'image/png',
    'pdf' => 'application/pdf',
    'doc' => 'application/msword',
    'docx' =>
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    _ => 'application/octet-stream',
  };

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
