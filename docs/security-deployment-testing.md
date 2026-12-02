# Security, deployment, testing, and limitations

## Authentication and authorization

Firebase Authentication provides email/password identity. Passwords are sent
to Firebase Auth and are not written to Firestore by the app. Registration
sends email verification; login and session restoration check the verified
state and the Firestore account status. Admin identity is represented by a
Firestore profile with `role: admin`; Firestore rules consult that profile.

The current `firestore.rules` denies unmatched paths. Its intended policy
includes:

- Owners can read their own profile; administrators can manage profiles.
- Approved collectors and junk shops are readable by approved signed-in
  members for the provider directory.
- User creation is limited to household/provider roles with an initial
  `pending` status.
- Users cannot update their own role, status, or `emailVerified` fields after
  profile creation.
- Providers can create offers for posted requests when their profile role and
  status qualify.
- New public posts must use schema version 2, which excludes phone numbers,
  exact coordinates, and pickup addresses. The household owner and accepted
  provider can read `posts/{postId}/private/details`; other users cannot.
- Open-post reads are limited to approved providers and schema-version-2 posts.
  Legacy open posts require household-initiated migration before providers can
  read them under the new rules.
- Only administrators can write shared settings at
  `appConfig/systemSettings`. Approved members can read the settings.
- Device-token records are writable only by the owning user; Cloud Functions
  uses the Admin SDK to send Android pushes.
- Message access is constrained to direct-conversation members or participants
  in an accepted post conversation.
- Notifications are readable by the recipient; the recipient can update only
  `read`.
- Reports are visible to the reporter and administrators. Admin updates are
  limited to moderation status, note, and update timestamp.
- Ratings are readable by approved members, writable by the reviewer under
  their own UID, and deletable by administrators. Rating values and comment
  length are validated by the rules.
- Activity logs are readable by admins and may be created by a signed-in actor
  for their own UID.

These are descriptions of the checked-in rules, not proof that the same rules
are deployed to the live Firebase project. Deploy and test rules in a
non-production environment first.

## Important security and correctness caveats

### Rules in the repository are not proof of deployed rules

The checked-in rules restrict initial account status and validate rating and
report writes. They still need emulator/rules testing and a separately
authorized deployment. Do not assume the live Firebase project uses this
version.

The new app build depends on these rules: the previous rule set does not
authorize the private pickup-details writes required for new posts. Until the
updated rules are deployed, the client can fail to create posts and existing
legacy post documents may still expose their old fields to approved members.
Deploy and verify the rules before distributing this app build; no production
rules were changed as part of this work.

### Legacy posts need a deliberate migration

New schema-version-2 posts place exact coordinates, pickup address, phone, and
the household's private name in `posts/{postId}/private/details`. Open-post
documents expose only an approximate map point and a generic area label.
Firestore rules allow that private document to be read only by its household
owner and the provider accepted for the post. Notes and photos remain visible
to approved providers; users should not put contact details into those fields.

Existing schema-version-1 posts may still have exact data in the old public
document until their household explicitly chooses **Secure existing posts** in
Collection History. The app does not automatically rewrite live data. The
new rules prevent providers from reading unmigrated open posts, but those
legacy records remain dependent on deploying the updated rules. The migration
keeps offer/history data and removes the sensitive fields from the public
document only after writing the private copy.

Accepted providers can only update the expected status/collection fields;
owners can update their posts and perform the explicit migration. The rules
deny unmatched fields and default to deny.

### Authentication, settings, and device push

Admin material categories, measurement units, and cancellation reasons are
stored in the shared Firestore configuration document. The active sign-in
flow uses Firebase Authentication, which applies its own request throttling;
the unused local failed-attempt counter and misleading admin lock controls
were removed. Admin suspension remains a profile-status action, not an
Auth-level credential lock. Admin deletion removes a Firestore profile only;
it does not delete the Firebase Auth identity or Storage files.

Android FCM registration and a notification-triggered Cloud Function are
checked in, but push delivery is not active until Cloud Functions are deployed
and FCM is configured for the selected Firebase project. Deploying Functions
may require a billing-enabled Firebase plan. The Firestore in-app notification
continues to be the durable source if push delivery fails.

### Other limits

- `local_auth` calls the device biometric prompt. It does not supply
  server-side identity proof; restored sessions do not repeat the login
  biometric page. The admin activity screen has a separate local biometric
  gate.
- The current Android Gradle release build type uses the debug signing
  configuration. A release APK can be built for demos, but it is not a
  production Play Store signing setup.
- Firebase Storage paths and rules must be verified against the actual Firebase
  Console project. Storage usage/availability and billing depend on the
  project's current Firebase plan and configuration.
- Firebase rules and the Cloud Function are source-code changes only until
  separately deployed to the intended production project.
- Firebase client configuration identifies a project but is not a substitute
  for authorization. Do not add service-account private keys to the client or
  repository.

## Deployment configuration

