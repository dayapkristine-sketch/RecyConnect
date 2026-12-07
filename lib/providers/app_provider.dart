import 'dart:async';

import 'package:flutter/material.dart';

import 'package:firebase_auth/firebase_auth.dart';

import 'dart:typed_data';

import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/activity_log.dart';
import '../models/feedback_model.dart';
import '../models/recyclable_post.dart';
import '../models/user_model.dart';
import '../services/firebase_service.dart';
import '../utils/barangays.dart';
import '../utils/friendly_error.dart';
import '../utils/password_policy.dart';

class AppProvider extends ChangeNotifier {
  bool isDarkMode = true;
  AppUser? currentUser;
  bool emailVerificationRequired = false;

  // Local UI cache for admin activity and fallback screen state.
  final List<AppUser> users = [];
  final List<ActivityLog> logs = [];
  final List<Rating> ratings = [];
  final List<UserReport> reports = [];
  StreamSubscription<List<AppUser>>? _adminUsersSubscription;
  StreamSubscription<Map<String, List<String>>?>? _systemSettingsSubscription;
  StreamSubscription<List<Rating>>? _ratingsSubscription;
  StreamSubscription<List<UserReport>>? _reportsSubscription;

  /// True while the login page is still finishing sign-in (biometrics,
  /// loading data). The session gate waits for this before swapping to the
  /// dashboard, otherwise the login page is closed halfway and the admin
  /// users, ratings and provider directory never load.
  bool loginInProgress = false;

  void setLoginInProgress(bool value) {
    if (loginInProgress == value) return;
    loginInProgress = value;
    notifyListeners();
  }

  // Configurable by the admin (WBS 1.9.8 / 1.9.9)
  final List<String> materialCategories = [
    'Plastic',
    'Metal',
    'Glass',
    'Appliances',
  ];

  /// No longer accepted by collectors in the area, so they are removed even
  /// if older saved settings still list them.
  static const _removedMaterials = {'paper', 'cardboard'};
  final List<String> measurementUnits = [...kMeasurementUnits];
  final List<String> cancellationReasons = [
    'Household not available',
    'Collector cannot make it',
    'Materials differ from the post',
    'Price not agreed',
  ];

  void _log(LogType type, String message) {
    logs.insert(0, ActivityLog(type: type, message: message));
    unawaited(FirebaseService.saveActivityLog(type: type, message: message));
  }

  /// Security events for the admin activity log (PIT items 11 and 12).
  void recordSecurityEvent(String what) {
    final u = currentUser;
    if (u == null) return;
    _log(LogType.settings, '${u.fullName} (@${u.username}) $what');
  }

  /// Logged after a successful sign-in when wrong passwords were tried
  /// first, so the admin can spot password-guessing.
  void recordFailedLoginsBefore(int attempts) {
    final u = currentUser;
    if (u == null || attempts <= 0) return;
    _log(
      LogType.failedLogin,
      '$attempts failed login attempt${attempts == 1 ? '' : 's'} before '
      '${u.fullName} (@${u.username}) signed in',
    );
  }

  /// Records a successful sign-in (PIT item 11). Call it once the sign-in
  /// is complete, while the user is still signed in.
  void recordSignIn() {
    final u = currentUser;
    if (u == null) return;
    _log(LogType.login, '${u.fullName} (@${u.username}) signed in');
  }

  /// Records a sign-out. It must run BEFORE `FirebaseService.signOut()`:
  /// the log needs the signed-in user, so a log written afterwards is lost.
  Future<void> recordSignOut() async {
    final u = currentUser;
    if (u == null) return;
    try {
      await FirebaseService.saveActivityLog(
        type: LogType.login,
        message: '${u.fullName} (@${u.username}) logged out',
      );
    } catch (error) {
      debugPrint('Sign-out log failed: $error');
    }
  }

  Future<String?> loadActivityLogs() async {
    try {
      logs
        ..clear()
        ..addAll(await FirebaseService.loadActivityLogs());
      notifyListeners();
      return null;
    } catch (error) {
      return 'Could not load activity logs from Firebase: ${friendlyError(error)}';
    }
  }

  Future<void> loadTheme() async {
    final prefs = await SharedPreferences.getInstance();
    isDarkMode = prefs.getBool('recyconnect_dark_mode') ?? true;
    notifyListeners();
  }

  Future<void> toggleTheme() async {
    isDarkMode = !isDarkMode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('recyconnect_dark_mode', isDarkMode);
    notifyListeners();
  }

