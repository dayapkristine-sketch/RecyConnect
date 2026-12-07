import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:flutter/foundation.dart';

/// Firebase App Check (PIT security item 13).
///
/// App Check attaches a proof to every Firebase request that it comes from
/// the genuine RecyConnect app, so scripts and modified clients can be
/// refused. Enforcement is switched on in the Firebase Console
/// (see SECURITY.md); this code only sends the proof.
///
/// A failure here never stops the app from starting.
class AppCheckService {
  AppCheckService._();

  /// For the web build: `--dart-define=RECAPTCHA_SITE_KEY=<reCAPTCHA v3 key>`.
  static const String _webSiteKey = String.fromEnvironment(
    'RECAPTCHA_SITE_KEY',
  );

  static Future<void> activate() async {
    try {
      if (kIsWeb) {
        if (_webSiteKey.isEmpty) return;
        await FirebaseAppCheck.instance.activate(
          providerWeb: ReCaptchaV3Provider(_webSiteKey),
        );
        return;
      }
      await FirebaseAppCheck.instance.activate(
        providerAndroid: kReleaseMode
            ? const AndroidPlayIntegrityProvider()
            : const AndroidDebugProvider(),
        providerApple: kReleaseMode
            ? const AppleAppAttestProvider()
            : const AppleDebugProvider(),
      );
    } catch (error) {
      debugPrint('App Check could not start: $error');
    }
  }
}
