import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:provider/provider.dart';

import 'firebase_options.dart';
import 'providers/app_provider.dart';
import 'providers/post_store.dart';
import 'models/user_model.dart';
import 'services/push_notification_service.dart';
import 'services/session_loader.dart';
import 'screens/admin/admin_dashboard.dart';
import 'screens/auth/login_page.dart';
import 'screens/auth/loading_page.dart';
import 'screens/dashboards/household_dashboard.dart';
import 'screens/dashboards/role_dashboard.dart';
import 'theme/app_theme.dart';
import 'widgets/osm_map.dart';
import 'services/app_check_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // In release builds Flutter shows a blank (white/grey) box when a widget
  // fails to build. Show a readable message instead so problems on phones
  // can be reported.
  if (kReleaseMode) {
    // Technical details go to the developer log only, never on screen
    // (PIT security item 15).
    ErrorWidget.builder = (details) {
      debugPrint('Screen error: ${details.exceptionAsString()}');
      return const Material(
        color: Colors.transparent,
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Something went wrong on this screen.\n'
              'Go back or pull down to refresh. If it keeps happening, '
              'use "Report a problem" in the Menu.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.redAccent, fontSize: 13),
            ),
          ),
        ),
      );
    };
  }
  runApp(const StartupApp());
}

class StartupApp extends StatefulWidget {
  const StartupApp({super.key});

  @override
  State<StartupApp> createState() => _StartupAppState();
}

class _StartupAppState extends State<StartupApp> {
  AppProvider? _appProvider;
  String? _startupError;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    try {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
      // Proves to Firebase that requests come from the real app (item 13).
      await AppCheckService.activate();
      if (kIsWeb) {
        await FirebaseAuth.instance.setPersistence(Persistence.LOCAL);
      }
      FirebaseFirestore.instance.settings = const Settings(
        persistenceEnabled: true,
        cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
      );
      // Map caching is optional and must not delay the first screen, especially
      // on web where a file-backed cache is not available.
      unawaited(initializeOfflineMapCache());
      final appProvider = AppProvider();
      await appProvider.loadTheme();
      if (mounted) setState(() => _appProvider = appProvider);
    } catch (error) {
      debugPrint('Startup failed: $error');
      if (mounted) setState(() => _startupError = 'startup-failed');
    }
  }

  @override
  Widget build(BuildContext context) {
    final appProvider = _appProvider;
    if (appProvider == null) {
      if (_startupError != null) {
        return _StartupErrorPage(
          message: _startupError!,
          onRetry: () => setState(() {
            _startupError = null;
            _initialize();
          }),
        );
      }
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'RecyConnect',
        home: const LoadingPage(),
      );
    }
    return MultiProvider(
      providers: [ChangeNotifierProvider.value(value: appProvider)],
      child: const RecyConnectApp(),
    );
  }
}

class _StartupErrorPage extends StatelessWidget {
  const _StartupErrorPage({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'RecyConnect',
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.cloud_off_rounded, size: 64),
                const SizedBox(height: 16),
                const Text(
                  'Could not start RecyConnect',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Check your connection and try again.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Try again'),
                ),
                const SizedBox(height: 12),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class RecyConnectApp extends StatelessWidget {
  const RecyConnectApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => PostStore(),
      child: const _RecyConnectMaterialApp(),
    );
  }
}

class _RecyConnectMaterialApp extends StatelessWidget {
  const _RecyConnectMaterialApp();

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppProvider>();
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'RecyConnect',
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: app.isDarkMode ? ThemeMode.dark : ThemeMode.light,
      home: const _SessionGate(),
    );
  }
}

class _SessionGate extends StatefulWidget {
  const _SessionGate();

  @override
  State<_SessionGate> createState() => _SessionGateState();
}

class _SessionGateState extends State<_SessionGate>
    with WidgetsBindingObserver {
  String? _message;
  bool _loading = true;
  DateTime _lastReload = DateTime.now();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _restore();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// When the app comes back from the background (phones pause apps and
  /// drop live connections), reload everything so data is never stale.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || _loading) return;
    final app = context.read<AppProvider>();
    if (app.currentUser == null || app.loginInProgress) return;
    if (DateTime.now().difference(_lastReload) < const Duration(seconds: 20)) {
      return;
    }
    _lastReload = DateTime.now();
    unawaited(SessionLoader.loadAll(app, context.read<PostStore>()));
  }

  Future<void> _restore() async {
    final app = context.read<AppProvider>();
    final store = context.read<PostStore>();
    final message = await app.restoreFirebaseSession();
    final loadErrors = <String>[];
    if (app.currentUser != null) {
      loadErrors.addAll(await SessionLoader.loadAll(app, store));
      final uid = app.currentUser?.firebaseUid;
      if (uid != null) {
        final pushError = await PushNotificationService.startForUser(uid);
        if (pushError != null) loadErrors.add(pushError);
      }
    }
    if (!mounted) return;
    setState(() {
      _message = message;
      _loading = false;
    });
    if (loadErrors.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(loadErrors.join('\n'))));
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const LoadingPage(message: 'Restoring your secure session...');
    }
    final app = context.watch<AppProvider>();
    final user = app.currentUser;
    // Stay on the login page until it has finished loading everything.
    if (user == null || app.loginInProgress) {
      return LoginPage(initialMessage: _message);
    }
    if (user.role == UserRole.admin) return const AdminDashboard();
    if (user.role == UserRole.household) return const HouseholdDashboard();
    return const RoleDashboard();
  }
}
