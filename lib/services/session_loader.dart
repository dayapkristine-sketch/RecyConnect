import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/user_model.dart';
import '../providers/app_provider.dart';
import '../providers/post_store.dart';

/// One place that loads everything a signed-in user needs. It is used by
/// the login page, by session restore when the app opens, and by the
/// refresh button / pull-to-refresh, so all three load the same data.
class SessionLoader {
  SessionLoader._();

  /// Loads (or reloads) all data for the current user and starts the live
  /// listeners. Returns readable error messages; an empty list means success.
  static Future<List<String>> loadAll(AppProvider app, PostStore store) async {
    final user = app.currentUser;
    if (user == null) return const [];
    final errors = <String>[];

    try {
      await store.loadForCurrentUser();
    } catch (error) {
      errors.add('Could not load posts: $error');
    }

    final settingsError = await app.loadSystemSettings();
    if (settingsError != null) errors.add(settingsError);

    if (user.role == UserRole.admin) {
      var usersError = await app.loadUsersFromFirebase();
      // Right after the app opens, the first read can fail or come back
      // empty while the connection is still starting. Try again before
      // showing an empty user list.
      for (var attempt = 1;
          attempt <= 3 && (usersError != null || app.users.isEmpty);
          attempt++) {
        await Future<void>.delayed(Duration(seconds: attempt * 2));
        usersError = await app.loadUsersFromFirebase();
      }
      if (usersError != null) errors.add(usersError);
      final logsError = await app.loadActivityLogs();
      if (logsError != null) errors.add(logsError);
      app.startAdminUserSync();
    } else {
      // Households pick collectors from this list; collectors and junk shops
      // use it to show names and ratings.
      final directoryError = await app.loadProviderDirectoryFromFirebase();
      if (directoryError != null) errors.add(directoryError);
    }

    final feedbackError = await app.loadFeedbackFromFirebase();
    if (feedbackError != null) errors.add(feedbackError);
    app.startFeedbackSync();

    return errors;
  }

  /// Used by the refresh button and pull-to-refresh.
  static Future<void> refresh(BuildContext context) async {
    final app = context.read<AppProvider>();
    final store = context.read<PostStore>();
    final messenger = ScaffoldMessenger.maybeOf(context);
    final errors = await loadAll(app, store);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text(errors.isEmpty ? 'Up to date.' : errors.join('\n')),
        ),
      );
  }
}