`firebase.json` points Firestore rules to `firestore.rules`, Storage rules to
`storage.rules`, and Firebase Hosting's public directory to `build/web` with a
single-page-app rewrite. The project ID is `recyconnect-mobile-app`. The
Flutter app initializes from `lib/firebase_options.dart`; Android also uses
the Google Services Gradle plugin and
`android/app/google-services.json`.

Before deploying/demoing against a Firebase project:

1. Confirm the selected project ID in Firebase Console.
2. Enable Email/Password in Authentication.
3. Create the Firestore database and deploy/test Firestore rules.
4. Initialize Storage and deploy/test Storage rules if uploads are required.
5. Set up an administrator Auth account and matching approved profile document
   in `users/{authUid}`.
6. Configure Cloud Functions/FCM and billing before expecting Android push
   notifications.
7. Test legacy-post migration and access using synthetic accounts first. Do
   not migrate or deploy rules against existing production records without
   reviewing the exact impact.

Example PowerShell commands (requires Firebase CLI authentication and project
access):

```powershell
firebase deploy --project recyconnect-mobile-app --only firestore:rules
firebase deploy --project recyconnect-mobile-app --only storage
firebase deploy --project recyconnect-mobile-app --only functions
flutter build web --release
firebase deploy --project recyconnect-mobile-app --only hosting
```

The Functions directory targets Node.js 20. The deploy command runs its
TypeScript build as a predeploy step. No production deployment was performed
for this change.

The Android APK command is:

```powershell
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

The expected artifact path is
`build/app/outputs/flutter-apk/app-release.apk`. To install to a connected
device with Android Debug Bridge:

```powershell
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

The Android application ID is `com.example.application_recyconnect`; app
version/build number are declared in `pubspec.yaml`. Configure a dedicated
release signing key before any public/production distribution.

## Testing and verification

### Actual local validation for this change set

Executed against the current working tree with Flutter 3.47.9 stable and Dart
3.13.7:

| Command | Result |
| --- | --- |
| `flutter analyze` | Passed — “No issues found!” |
| `flutter test` | Passed — all 4 widget/unit tests passed. |
| `flutter build apk --release` | Passed — built `build/app/outputs/flutter-apk/app-release.apk` (60.6 MB). |
| `firebase emulators:exec --only firestore --project demo-recyconnect "npm --prefix rules_tests test"` | Passed — all 6 Firestore rule tests passed for public/private post reads, household-name privacy, accepted-provider access, legacy migration, admin settings, and device-token ownership. |
| `Set-Location functions; npm run build` | Passed — TypeScript Cloud Function compiled. |
| `Set-Location functions; npm audit --omit=dev` | Passed — 0 production dependency vulnerabilities reported. |
| `Set-Location rules_tests; npm audit` | Passed — 0 test dependency vulnerabilities reported. |

The tests in `test/widget_test.dart` cover initial app/theme-toggle rendering
and UID-based rating lookup behavior. The separate `rules_tests/` suite
exercises Firestore rules against the emulator. These tests do not exercise
live Firebase Authentication, Storage uploads, actual FCM delivery, complete
multi-user UI workflows, offline behavior, or map integration.
The successful APK build emitted a Kotlin Gradle Plugin compatibility warning
for `file_picker`, `firebase_auth`, and `package_info_plus`; monitor and update
those plugins as Flutter's Kotlin Gradle migration progresses.

The Firestore Emulator used the demo project ID; no production Firebase data,
rules, Functions, or legacy posts were accessed or changed. The APK was built
locally but not installed or deployed; no web deployment was performed. Push
delivery still needs a deployed Cloud Function and an Android device test. The
separate `pit_demo/` containerized exercise has its own run instructions; it
was not run here.

### Recommended demo checklist

- Register with synthetic details, verify the email, approve the account as an
  admin, then sign in.
- Test each role separately: household, collector, junk-shop owner, admin.
- Create a post, check provider visibility/notification, submit and decide an
  offer, then exchange messages and close the post.
- Verify that open providers cannot read the private post subdocument, and
  that only the owner and accepted provider can read it after acceptance.
- Use a synthetic legacy post to test the explicit migration prompt before
  migrating any existing production data.
- Confirm message/photo access and document access with the intended roles.
- Test cancellation, offline/reconnect, profile edit, report/rating, and
  account deletion behavior while explaining their current persistence limits.
- Verify the exact deployed Firebase rules and Storage setup before handling
  any real user data.

## Source files to review

- [`firestore.rules`](../firestore.rules)
- [`storage.rules`](../storage.rules)
- [`FIREBASE_SECURITY.md`](../FIREBASE_SECURITY.md)
- [`firebase.json`](../firebase.json)
- [`lib/services/firebase_service.dart`](../lib/services/firebase_service.dart)
- [`lib/providers/post_store.dart`](../lib/providers/post_store.dart)
- [`lib/providers/app_provider.dart`](../lib/providers/app_provider.dart)
- [`functions/src/index.ts`](../functions/src/index.ts)
- [`rules_tests/firestore-rules.test.js`](../rules_tests/firestore-rules.test.js)
- [GitHub validation workflow](../.github/workflows/flutter.yml)