  String? register({
    required String fullName,
    required String username,
    required String password,
    required UserRole role,
    String email = '',
    IdType idType = IdType.other,
    required String phone,
    required String address,
    required UploadedDoc? idDocument,
    UploadedDoc? idBackDocument,
    UploadedDoc? permitDocument,
  }) {
    final cleanUsername = username.trim().toLowerCase();
    if (cleanUsername == 'admin' ||
        users.any((u) => u.username.toLowerCase() == cleanUsername)) {
      return 'That username is already taken.';
    }
    final cleanEmail = email.trim().toLowerCase();
    if (cleanEmail.isEmpty || !cleanEmail.contains('@')) {
      return 'Please enter a valid email address.';
    }
    if (users.any((u) => u.email.toLowerCase() == cleanEmail)) {
      return 'That email address is already registered.';
    }
    if (validatePassword(password) != null) {
      return '$kPasswordRuleText.';
    }
    if (idDocument == null) {
      return 'Please attach a valid ID.';
    }
    if (idBackDocument == null) {
      return 'Please attach the back side of your valid ID.';
    }
    if (role == UserRole.junkShop && permitDocument == null) {
      return 'Junk shop owners must attach a business permit.';
    }
    users.add(
      AppUser(
        fullName: fullName.trim(),
        username: cleanUsername,
        password: password,
        role: role,
        email: cleanEmail,
        idType: idType,
        phone: phone.trim(),
        address: address.trim(),
        idDocument: idDocument,
        idBackDocument: idBackDocument,
        permitDocument: role == UserRole.junkShop ? permitDocument : null,
        documentsSubmitted: true,
        status: AccountStatus.pending,
      ),
    );
    _log(
      LogType.registration,
      '${fullName.trim()} registered as ${role.label}',
    );
    notifyListeners();
    return null;
  }

  Future<String?> forgotPasswordWithFirebase(String email) async {
    if (!email.trim().contains('@')) {
      return 'Please enter the email address linked to your account.';
    }
    try {
      await FirebaseService.sendPasswordReset(email);
      return null;
    } on FirebaseAuthException catch (error) {
      // Same answer whether or not the address is registered, so the form
      // cannot be used to find out who has an account.
      if (error.code == 'user-not-found') return null;
      debugPrint('Password reset failed: ${error.code}');
      return friendlyError(error);
    }
  }

  Future<String?> registerWithFirebase({
    required String fullName,
    required String username,
    required String password,
    required UserRole role,
    required String email,
    required IdType idType,
    required String phone,
    required String address,
    required UploadedDoc idDocument,
    required UploadedDoc idBackDocument,
    UploadedDoc? permitDocument,
  }) async {
    final localError = register(
      fullName: fullName,
      username: username,
      password: password,
      role: role,
      email: email,
      idType: idType,
      phone: phone,
      address: address,
      idDocument: idDocument,
      idBackDocument: idBackDocument,
      permitDocument: permitDocument,
    );
    if (localError != null) return localError;
    final user = users.last;
    try {
      await FirebaseService.registerUser(user: user);
      return null;
    } on FirebaseAuthException catch (error) {
      users.remove(user);
      debugPrint('Registration failed: ${error.code}');
      return friendlyError(error);
    } catch (error) {
      users.remove(user);
      return 'Could not save your account to Firebase: ${friendlyError(error)}';
    }
  }

  Future<String?> loadUsersFromFirebase() async {
    try {
      final loaded = await FirebaseService.loadUsersForAdmin();
      users
        ..clear()
        ..addAll(loaded);
      notifyListeners();
      if (!_publicProfilesBackfilled && loaded.isNotEmpty) {
        // Accounts made before public profiles existed get one now, so they
        // show up in the directory and on profile pages.
        _publicProfilesBackfilled = true;
        unawaited(
          FirebaseService.syncPublicProfiles(loaded).catchError(
            (Object e) => debugPrint('Public profile backfill failed: $e'),
          ),
        );
      }
      return null;
    } catch (error) {
      return 'Could not load users from Firebase: ${friendlyError(error)}';
    }
  }

  /// Loads the public profiles (username, photo, role, verified, ratings,
  /// drop-off pin) of verified households, collectors and junk shops. Other
  /// users' personal details are never downloaded.
  Future<String?> loadProviderDirectoryFromFirebase() async {
    final me = currentUser;
    if (me != null) unawaited(FirebaseService.syncPublicProfile(me));
    try {
      final loaded = await FirebaseService.loadPublicProfiles();
      users
        ..clear()
        ..addAll(loaded.where((u) => u.firebaseUid != me?.firebaseUid));
      notifyListeners();
      return null;
    } catch (error) {
      return 'Could not load the collector and junk shop directory: ${friendlyError(error)}';
    }
  }

