import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/friendly_error.dart';
import '../utils/password_policy.dart';

/// Security features required by the PIT checklist:
/// * login lockout after repeated failed attempts (items 12, 13)
/// * change password (item 5)
/// * security incident reports (item 18)
/// * data backup and restore for the administrator (items 16, 17)
class SecurityService {
  SecurityService._();

  static FirebaseFirestore get _db => FirebaseFirestore.instance;
  static FirebaseAuth get _auth => FirebaseAuth.instance;

  // ---------------------------------------------------------------------------
  // Login lockout
  // ---------------------------------------------------------------------------

  static const int maxFailedAttempts = 5;
  static const Duration lockDuration = Duration(minutes: 15);

  static String _key(String identity) =>
      identity.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9@._-]'), '');

  /// Time left before this account can try again, or null when not locked.
  static Future<Duration?> lockRemaining(String identity) async {
    final prefs = await SharedPreferences.getInstance();
    final until = prefs.getInt('lock_until_${_key(identity)}');
    if (until == null) return null;
    final left = DateTime.fromMillisecondsSinceEpoch(until)
        .difference(DateTime.now());
    if (left.isNegative) {
      await prefs.remove('lock_until_${_key(identity)}');
      await prefs.remove('lock_fail_${_key(identity)}');
      return null;
    }
    return left;
  }

  /// Records a wrong password. Returns a message for the user.
  static Future<String> recordFailure(String identity) async {
    final prefs = await SharedPreferences.getInstance();
    final key = _key(identity);
    final count = (prefs.getInt('lock_fail_$key') ?? 0) + 1;
    await prefs.setInt('lock_fail_$key', count);
    // Kept for the activity log after the next successful sign-in.
    await prefs.setInt(
      'lock_total_$key',
      (prefs.getInt('lock_total_$key') ?? 0) + 1,
    );
    if (count >= maxFailedAttempts) {
      await prefs.setInt(
        'lock_until_$key',
        DateTime.now().add(lockDuration).millisecondsSinceEpoch,
      );
      return 'Too many failed attempts. This account is locked on this device '
          'for ${lockDuration.inMinutes} minutes.';
    }
    final left = maxFailedAttempts - count;
    return 'Incorrect email/username or password. '
        '$left attempt${left == 1 ? '' : 's'} left before a '
        '${lockDuration.inMinutes}-minute lock.';
  }

  /// Clears the counter after a successful sign-in and returns how many
  /// failed attempts happened before it (for the admin activity log).
  static Future<int> resetAfterSuccess(String identity) async {
    final prefs = await SharedPreferences.getInstance();
    final key = _key(identity);
    final total = prefs.getInt('lock_total_$key') ?? 0;
    await prefs.remove('lock_fail_$key');
    await prefs.remove('lock_until_$key');
    await prefs.remove('lock_total_$key');
    return total;
  }

  static String formatWait(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return m > 0 ? '$m min ${s.toString().padLeft(2, '0')} s' : '$s s';
  }

  // ---------------------------------------------------------------------------
  // Change password
  // ---------------------------------------------------------------------------

  /// Returns null on success, otherwise a readable error.
  static Future<String?> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final user = _auth.currentUser;
    final email = user?.email;
    if (user == null || email == null) {
      return 'Your session has expired. Please log in again.';
    }
    final policy = validatePassword(newPassword);
    if (policy != null) return '$policy.';
    if (newPassword == currentPassword) {
      return 'The new password must be different from the current one.';
    }
    try {
      await user.reauthenticateWithCredential(
        EmailAuthProvider.credential(email: email, password: currentPassword),
      );
      await user.updatePassword(newPassword);
      return null;
    } on FirebaseAuthException catch (error) {
      return switch (error.code) {
        'wrong-password' ||
        'invalid-credential' => 'Your current password is incorrect.',
        'weak-password' => 'The new password is too weak.',
        'too-many-requests' => 'Too many attempts. Try again later.',
        'network-request-failed' => 'Please check your internet connection.',
        'requires-recent-login' => 'Please log out and log in again first.',
        _ => 'Could not change the password. Please try again.',
      };
    } catch (_) {
      return 'Could not change the password. Please try again.';
    }
  }

  // ---------------------------------------------------------------------------
  // Security incident reports
  // ---------------------------------------------------------------------------

  static const incidentCategories = [
    'Someone else used my account',
    'Suspicious message or scam',
    'My personal information was exposed',
    'App bug that shows other users\' data',
    'Other security concern',
    'Something in the app is not working',
  ];

  static Future<String?> submitIncident({
    required String reporterName,
    required String reporterUsername,
    required String category,
    required String details,
  }) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return 'Please log in again first.';
    final text = details.trim();
    if (text.length < 10) {
      return 'Please describe what happened (at least 10 characters).';
    }
    try {
      await _db.collection('securityReports').add({
        'reporterUid': uid,
        'reporterName': reporterName,
        'reporterUsername': reporterUsername,
        'category': category,
        'details': text.length > 1000 ? text.substring(0, 1000) : text,
        'status': 'open',
        'adminNote': '',
        'createdAt': FieldValue.serverTimestamp(),
      });
      return null;
    } catch (error) {
      debugPrint('Security report failed: $error');
      return 'Could not send the report. Please try again. ${friendlyError(error)}';
    }
  }

  /// The admin sees every report; other users see only their own.
  static Stream<List<SecurityIncident>> watchIncidents({required bool admin}) {
    final uid = _auth.currentUser?.uid ?? '';
    Query<Map<String, dynamic>> query = _db.collection('securityReports');
    if (!admin) query = query.where('reporterUid', isEqualTo: uid);
    return query.snapshots().map((snap) {
      final list = snap.docs.map(SecurityIncident.fromDoc).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
  }

  static Future<String?> resolveIncident(String id, String note) async {
    try {
      await _db.collection('securityReports').doc(id).update({
        'status': 'resolved',
        'adminNote': note.trim(),
        'resolvedAt': FieldValue.serverTimestamp(),
      });
      return null;
    } catch (_) {
      return 'Could not update the report.';
    }
  }

  // ---------------------------------------------------------------------------
  // Backup and restore (admin only)
  // ---------------------------------------------------------------------------

  /// Backup file format. Version 2 also covers public profiles, uploaded
  /// photos and documents (`media`), chat messages, notifications and
  /// favourites. Version 1 files can still be restored.
  static const backupVersion = 2;

  static const _topCollections = [
    'users',
    'usernames',
    'publicProfiles',
    'posts',
    'collections',
    'reports',
    'securityReports',
    'appConfig',
    'directConversations',
    'notifications',
    'favorites',
    'media',
    'activityLogs',
  ];

  /// Collections written back on restore. Activity logs are never rewritten
  /// so the audit trail cannot be changed. `conversations` holds the chat
  /// messages (`conversations/{id}/messages`). Push tokens are not backed up:
  /// each phone registers a new one when the user signs in.
  static const _restorable = {
    'users',
    'usernames',
    'publicProfiles',
    'posts',
    'collections',
    'reports',
    'securityReports',
    'appConfig',
    'directConversations',
    'notifications',
    'favorites',
    'media',
    'conversations',
  };

  static const _restorableSub = {'private', 'offers', 'ratings', 'messages'};

  static Object? _encode(Object? v) {
    if (v is Timestamp) return {'__ts': v.millisecondsSinceEpoch};
    if (v is GeoPoint) {
      return {
        '__geo': [v.latitude, v.longitude],
      };
    }
    if (v is Map) return v.map((k, val) => MapEntry('$k', _encode(val)));
    if (v is List) return v.map(_encode).toList();
    return v;
  }

  static Object? _decode(Object? v) {
    if (v is Map) {
      if (v.length == 1 && v['__ts'] is int) {
        return Timestamp.fromMillisecondsSinceEpoch(v['__ts'] as int);
      }
      if (v.length == 1 && v['__geo'] is List) {
        final g = v['__geo'] as List;
        return GeoPoint((g[0] as num).toDouble(), (g[1] as num).toDouble());
      }
      return v.map((k, val) => MapEntry('$k', _decode(val)));
    }
    if (v is List) return v.map(_decode).toList();
    return v;
  }

  /// Reads every collection into one JSON file. Returns the bytes and a
  /// short summary such as "users: 12, posts: 30".
  ///
  /// The file contains personal data (and ID documents), so the admin must
  /// store it somewhere private.
  static Future<(Uint8List, String)> createBackup() async {
    final docs = <String, Object?>{};
    final counts = <String, int>{};

    Future<QuerySnapshot<Map<String, dynamic>>> addCollection(
      CollectionReference<Map<String, dynamic>> c,
    ) async {
      final snap = await c.get();
      for (final d in snap.docs) {
        docs[d.reference.path] = _encode(d.data());
      }
      final name = c.path.split('/').last;
      counts[name] = (counts[name] ?? 0) + snap.docs.length;
      return snap;
    }

    final top = <String, QuerySnapshot<Map<String, dynamic>>>{};
    for (final name in _topCollections) {
      top[name] = await addCollection(_db.collection(name));
    }
    // Sub-collections that hold important data. Chat messages live under
    // `conversations/{postId or direct conversation id}/messages`.
    for (final p in top['posts']!.docs) {
      await addCollection(p.reference.collection('private'));
      await addCollection(p.reference.collection('offers'));
      await addCollection(
        _db.collection('conversations').doc(p.id).collection('messages'),
      );
    }
    for (final c in top['directConversations']!.docs) {
      await addCollection(
        _db.collection('conversations').doc(c.id).collection('messages'),
      );
    }
    for (final u in top['users']!.docs) {
      await addCollection(u.reference.collection('ratings'));
    }

    final payload = {
      'app': 'RecyConnect',
      'version': backupVersion,
      'createdAt': DateTime.now().toIso8601String(),
      'counts': counts,
      'documents': docs,
    };
    final bytes = Uint8List.fromList(
      utf8.encode(const JsonEncoder.withIndent(' ').convert(payload)),
    );
    final summary = counts.entries
        .where((e) => e.value > 0)
        .map((e) => '${e.key}: ${e.value}')
        .join(', ');
    return (bytes, summary);
  }

  /// Writes the documents in a backup back to Firestore. Existing documents
  /// are merged, missing ones are recreated. Returns a summary.
  static Future<String> restoreBackup(Uint8List bytes) async {
    const notABackup = UserMessageException(
      'This is not a RecyConnect backup file.',
    );
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(bytes));
    } catch (_) {
      throw notABackup;
    }
    if (decoded is! Map || decoded['app'] != 'RecyConnect') throw notABackup;
    final version = decoded['version'];
    if (version is! int || version < 1 || version > backupVersion) {
      throw const UserMessageException(
        'This backup was made by a different version of the app.',
      );
    }
    final documents = decoded['documents'];
    if (documents is! Map) {
      throw const UserMessageException('The backup file is damaged.');
    }

    var batch = _db.batch();
    var pending = 0;
    var restored = 0;
    var skipped = 0;
    for (final entry in documents.entries) {
      final path = entry.key;
      if (path is! String) {
        skipped++;
        continue;
      }
      final segments = path.split('/');
      final topLevel = segments.first;
      final sub = segments.length >= 4 ? segments[2] : null;
      final allowed =
          _restorable.contains(topLevel) &&
          segments.length <= 4 &&
          (sub == null || _restorableSub.contains(sub));
      if (!allowed || segments.length.isOdd || entry.value is! Map) {
        skipped++;
        continue;
      }
      batch.set(
        _db.doc(path),
        Map<String, dynamic>.from(_decode(entry.value) as Map),
        SetOptions(merge: true),
      );
      pending++;
      restored++;
      if (pending == 400) {
        await batch.commit();
        batch = _db.batch();
        pending = 0;
      }
    }
    if (pending > 0) await batch.commit();
    return 'Restored $restored record(s)'
        '${skipped > 0 ? ', skipped $skipped (logs are never overwritten)' : ''}.';
  }
}

class SecurityIncident {
  SecurityIncident({
    required this.id,
    required this.reporterName,
    required this.reporterUsername,
    required this.category,
    required this.details,
    required this.status,
    required this.adminNote,
    required this.createdAt,
  });

  final String id;
  final String reporterName;
  final String reporterUsername;
  final String category;
  final String details;
  final String status;
  final String adminNote;
  final DateTime createdAt;

  bool get isOpen => status == 'open';

  factory SecurityIncident.fromDoc(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final d = doc.data();
    final created = d['createdAt'];
    return SecurityIncident(
      id: doc.id,
      reporterName: d['reporterName'] as String? ?? '',
      reporterUsername: d['reporterUsername'] as String? ?? '',
      category: d['category'] as String? ?? '',
      details: d['details'] as String? ?? '',
      status: d['status'] as String? ?? 'open',
      adminNote: d['adminNote'] as String? ?? '',
      createdAt: created is Timestamp ? created.toDate() : DateTime.now(),
    );
  }
}
