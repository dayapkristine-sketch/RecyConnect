import 'package:application_recyconnect/main.dart';
import 'package:application_recyconnect/providers/app_provider.dart';
import 'package:application_recyconnect/models/feedback_model.dart';
import 'package:application_recyconnect/models/user_model.dart';
import 'package:application_recyconnect/widgets/theme_toggle.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('app starts without a login theme toggle', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AppProvider(),
        child: const RecyConnectApp(),
      ),
    );

    expect(find.text('RecyConnect'), findsOneWidget);
    expect(find.byTooltip('Switch to light mode'), findsNothing);
    expect(find.byTooltip('Switch to dark mode'), findsNothing);
  });

  testWidgets('icon-only theme toggle does not show a text label', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AppProvider(),
        child: const MaterialApp(
          home: Scaffold(body: ThemeToggle(iconOnly: true)),
        ),
      ),
    );

    expect(find.byType(IconButton), findsOneWidget);
    expect(find.text('Light mode'), findsNothing);
  });

  testWidgets('labeled theme toggle shows its current action', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AppProvider(),
        child: const MaterialApp(home: Scaffold(body: ThemeToggle())),
      ),
    );

    expect(find.text('Light mode'), findsOneWidget);
    expect(find.byType(TextButton), findsOneWidget);
  });

  test('rating lookups match Firebase-loaded profiles by UID', () {
    final app = AppProvider();
    final reviewer = AppUser(
      firebaseUid: 'household-uid',
      fullName: 'Household',
      username: 'household',
      password: '',
      role: UserRole.household,
      status: AccountStatus.approved,
    );
    final provider = AppUser(
      firebaseUid: 'collector-uid',
      fullName: 'Collector',
      username: 'collector',
      password: '',
      role: UserRole.collector,
      status: AccountStatus.approved,
    );
    final rating = Rating(
      from: reviewer,
      to: provider,
      stars: 5,
      comment: 'Reliable',
    );
    app.ratings.add(rating);

    final loadedReviewer = AppUser(
      firebaseUid: reviewer.firebaseUid,
      fullName: reviewer.fullName,
      username: reviewer.username,
      password: '',
      role: reviewer.role,
    );
    final loadedProvider = AppUser(
      firebaseUid: provider.firebaseUid,
      fullName: provider.fullName,
      username: provider.username,
      password: '',
      role: provider.role,
    );

    expect(app.ratingBy(loadedReviewer, loadedProvider), same(rating));
    expect(app.ratingCount(loadedProvider), 1);
    app.dispose();
  });
}
