import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/app_provider.dart';
import '../../providers/post_store.dart';
import '../../services/biometric_service.dart';
import '../../services/firebase_service.dart';
import '../../services/push_notification_service.dart';
import 'loading_page.dart';
import 'login_page.dart';

class LogoutLoadingPage extends StatefulWidget {
  const LogoutLoadingPage({super.key});

  @override
  State<LogoutLoadingPage> createState() => _LogoutLoadingPageState();
}

class _LogoutLoadingPageState extends State<LogoutLoadingPage> {
  @override
  void initState() {
    super.initState();
    _signOut();
  }

  Future<void> _signOut() async {
    BiometricService.resetSession();
    final minimumLoadingTime = Future<void>.delayed(const Duration(seconds: 2));
    try {
      final pushError = await PushNotificationService.stopForCurrentUser();
      // The log needs the signed-in user, so it is written before sign-out.
      if (mounted) await context.read<AppProvider>().recordSignOut();
      await FirebaseService.signOut();
      await minimumLoadingTime;
      if (!mounted) return;
      context.read<AppProvider>().logout();
      // Stop the previous account's live listeners and clear its data.
      context.read<PostStore>().clear();
      final message = [
        'You have been logged out successfully.',
        ?pushError,
      ].join('\n');
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => LoginPage(initialMessage: message)),
        (_) => false,
      );
    } catch (_) {
      await minimumLoadingTime;
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not log out. Please try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return const LoadingPage(
      message: 'Signing you out securely...',
      icon: Icons.logout_rounded,
    );
  }
}
