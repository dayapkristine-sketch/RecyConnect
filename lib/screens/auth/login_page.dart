import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/user_model.dart';
import '../../providers/app_provider.dart';
import '../../providers/post_store.dart';
import '../../services/firebase_service.dart';
import '../../services/session_loader.dart';
import '../../services/push_notification_service.dart';
import '../../widgets/app_background.dart';
import 'register_page.dart';
import '../../services/security_service.dart';
import '../../utils/app_info.dart';
import 'biometric_verification_page.dart';
import '../admin/admin_dashboard.dart';
import '../dashboards/role_dashboard.dart';
import '../dashboards/household_dashboard.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, this.initialMessage});

  final String? initialMessage;
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _hidePassword = true;
  bool _showVerificationNotice = false;
  bool _checkingVerification = false;

  @override
  void initState() {
    super.initState();
    final message = widget.initialMessage;
    if (message != null && message.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      });
    }
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) return;
    final app = context.read<AppProvider>();
    final store = context.read<PostStore>();
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final identity = _username.text;
    final locked = await SecurityService.lockRemaining(identity);
    if (locked != null) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Too many failed attempts. Try again in '
            '${SecurityService.formatWait(locked)}, or use Forgot password.',
          ),
        ),
      );
      return;
    }
    // Keeps this page open while sign-in finishes (see AppProvider).
    app.setLoginInProgress(true);
    try {
      var message = await app.loginWithFirebase(identity, _password.text);
      if (!mounted) return;
      if (message == 'Incorrect email/username or password.') {
        message = await SecurityService.recordFailure(identity);
        if (!mounted) return;
      } else if (message == null && app.currentUser != null) {
        final failed = await SecurityService.resetAfterSuccess(identity);
        app.recordFailedLoginsBefore(failed);
        if (!mounted) return;
      }
      if (app.emailVerificationRequired) {
        setState(() => _showVerificationNotice = true);
        return;
      }
      setState(() => _showVerificationNotice = false);
      if (message != null) {
        messenger.showSnackBar(SnackBar(content: Text(message)));
        return;
      }
      final user = app.currentUser!;
      final biometricVerified = await navigator.push<bool>(
        MaterialPageRoute(builder: (_) => const BiometricVerificationPage()),
      );
      if (biometricVerified != true) {
        await FirebaseService.signOut();
        app.logout();
        store.clear();
        messenger.showSnackBar(
          const SnackBar(content: Text('Identity verification was cancelled.')),
        );
        return;
      }

      // Loads posts, notifications, users (admin), ratings and reports and
      // starts the live listeners. Same loader as app start and refresh.
      final errors = await SessionLoader.loadAll(app, store);
      final pushUid = user.firebaseUid ?? FirebaseService.auth.currentUser?.uid;
      if (pushUid != null) {
        final pushError = await PushNotificationService.startForUser(pushUid);
        if (pushError != null) errors.add(pushError);
      }
      if (errors.isNotEmpty) {
        messenger.showSnackBar(SnackBar(content: Text(errors.join('\n'))));
      }
      navigator.pushAndRemoveUntil(
        MaterialPageRoute(
          builder: (_) {
            if (user.role == UserRole.admin) {
              return const AdminDashboard();
            } else if (user.role == UserRole.household) {
              return const HouseholdDashboard();
            } else {
              return const RoleDashboard();
            }
          },
        ),
        (_) => false,
      );
    } finally {
      // Cleared without a rebuild: on success the dashboard has already
      // replaced this page; on failure there is no signed-in user anyway.
      app.loginInProgress = false;
    }
  }

  Future<void> _resendVerification() async {
    final app = context.read<AppProvider>();
    final message = await app.resendVerificationEmail();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message ?? 'Verification email sent. Please check your Gmail inbox.',
        ),
      ),
    );
  }

  Future<void> _checkVerification() async {
    setState(() => _checkingVerification = true);
    final app = context.read<AppProvider>();
    final verified = await app.checkEmailVerification();
    if (!mounted) return;
    setState(() => _checkingVerification = false);
    if (verified) {
      await FirebaseService.signOut();
      if (!mounted) return;
      app.logout();
      setState(() {
        _showVerificationNotice = false;
        _username.clear();
        _password.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Email verified. Please log in again.')),
      );
    }
  }

  void _forgotPassword() {
    final controller = TextEditingController(text: _username.text);
    final app = context.read<AppProvider>();
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Forgot password?'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
            labelText: 'Email address',
            prefixIcon: Icon(Icons.email_outlined),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final result = await app.forgotPasswordWithFirebase(
                controller.text,
              );
              if (!mounted || !dialogContext.mounted) return;
              Navigator.pop(dialogContext);
              if (result != null) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text(result)));
              } else {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Reset link sent. Check your Gmail inbox and spam folder.',
                    ),
                  ),
                );
              }
            },
            child: const Text('Send reset link'),
          ),
        ],
      ),
    ).then((_) => controller.dispose());
  }

  static const _green = Color(0xFF1B7D4F);
  static const _deep = Color(0xFF0F5132);
  static const _ink = Color(0xFF1C2B22);
  static const _muted = Color(0xFF5B6B62);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: AppBackground(
        assetPath: 'assets/images/green_envi.jpg',
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  children: [
                    // ----- logo + name
                    Container(
                      width: 84,
                      height: 84,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.25),
                            blurRadius: 18,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.recycling_rounded,
                        size: 50,
                        color: _green,
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'RecyConnect',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.3,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Connecting communities for a greener tomorrow',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white70, fontSize: 14),
                    ),
                    const SizedBox(height: 26),
                    // ----- login card
                    Container(
                      padding: const EdgeInsets.fromLTRB(22, 26, 22, 18),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(28),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.28),
                            blurRadius: 30,
                            offset: const Offset(0, 12),
                          ),
                        ],
                      ),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'Welcome back!',
                              style: TextStyle(
                                color: _ink,
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Log in to continue to your account.',
                              style: TextStyle(color: _muted, fontSize: 14),
                            ),
                            const SizedBox(height: 22),
                            _field(
                              controller: _username,
                              label: 'Email address',
                              icon: Icons.email_outlined,
                              validator: (v) => v == null || !v.contains('@')
                                  ? 'Enter the email address used to register'
                                  : null,
                              keyboard: TextInputType.emailAddress,
                            ),
                            const SizedBox(height: 14),
                            _field(
                              controller: _password,
                              label: 'Password',
                              icon: Icons.lock_outline,
                              obscure: _hidePassword,
                              suffix: IconButton(
                                onPressed: () => setState(
                                  () => _hidePassword = !_hidePassword,
                                ),
                                icon: Icon(
                                  _hidePassword
                                      ? Icons.visibility_off_outlined
                                      : Icons.visibility_outlined,
                                  color: _muted,
                                ),
                              ),
                              validator: (v) => v == null || v.isEmpty
                                  ? 'Enter your password'
                                  : null,
                            ),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                onPressed: _forgotPassword,
                                style: TextButton.styleFrom(
                                  foregroundColor: _green,
                                ),
                                child: const Text(
                                  'Forgot password?',
                                  style: TextStyle(fontWeight: FontWeight.w600),
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            SizedBox(
                              height: 52,
                              child: FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: _green,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                onPressed: _login,
                                child: const Text(
                                  'Log in',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            if (_showVerificationNotice) ...[
                              const SizedBox(height: 14),
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFF4E5),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: const Color(0xFFF5A623),
                                  ),
                                ),
                                child: Column(
                                  children: [
                                    const Text(
                                      'Email not yet verified. Check your Gmail '
                                      'inbox, then try again.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(color: _ink),
                                    ),
                                    const SizedBox(height: 4),
                                    Wrap(
                                      alignment: WrapAlignment.center,
                                      children: [
                                        TextButton(
                                          onPressed: _resendVerification,
                                          style: TextButton.styleFrom(
                                            foregroundColor: _deep,
                                          ),
                                          child: const Text('Resend email'),
                                        ),
                                        TextButton(
                                          onPressed: _checkingVerification
                                              ? null
                                              : _checkVerification,
                                          style: TextButton.styleFrom(
                                            foregroundColor: _deep,
                                          ),
                                          child: Text(
                                            _checkingVerification
                                                ? 'Checking...'
                                                : 'I verified it',
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: 18),
                            const Row(
                              children: [
                                Expanded(child: Divider(color: Color(0xFFDDE5DF))),
                                Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 10),
                                  child: Text(
                                    'New to RecyConnect?',
                                    style: TextStyle(
                                      color: _muted,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                                Expanded(child: Divider(color: Color(0xFFDDE5DF))),
                              ],
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              height: 50,
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: _green,
                                  side: const BorderSide(
                                    color: _green,
                                    width: 1.3,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                onPressed: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const RegisterPage(),
                                  ),
                                ),
                                child: const Text(
                                  'Create an account',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),
                    const Text(
                      'RECYCLE  •  RECONNECT  •  REBUILD',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 10,
                        letterSpacing: 2,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      kAppBuildLabel,
                      style: TextStyle(color: Colors.white54, fontSize: 10),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    required String? Function(String?) validator,
    bool obscure = false,
    Widget? suffix,
    TextInputType? keyboard,
  }) {
    OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: c, width: w),
    );
    return TextFormField(
      controller: controller,
      obscureText: obscure,
      keyboardType: keyboard,
      validator: validator,
      style: const TextStyle(color: _ink, fontSize: 15),
      cursorColor: _green,
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: _muted),
        floatingLabelStyle: const TextStyle(
          color: _green,
          fontWeight: FontWeight.w600,
        ),
        prefixIcon: Icon(icon, color: _green),
        suffixIcon: suffix,
        filled: true,
        fillColor: const Color(0xFFF3F6F4),
        border: border(const Color(0xFFDDE5DF)),
        enabledBorder: border(const Color(0xFFDDE5DF)),
        focusedBorder: border(_green, 1.6),
        errorBorder: border(Colors.red.shade400),
        focusedErrorBorder: border(Colors.red.shade400, 1.6),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
      ),
    );
  }
}