  /// Public profile of another member, if it is loaded.
  AppUser? userByUid(String? uid) {
    if (uid == null) return null;
    for (final user in users) {
      if (user.firebaseUid == uid) return user;
    }
    return null;
  }

  Future<String?> loadSystemSettings() async {
    try {
      final settings = await FirebaseService.loadSystemSettings();
      if (settings != null) _applySystemSettings(settings);
      await _systemSettingsSubscription?.cancel();
      _systemSettingsSubscription = FirebaseService.watchSystemSettings()
          .listen(
            (settings) {
              if (settings != null) _applySystemSettings(settings);
            },
            onError: (Object error) {
              debugPrint('System settings sync failed: $error');
            },
          );
      return null;
    } catch (error) {
      return 'Could not load system settings from Firebase: ${friendlyError(error)}';
    }
  }

  void _applySystemSettings(Map<String, List<String>> settings) {
    materialCategories
      ..clear()
      ..addAll(
        settings['materialCategories']!.where(
          (m) => !_removedMaterials.contains(m.trim().toLowerCase()),
        ),
      );
    measurementUnits
      ..clear()
      ..addAll(settings['measurementUnits']!);
    cancellationReasons
      ..clear()
      ..addAll(settings['cancellationReasons']!);
    notifyListeners();
  }

  Future<String?> loadFeedbackFromFirebase() async {
    final user = currentUser;
    final uid = user?.firebaseUid;
    if (user == null || uid == null) return 'No Firebase user is signed in.';
    try {
      final loadedRatings = await FirebaseService.loadRatings();
      final loadedReports = await FirebaseService.loadReports(
        reporterUid: uid,
        forAdmin: user.role == UserRole.admin,
      );
      ratings
        ..clear()
        ..addAll(loadedRatings);
      reports
        ..clear()
        ..addAll(loadedReports);
      notifyListeners();
      return null;
    } catch (error) {
      return 'Could not load ratings and reports from Firebase: ${friendlyError(error)}';
    }
  }

  /// Keeps ratings and reports live. Admins see every report; everyone else
  /// sees only the reports they filed.
  void startFeedbackSync() {
    final user = currentUser;
    final uid = user?.firebaseUid;
    if (user == null || uid == null) return;
    _ratingsSubscription?.cancel();
    _ratingsSubscription = FirebaseService.watchRatings().listen((loaded) {
      ratings
        ..clear()
        ..addAll(loaded);
      notifyListeners();
    }, onError: (Object error) => debugPrint('Ratings sync failed: $error'));
    _reportsSubscription?.cancel();
    _reportsSubscription =
        FirebaseService.watchReports(
          reporterUid: uid,
          forAdmin: user.role == UserRole.admin,
        ).listen(
          (loaded) {
            reports
              ..clear()
              ..addAll(loaded);
            notifyListeners();
          },
          onError: (Object error) => debugPrint('Reports sync failed: $error'),
        );
  }

  int _adminSyncRetries = 0;
  bool _publicProfilesBackfilled = false;

  void startAdminUserSync() {
    _adminUsersSubscription?.cancel();
    _adminUsersSubscription = FirebaseService.watchUsersForAdmin().listen(
      (loaded) {
        // Firestore is the source of truth: an account deleted on another
        // device disappears here too. Only local-only demo users (no Firebase
        // uid) are kept.
        _adminSyncRetries = 0;
        final loadedNames = loaded.map((user) => user.username).toSet();
        final localOnly = users
            .where(
              (user) =>
                  user.firebaseUid == null &&
                  !loadedNames.contains(user.username),
            )
            .toList();
        users
          ..clear()
          ..addAll(loaded)
          ..addAll(localOnly);
        notifyListeners();
      },
      onError: (Object error) {
        debugPrint('Admin user sync failed: $error');
        // Reconnect instead of leaving the admin with an empty list.
        if (_adminSyncRetries < 6 && FirebaseService.auth.currentUser != null) {
          _adminSyncRetries++;
          Future<void>.delayed(
            Duration(seconds: 3 * _adminSyncRetries),
            () async {
              if (currentUser?.role != UserRole.admin) return;
              await loadUsersFromFirebase();
              startAdminUserSync();
            },
          );
        }
      },
    );
  }

