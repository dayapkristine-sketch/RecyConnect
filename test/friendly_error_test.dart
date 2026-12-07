import 'package:application_recyconnect/utils/friendly_error.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Firestore errors become short sentences', () {
    final error = FirebaseException(
      plugin: 'cloud_firestore',
      code: 'permission-denied',
      message: 'Missing or insufficient permissions: users/abc123',
    );
    final text = friendlyError(error);
    expect(text, 'You are not allowed to do this.');
    expect(text.contains('abc123'), isFalse);
  });

  test('Auth errors never repeat the technical message', () {
    final error = FirebaseAuthException(
      code: 'internal-error',
      message: 'Raw backend text with a token',
    );
    expect(friendlyError(error), 'Please check your details and try again.');
  });

  test('unknown errors are generic', () {
    expect(
      friendlyError(StateError('stack trace details')),
      'Something went wrong. Please try again.',
    );
  });

  test('messages written for the user are kept', () {
    expect(
      friendlyError(const UserMessageException('This is not a backup file.')),
      'This is not a backup file.',
    );
  });
}
