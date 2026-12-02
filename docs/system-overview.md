# System overview and development

## What RecyConnect is

RecyConnect is a Flutter client for coordinating household recyclable-material
pickup with collectors and junk shops. A household creates a pickup post;
providers browse open posts and submit price offers; the household can accept
one offer; the parties can then coordinate through an in-app conversation.
Administrators review accounts and perform moderation and account-management
actions.

The app's Firebase project is selected in
[`lib/firebase_options.dart`](../lib/firebase_options.dart) and
[`firebase.json`](../firebase.json). The configured project ID is
`recyconnect-mobile-app`.

## Objectives and users

| User | Intended role in the current app |
| --- | --- |
| Household | Register, submit identity documents, create and track pickup posts, review provider offers, message the accepted provider, and manage saved contacts. |
| Collector | Register for approval, browse posted material requests, send an offer, manage accepted work, and communicate with the household. |
| Junk-shop owner | Use the provider workflow and submit a business permit during registration. |
| Administrator | Review user profiles/documents, approve or reject registrations, suspend/reactivate accounts, change roles, review and resolve reports, moderate ratings, and inspect activity logs. |

Roles and account states are declared in
[`lib/models/user_model.dart`](../lib/models/user_model.dart): `household`,
`collector`, `junkShop`, and `admin`; `pending`, `approved`, `rejected`, and
`suspended`.

## Current feature status

### Persisted by the app

- Firebase email/password authentication, account profiles, verification
  document metadata and uploads.
- Pickup posts, provider offers, offer decisions, conversation messages,
  message photos, notifications, saved Suki contacts, and activity-log records.
- Profile edits and photos, provider-directory loading, ratings, and reports.
- Admin role/status changes on the Firestore profile.
- Admin material categories, measurement units, and cancellation reasons in
  shared Firestore configuration.
- Android FCM token registration and a Firestore-triggered Cloud Function
  sender are implemented in source; production pushes require deployment.
- New posts keep exact pickup/contact details in a restricted private
  subdocument; existing legacy posts require explicit household migration.
- Post/offer/message/notification snapshots while a signed-in user is active.

### Remaining local or incomplete state

- A user deletion removes the Firestore profile through the current app flow;
  it does not delete the Firebase Authentication account or associated Storage
  objects.

See [Security, deployment, testing, and limitations](security-deployment-testing.md)
for security-rule gaps and deployment caveats.

## Scope and limitations

The Flutter client talks directly to Firebase Authentication, Cloud Firestore,
and Firebase Storage. A small TypeScript Cloud Function sends generic Android
FCM pushes when in-app notification documents are created. It is not a general
application API or a replacement for the direct Firebase client architecture.
The function and rules must still be deployed to the intended project before
production push delivery or pickup-data protection is active.

Maps use `flutter_map`, OpenStreetMap tile URLs, `latlong2`, and `geolocator`.
The app can display the map and cached tiles, but this is not a full offline
mapping/routing service. New map tiles and live location require connectivity.

Firebase options are present for Android, iOS, macOS, web, and Windows. The
Linux runner exists, but `DefaultFirebaseOptions.currentPlatform` explicitly
throws for Linux because no Linux Firebase configuration is supplied.

## Architecture at a glance

```mermaid
flowchart LR
    User --> Screens[Flutter screens and widgets]
    Screens --> Providers[Provider: AppProvider and PostStore]
    Providers --> Auth[Firebase Authentication]
    Providers --> Firestore[(Cloud Firestore)]
    Providers --> Storage[(Firebase Storage)]
    Firestore --> Functions[Cloud Function]
    Functions --> FCM[Android push notifications]
    Screens --> Maps[OpenStreetMap tiles and device location]
    Maps --> Cache[Local map-tile cache]
    Prefs[SharedPreferences: theme] --> Screens
```

`StartupApp` initializes Firebase, enables Firestore persistence, starts the
optional map cache, and loads the saved theme. `RecyConnectApp` provides
`AppProvider` and `PostStore`. `_SessionGate` restores a Firebase session and
selects the dashboard by role. See
[`lib/main.dart`](../lib/main.dart).

## Development process and tools

The project is written in Dart using Flutter. State is shared with the
`provider` package. Firebase integration uses `firebase_core`,
`firebase_auth`, `cloud_firestore`, `firebase_storage`, `firebase_messaging`,
and `flutter_local_notifications`; the related source is in `lib/services/`
and `lib/providers/`. The notification sender uses TypeScript, Node.js 20,
`firebase-admin`, and `firebase-functions` under `functions/`.

Other declared packages include `local_auth` for OS biometric prompts,
`file_picker` and `image_picker` for file selection, `flutter_map`,
`latlong2`, and `geolocator` for location/map screens, `shared_preferences`
for the theme preference, and `url_launcher` for opening external links.
Versions and the Dart SDK constraint are in [`pubspec.yaml`](../pubspec.yaml).

The Android project uses Gradle Kotlin DSL and Java 17 compile options; the
other platform folders contain Flutter runner projects. Formatting/lint rules
are configured in [`analysis_options.yaml`](../analysis_options.yaml).
GitHub Actions runs dependency resolution, `flutter analyze`, `flutter test`,
and a web release build on pushes and pull requests to `main`.

The checked-in source establishes the current architecture and workflows, not
a reliable historical chronology of team tasks or milestone dates. No
development timeline is inferred here.

## Repository map

```text
lib/
  main.dart                 Firebase startup, providers, session routing
  firebase_options.dart     Per-platform Firebase client configuration
  models/                   User, post, offer, chat, report, rating, log models
  providers/
    app_provider.dart       Auth-adjacent UI state, admin actions, local feedback
    post_store.dart         Firestore posts, offers, messages, notifications, favorites
  services/
    firebase_service.dart   Authentication, profiles, admin, logs, Storage uploads
    push_notification_service.dart  Android FCM registration and local alerts
    biometric_service.dart  Device biometric prompt
  screens/
    auth/                   Login, registration, verification, logout
    dashboards/             Household, collector, junk-shop, role routing
    shared/                 Posts, maps, chats, notifications, profiles, Suki
    admin/                  Admin dashboard, accounts, reports, activity
  widgets/                  Reusable controls, maps, ratings, post UI
  theme/                    Light/dark theme
  utils/                    Location and URL helpers
test/
  widget_test.dart          Three focused widget tests
android/, ios/, web/, ...   Flutter platform projects
firestore.rules             Firestore access policy
storage.rules               Storage access policy
firebase.json               Firebase CLI rules and Hosting configuration
functions/src/index.ts      Firestore-triggered Android push sender
pit_demo/                   Separate PostgreSQL distributed-database exercise
```

## Local setup

Install the Flutter SDK compatible with the constraint in `pubspec.yaml`, and
install Android Studio for Android builds. Firebase Console access is needed
to enable the app's Auth, Firestore, and Storage services and to manage
production configuration.

From the repository root in PowerShell:

```powershell
flutter pub get
flutter analyze
flutter test
flutter run
```

For Firebase CLI deployment, install and authenticate the Firebase CLI, then
select or explicitly provide the configured project as shown in
[deployment instructions](security-deployment-testing.md).