  Future<String?> loginWithFirebase(String identity, String password) async {
    emailVerificationRequired = false;
    try {
      final user = await FirebaseService.signIn(
        identity: identity,
        password: password,
      );
      if (user.status == AccountStatus.pending) {
        await FirebaseService.signOut();
        return 'Your account is still waiting for administrator approval.';
      }
      if (user.status == AccountStatus.suspended) {
        await FirebaseService.signOut();
        return 'Your account is currently suspended.';
      }
      if (user.status == AccountStatus.rejected) {
        await FirebaseService.signOut();
        return 'Your registration was rejected. Please contact the administrator.';
      }
      if (!FirebaseService.auth.currentUser!.emailVerified) {
        emailVerificationRequired = true;
        return 'Please verify your email address before continuing.';
      }
      currentUser = user;
      notifyListeners();
      return null;
    } on FirebaseAuthException catch (error) {
      return switch (error.code) {
        'invalid-credential' ||
        'wrong-password' ||
        'user-not-found' => 'Incorrect email/username or password.',
        'invalid-email' =>
          'Please log in using your registration email address.',
        'profile-missing' => 'Your account profile is not ready. Please contact the administrator.',
        'network-request-failed' => 'Please check your internet connection.',
        'user-disabled' => 'This account has been disabled.',
        'too-many-requests' => 'Too many attempts. Try again later.',
        _ => 'Unable to sign in. Please try again.',
      };
    } catch (error) {
      return 'Unable to connect to Firebase: ${friendlyError(error)}';
    }
  }

  /// Restores Firebase Authentication and the Firestore profile after a
  /// browser refresh or an app restart.
  Future<String?> restoreFirebaseSession() async {
    try {
      final firebaseUser = await FirebaseService.auth.authStateChanges().first;
      if (firebaseUser == null) return null;
      await firebaseUser.reload();
      final refreshed = FirebaseService.auth.currentUser;
      if (refreshed == null) return null;
      if (!refreshed.emailVerified) {
        emailVerificationRequired = true;
        await FirebaseService.signOut();
        return 'Please verify your email address before continuing.';
      }
      final user = await FirebaseService.loadCurrentUserProfile();
      if (user == null) {
        await FirebaseService.signOut();
        return 'Your account profile is not ready. Please contact the administrator.';
      }
      if (user.status != AccountStatus.approved) {
        await FirebaseService.signOut();
        return switch (user.status) {
          AccountStatus.pending =>
            'Your account is still waiting for administrator approval.',
          AccountStatus.rejected =>
            'Your registration was rejected. Please contact the administrator.',
          AccountStatus.suspended => 'Your account is currently suspended.',
          AccountStatus.approved => null,
        };
      }
      currentUser = user;
      notifyListeners();
      return null;
    } on FirebaseAuthException catch (_) {
      return 'Unable to restore your session. Please log in again.';
    } catch (error) {
      return 'Unable to restore your session: ${friendlyError(error)}';
    }
  }

  Future<String?> resendVerificationEmail() async {
    try {
      await FirebaseService.sendEmailVerification();
      return null;
    } on FirebaseAuthException catch (error) {
      return switch (error.code) {
        'too-many-requests' => 'Too many requests. Please try again later.',
        'network-request-failed' => 'Please check your internet connection.',
        _ => 'Could not send the verification email.',
      };
    }
  }

  Future<bool> checkEmailVerification() async {
    final verified = await FirebaseService.reloadEmailVerification();
    if (verified) emailVerificationRequired = false;
    return verified;
  }

  List<AppUser> get inactiveUsers =>
      memberUsers.where((u) => u.isInactive).toList();

  // ---------------- Admin actions ----------------

  Future<void> approve(AppUser user) async {
    await _saveAdminFields(
      user,
      status: AccountStatus.approved,
      rejectionReason: null,
    );
    user.status = AccountStatus.approved;
    user.rejectionReason = null;
    _log(LogType.approval, 'Approved ${user.fullName} (${user.role.label})');
    notifyListeners();
  }

  Future<void> reject(AppUser user, {String reason = ''}) async {
    final cleanReason = reason.isEmpty ? null : reason;
    await _saveAdminFields(
      user,
      status: AccountStatus.rejected,
      rejectionReason: cleanReason,
    );
    user.status = AccountStatus.rejected;
    user.rejectionReason = cleanReason;
    _log(LogType.rejection, 'Rejected ${user.fullName} (${user.role.label})');
    notifyListeners();
  }

