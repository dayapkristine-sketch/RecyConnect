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

These are descriptions of the checked-in rules, not an independent audit or
proof that the same rules are deployed to the live Firebase project. Deploy
and test rules in a non-production environment first.

## Important security and correctness caveats

### Rules in the repository are not proof of deployed rules

The checked-in rules restrict initial account status and validate rating and
report writes. They still need emulator/rules testing and a separately
authorized deployment. Do not assume the live Firebase project uses this
version.

### The UI's approximate location is not field-level protection

`PostStore` writes exact `latitude`, `longitude`, phone, address, and other
post fields into a `posts/{postId}` document. The Firestore read rule allows
approved signed-in members to read a post while its status is `posted`;
Firestore does not redact selected fields for that reader. Although the request-details UI
rounds/masks the pin before acceptance, a client authorized to read the
document receives the full record. Protect exact pickup/contact details with a
data model or server-mediated design that does not return those fields until
authorized.

### Accepted-provider post updates are not field-limited

The post update rule prevents changing `householdUid`, but authorizes an
accepted provider to update the post without restricting the changed fields.
The client uses this permission for collection status changes; the rule does
not limit it to those expected fields. Add a field allowlist and validate
allowed state transitions before relying on this rule.

### In-memory data and account deletion

Material categories, measurement units, cancellation reasons, and failed-login
lock state are not currently durable Firebase records through their UI
workflows. Admin deletion removes a Firestore profile only; it does not delete
the Firebase Auth identity or Storage files. Treat these as incomplete and do
not promise cross-device persistence.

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
- No checked-in Firebase Cloud Functions or FCM setup exists.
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
6. Use test accounts and synthetic identity documents; do not use real private
   information for a classroom demo.

Example PowerShell commands (requires Firebase CLI authentication and project
access):

```powershell
firebase deploy --project recyconnect-mobile-app --only firestore:rules
firebase deploy --project recyconnect-mobile-app --only storage
flutter build web --release
firebase deploy --project recyconnect-mobile-app --only hosting
```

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

### Actual local validation for the current change set

Executed against the current working tree with Flutter 3.47.9 stable and Dart
3.13.7:

| Command | Result |
| --- | --- |
| `flutter analyze` | Passed — “No issues found!” |
| `flutter test` | Passed — all 4 tests passed (3 widget tests and 1 rating-identity unit test). |
| `flutter build apk --release` | Passed — built `build/app/outputs/flutter-apk/app-release.apk` (60.1 MB). |
| `firebase emulators:exec --only firestore --project demo-recyconnect "echo firestore-rules-loaded"` | Passed — Firestore Emulator loaded the checked-in rules. This confirms rule parsing/startup, not the authorization behavior of each rule. |

The tests in `test/widget_test.dart` cover initial app/theme-toggle rendering
and UID-based rating lookup behavior. They do not test Firebase Auth, Firestore
rule authorization outcomes, Storage uploads, multi-user workflows, offline
behavior, or map integration.
The successful APK build emitted a Kotlin Gradle Plugin compatibility warning
for `file_picker`, `firebase_auth`, and `package_info_plus`; monitor and update
those plugins as Flutter's Kotlin Gradle migration progresses.

The Firestore Emulator was used only to load/parse the rules; no production
Firebase data or rules were accessed or changed. The APK was built locally but
not installed or deployed; no web deployment was performed. The separate `pit_demo/`
containerized exercise has its own run instructions; it was not run here.

### Recommended demo checklist

- Register with synthetic details, verify the email, approve the account as an
  admin, then sign in.
- Test each role separately: household, collector, junk-shop owner, admin.
- Create a post, check provider visibility/notification, submit and decide an
  offer, then exchange messages and close the post.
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
- [GitHub validation workflow](../.github/workflows/flutter.yml)
