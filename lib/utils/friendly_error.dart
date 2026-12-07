import 'package:firebase_auth/firebase_auth.dart';

/// An error whose message was written for the user and is safe to show as is
/// (for example "This is not a RecyConnect backup file.").
class UserMessageException implements Exception {
  const UserMessageException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Turns any error into a short sentence a user can understand.
///
/// It never shows passwords, document paths, codes or stack traces
/// (PIT security item 15). The full error is still printed with
/// `debugPrint` for the developer, so call `debugPrint('...: $error')`
/// before showing `friendlyError(error)`.
String friendlyError(Object error) {
  if (error is UserMessageException) return error.message;
  if (error is FirebaseAuthException) {
    return switch (error.code) {
      'network-request-failed' => 'No internet connection.',
      'too-many-requests' => 'Too many attempts. Try again later.',
      'user-disabled' => 'This account is not allowed to sign in.',
      'email-already-in-use' => 'That email address is already registered.',
      'invalid-email' => 'Please enter a valid email address.',
      'weak-password' => 'Choose a stronger password.',
      'requires-recent-login' => 'Please log out and log in again first.',
      _ => 'Please check your details and try again.',
    };
  }
  if (error is FirebaseException) {
    return switch (error.code) {
      'permission-denied' => 'You are not allowed to do this.',
      'unavailable' || 'deadline-exceeded' =>
        'The server is busy or you are offline. Try again.',
      'not-found' => 'That record is no longer available.',
      'already-exists' => 'That record already exists.',
      'resource-exhausted' => 'Too many requests. Please wait a moment.',
      'unauthenticated' => 'Please sign in again.',
      _ => 'Something went wrong. Please try again.',
    };
  }
  return 'Something went wrong. Please try again.';
}