  Future<void> suspend(AppUser user) async {
    await _saveAdminFields(user, status: AccountStatus.suspended);
    user.status = AccountStatus.suspended;
    _log(LogType.suspension, 'Suspended ${user.fullName}');
    notifyListeners();
  }

  Future<void> reactivate(AppUser user) async {
    await _saveAdminFields(user, status: AccountStatus.approved);
    user.status = AccountStatus.approved;
    _log(LogType.reactivation, 'Reactivated ${user.fullName}');
    notifyListeners();
  }

  Future<void> changeRole(AppUser user, UserRole role) async {
    if (user.role == role) return;
    await _saveAdminFields(user, role: role);
    final old = user.role.label;
    user.role = role;
    _log(
      LogType.roleChange,
      'Changed ${user.fullName} from $old to ${role.label}',
    );
    notifyListeners();
  }

  Future<void> deleteUser(AppUser user) async {
    if (user.firebaseUid != null) {
      await FirebaseService.deleteUserProfile(user.firebaseUid!);
    }
    users.remove(user);
    // FIX: compare by Firebase uid. `==` compared object identity, so
    // reports loaded from Firestore were never matched and stayed visible.
    ratings.removeWhere(
      (r) => _sameUser(r.from, user) || _sameUser(r.to, user),
    );
    reports.removeWhere(
      (r) => _sameUser(r.reporter, user) || _sameUser(r.reported, user),
    );
    _log(LogType.deletion, 'Deleted account of ${user.fullName}');
    notifyListeners();
  }

  Future<void> _saveAdminFields(
    AppUser user, {
    AccountStatus? status,
    String? rejectionReason,
    UserRole? role,
  }) async {
    final uid = user.firebaseUid;
    if (uid == null) return;
    await FirebaseService.updateUserAdminFields(
      uid: uid,
      status: status,
      rejectionReason: rejectionReason,
      role: role,
    );
    // Keep the public profile (verified check, role) in step.
    final snapshot = AppUser(
      firebaseUid: uid,
      fullName: user.fullName,
      username: user.username,
      password: '',
      role: role ?? user.role,
      profilePhotoUrl: user.profilePhotoUrl,
      status: status ?? user.status,
      dropOffLatitude: user.dropOffLatitude,
      dropOffLongitude: user.dropOffLongitude,
      createdAt: user.createdAt,
    );
    await FirebaseService.syncPublicProfile(snapshot);
  }

  // ---------------- Automatic verification checks ----------------

  static final _phPhone = RegExp(r'^(09|\+639)\d{9}$');

  /// Checks the admin would otherwise do by hand. When every check passes
  /// the account is marked "Ready to approve" and can be approved in one
  /// tap. The admin still makes the final decision.
  List<VerificationCheck> verificationChecks(AppUser user) {
    String norm(String v) => v.trim().toLowerCase();
    final others = memberUsers.where((u) => !_sameUser(u, user));
    final phone = user.phone.replaceAll(RegExp(r'[\s-]'), '');
    final nameParts = user.fullName
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.length > 1)
        .toList();
    final needsPermit = user.role == UserRole.junkShop;
    final duplicate = others.any(
      (u) =>
          (phone.isNotEmpty &&
              u.phone.replaceAll(RegExp(r'[\s-]'), '') == phone) ||
          (user.email.isNotEmpty && norm(u.email) == norm(user.email)),
    );
    return [
      VerificationCheck(
        'Email address verified',
        user.emailVerified,
        user.emailVerified
            ? 'Confirmed through the verification link.'
            : 'The user has not opened the email verification link yet.',
      ),
      VerificationCheck(
        'ID uploaded (front and back)',
        user.idDocument != null && user.idBackDocument != null,
        'Both sides of a valid ID are needed.',
      ),
      if (needsPermit)
        VerificationCheck(
          'Business permit uploaded',
          user.permitDocument != null,
          'Junk shops must upload a business or barangay permit.',
        ),
      VerificationCheck(
        'Full name looks complete',
        nameParts.length >= 2 && !RegExp(r'\d').hasMatch(user.fullName),
        'First and last name, letters only.',
      ),
      VerificationCheck(
        'Philippine mobile number',
        _phPhone.hasMatch(phone),
        'Format 09XXXXXXXXX.',
      ),
      VerificationCheck(
        'Address in Oroquieta City',
        norm(user.address).contains('oroquieta') ||
            guessBarangay(user.address) != null,
        'The address should mention Oroquieta City.',
      ),
      VerificationCheck(
        'No duplicate account',
        !duplicate,
        duplicate
            ? 'Another account uses the same phone number or email.'
            : 'Phone and email are not used by another account.',
      ),
    ];
  }

  bool isReadyToApprove(AppUser user) =>
      user.status == AccountStatus.pending &&
      verificationChecks(user).every((c) => c.passed);

  List<AppUser> get readyToApprove =>
      memberUsers.where(isReadyToApprove).toList();

  /// Approves every pending account that passed all checks.
  Future<int> approveAllReady() async {
    var count = 0;
    for (final user in readyToApprove) {
      await approve(user);
      count++;
    }
    return count;
  }

  Future<String?> addCategory(String value) async {
    final v = value.trim();
    if (v.isEmpty) return null;
    if (materialCategories.contains(v)) {
      return 'That material category already exists.';
    }
    return _saveSystemSettings(
      categories: [...materialCategories, v],
      logMessage: "Added material category '$v'",
    );
  }

  Future<String?> removeCategory(String value) async {
    if (!materialCategories.contains(value)) return null;
    if (materialCategories.length <= 1) {
      return 'Keep at least one material category.';
    }
    return _saveSystemSettings(
      categories: materialCategories.where((item) => item != value).toList(),
      logMessage: "Removed material category '$value'",
    );
  }

  Future<String?> addMeasurementUnit(String value) async {
    final v = value.trim();
    if (v.isEmpty) return null;
    if (measurementUnits.contains(v)) {
      return 'That measurement unit already exists.';
    }
    return _saveSystemSettings(
      units: [...measurementUnits, v],
      logMessage: "Added measurement unit '$v'",
    );
  }

  Future<String?> removeMeasurementUnit(String value) async {
    if (!measurementUnits.contains(value)) return null;
    if (measurementUnits.length <= 1) {
      return 'Keep at least one measurement unit.';
    }
    return _saveSystemSettings(
      units: measurementUnits.where((item) => item != value).toList(),
      logMessage: "Removed measurement unit '$value'",
    );
  }

  Future<String?> addReason(String value) async {
    final v = value.trim();
    if (v.isEmpty) return null;
    if (cancellationReasons.contains(v)) {
      return 'That cancellation reason already exists.';
    }
    return _saveSystemSettings(
      reasons: [...cancellationReasons, v],
      logMessage: "Added cancellation reason '$v'",
    );
  }

  Future<String?> removeReason(String value) async {
    if (!cancellationReasons.contains(value)) return null;
    if (cancellationReasons.length <= 1) {
      return 'Keep at least one cancellation reason.';
    }
    return _saveSystemSettings(
      reasons: cancellationReasons.where((item) => item != value).toList(),
      logMessage: "Removed cancellation reason '$value'",
    );
  }

  Future<String?> _saveSystemSettings({
    List<String>? categories,
    List<String>? units,
    List<String>? reasons,
    required String logMessage,
  }) async {
    final nextCategories = categories ?? List.of(materialCategories);
    final nextUnits = units ?? List.of(measurementUnits);
    final nextReasons = reasons ?? List.of(cancellationReasons);
    try {
      await FirebaseService.saveSystemSettings(
        materialCategories: nextCategories,
        measurementUnits: nextUnits,
        cancellationReasons: nextReasons,
      );
      materialCategories
        ..clear()
        ..addAll(nextCategories);
      measurementUnits
        ..clear()
        ..addAll(nextUnits);
      cancellationReasons
        ..clear()
        ..addAll(nextReasons);
      _log(LogType.settings, logMessage);
      notifyListeners();
      return null;
    } catch (error) {
      return 'Could not save system settings: ${friendlyError(error)}';
    }
  }

  // ---------------- Ratings ----------------

  /// Approved collectors and junk shops (or only one role), best rated first.
  List<AppUser> providers({UserRole? role, bool topFirst = true}) {
    final list = users.where((u) {
      if (u.status != AccountStatus.approved) return false;
      if (role != null) return u.role == role;
      return u.role == UserRole.collector || u.role == UserRole.junkShop;
    }).toList();
    list.sort((a, b) {
      if (topFirst) {
        final c = averageRating(b).compareTo(averageRating(a));
        if (c != 0) return c;
        final n = ratingCount(b).compareTo(ratingCount(a));
        if (n != 0) return n;
      }
      return a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase());
    });
    return list;
  }

  AppUser? userByUsername(String username) {
    for (final user in users) {
      if (user.username == username) return user;
    }
    return null;
  }

  Future<String?> updateProfile({
    required String fullName,
    required String phone,
    required String address,
    Uint8List? profilePhoto,
    String profilePhotoExtension = 'jpg',
    LatLng? dropOff,
  }) async {
    final user = currentUser;
    if (user == null) return 'No signed-in user.';
    if (fullName.trim().length < 2) return 'Enter your full name.';
    // The admin account does not need a phone number or address.
    final isAdmin = user.role == UserRole.admin;
    if (!isAdmin && phone.trim().isEmpty) return 'Enter a phone number.';
    if (!isAdmin && address.trim().isEmpty) return 'Enter an address.';
    final uid = user.firebaseUid;
    if (uid == null) return 'Your Firebase account is not available.';
    return _saveProfile(
      user: user,
      uid: uid,
      fullName: fullName,
      phone: phone,
      address: address,
      profilePhoto: profilePhoto,
      profilePhotoExtension: profilePhotoExtension,
      dropOff: dropOff,
    );
  }

  Future<String?> _saveProfile({
    required AppUser user,
    required String uid,
    required String fullName,
    required String phone,
    required String address,
    Uint8List? profilePhoto,
    required String profilePhotoExtension,
    LatLng? dropOff,
  }) async {
    try {
      final photoUrl = await FirebaseService.updateProfile(
        uid: uid,
        fullName: fullName.trim(),
        phone: phone.trim(),
        address: address.trim(),
        profilePhoto: profilePhoto,
        profilePhotoExtension: profilePhotoExtension,
        dropOffLatitude: dropOff?.latitude,
        dropOffLongitude: dropOff?.longitude,
      );
      user.fullName = fullName.trim();
      if (dropOff != null) {
        user.dropOffLatitude = dropOff.latitude;
        user.dropOffLongitude = dropOff.longitude;
      }
      user.phone = phone.trim();
      user.address = address.trim();
      if (profilePhoto != null) {
        user.profilePhoto = profilePhoto;
        user.profilePhotoUrl = photoUrl;
      }
      _log(LogType.settings, '${user.username} updated their profile');
      unawaited(FirebaseService.syncPublicProfile(user));
      notifyListeners();
      return null;
    } catch (error) {
      return 'Could not save your profile to Firebase: ${friendlyError(error)}';
    }
  }

  bool _sameUser(AppUser first, AppUser second) {
    final firstUid = first.firebaseUid;
    final secondUid = second.firebaseUid;
    if (firstUid != null && secondUid != null) return firstUid == secondUid;
    return identical(first, second);
  }

  List<Rating> ratingsFor(AppUser user) {
    final list = ratings.where((r) => _sameUser(r.to, user)).toList();
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  int ratingCount(AppUser user) =>
      ratings.where((r) => _sameUser(r.to, user)).length;

  double averageRating(AppUser user) {
    final list = ratings.where((r) => _sameUser(r.to, user)).toList();
    if (list.isEmpty) return 0;
    final total = list.fold<int>(0, (sum, r) => sum + r.stars);
    return total / list.length;
  }

  Rating? ratingBy(AppUser from, AppUser to) {
    for (final rating in ratings) {
      if (_sameUser(rating.from, from) && _sameUser(rating.to, to)) {
        return rating;
      }
    }
    return null;
  }

  /// One rating per person per user. Rating again updates the old one.
  Future<String?> submitRating({
    required AppUser from,
    required AppUser to,
    required int stars,
    required String postId,
    String comment = '',
  }) async {
    if (_sameUser(from, to)) return 'You cannot rate yourself.';
    if (stars < 1 || stars > 5) return 'Please select a star rating.';
    if (from.firebaseUid == null || to.firebaseUid == null) {
      return 'The account details needed to save this rating are unavailable.';
    }
    final existing = ratingBy(from, to);
    try {
      await FirebaseService.saveRating(
        from: from,
        to: to,
        stars: stars,
        comment: comment.trim(),
        postId: postId,
      );
      if (existing != null) {
        existing.stars = stars;
        existing.comment = comment.trim();
        existing.createdAt = DateTime.now();
        _log(
          LogType.rating,
          '${from.fullName} updated a rating for ${to.fullName} ($stars stars)',
        );
      } else {
        ratings.add(
          Rating(
            firebaseId: from.firebaseUid,
            from: from,
            to: to,
            stars: stars,
            comment: comment.trim(),
          ),
        );
        _log(
          LogType.rating,
          '${from.fullName} rated ${to.fullName} ($stars stars)',
        );
      }
      notifyListeners();
      return null;
    } catch (error) {
      return 'Could not save your rating to Firebase: ${friendlyError(error)}';
    }
  }

  Future<String?> deleteRating(Rating rating) async {
    try {
      await FirebaseService.deleteRating(rating);
      ratings.remove(rating);
      _log(
        LogType.rating,
        'Removed a rating of ${rating.to.fullName} by ${rating.from.fullName}',
      );
      notifyListeners();
      return null;
    } catch (error) {
      return 'Could not delete the rating from Firebase: ${friendlyError(error)}';
    }
  }

  // ---------------- Reports ----------------

  List<UserReport> reportsBy(AppUser user) =>
      reports.where((r) => _sameUser(r.reporter, user)).toList();

  int get openReportCount =>
      reports.where((r) => r.status == ReportStatus.open).length;

  Future<String?> submitReport({
    required AppUser reporter,
    required AppUser reported,
    required String reason,
    String details = '',
  }) async {
    if (_sameUser(reporter, reported)) return 'You cannot report yourself.';
    final duplicate = reports.any(
      (report) =>
          _sameUser(report.reporter, reporter) &&
          _sameUser(report.reported, reported) &&
          report.status == ReportStatus.open,
    );
    if (duplicate) return 'You already have an open report for this user.';
    final report = UserReport(
      reporter: reporter,
      reported: reported,
      reason: reason,
      details: details.trim(),
    );
    try {
      report.firebaseId = await FirebaseService.createReport(report);
      reports.add(report);
      _log(
        LogType.report,
        '${reporter.fullName} reported ${reported.fullName}: $reason',
      );
      notifyListeners();
      return null;
    } on DuplicateReportException {
      return 'You already have an open report for this user.';
    } catch (error) {
      return 'Could not send your report to Firebase: ${friendlyError(error)}';
    }
  }

  Future<String?> resolveReport(UserReport report, {String note = ''}) =>
      _updateReport(
        report,
        status: ReportStatus.resolved,
        note: note,
        action: 'Resolved',
      );

  Future<String?> dismissReport(UserReport report, {String note = ''}) =>
      _updateReport(
        report,
        status: ReportStatus.dismissed,
        note: note,
        action: 'Dismissed',
      );

  Future<String?> _updateReport(
    UserReport report, {
    required ReportStatus status,
    required String note,
    required String action,
  }) async {
    final reportId = report.firebaseId;
    if (reportId == null) return 'This report is missing its Firebase ID.';
    final adminNote = note.trim().isEmpty ? null : note.trim();
    try {
      await FirebaseService.updateReportStatus(
        reportId: reportId,
        status: status,
        adminNote: adminNote,
      );
      report.status = status;
      report.adminNote = adminNote;
      _log(
        LogType.reportReview,
        '$action report against ${report.reported.fullName} (${report.reason})',
      );
      notifyListeners();
      return null;
    } catch (error) {
      return 'Could not update the report in Firebase: ${friendlyError(error)}';
    }
  }

  void logout() {
    _adminUsersSubscription?.cancel();
    _adminUsersSubscription = null;
    _ratingsSubscription?.cancel();
    _ratingsSubscription = null;
    _reportsSubscription?.cancel();
    _reportsSubscription = null;
    loginInProgress = false;
    _systemSettingsSubscription?.cancel();
    _systemSettingsSubscription = null;
    currentUser = null;
    _publicProfilesBackfilled = false;
    users.clear();
    logs.clear();
    ratings.clear();
    reports.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    _adminUsersSubscription?.cancel();
    _ratingsSubscription?.cancel();
    _reportsSubscription?.cancel();
    _systemSettingsSubscription?.cancel();
    super.dispose();
  }

  /// Households, collectors and junk shops. The admin account is not
  /// counted or listed as a user.
  List<AppUser> get memberUsers =>
      users.where((u) => u.role != UserRole.admin).toList();

  int get pendingCount =>
      memberUsers.where((u) => u.status == AccountStatus.pending).length;

  int countStatus(AccountStatus s) =>
      memberUsers.where((u) => u.status == s).length;

  int countRole(UserRole r) => memberUsers.where((u) => u.role == r).length;
}

/// One automatic account check shown to the admin.
class VerificationCheck {
  const VerificationCheck(this.label, this.passed, this.detail);
  final String label;
  final bool passed;
  final String detail;
}
