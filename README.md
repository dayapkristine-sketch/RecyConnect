# RecyConnect

## Documentation

The source-grounded study notes are organized in [`docs/`](docs/README.md):

- [System overview and development](docs/system-overview.md)
- [Architecture and Firebase data model](docs/architecture-and-data.md)
- [User workflows](docs/workflows.md)
- [Security, deployment, testing, and limitations](docs/security-deployment-testing.md)
- [System defense notes and sample Q&A](docs/defense-notes.md)

RecyConnect is a Flutter mobile and web application that connects households,
scrap collectors, junk shops, and administrators for community recycling.
Users can publish recyclable-material pickup requests, receive offers, agree on
a provider, communicate, view locations, and track the collection lifecycle.

## Project status

The application is connected to the Firebase project configured in
`lib/firebase_options.dart`:

```text
Project ID: recyconnect-mobile-app
```

Implemented backend services:

- Firebase Authentication with email/password login.
- Email verification and password reset.
- Optional device biometric verification after Firebase login for approved users.
- Cloud Firestore persistence with real-time listeners for posts, offers,
  notifications, and accepted-post conversations.
- Firestore security rules for authenticated and role-based access.
- Schema-versioned pickup privacy: open posts expose approximate coordinates;
  exact pickup/contact details are read from a restricted private document by
  the owner and accepted provider.
- Android FCM token registration and a notification-triggered Cloud Function
  sender are in source; push delivery still requires Firebase Functions
  deployment and project configuration.
- Firestore local persistence and a persistent OpenStreetMap tile cache after
  an area has been viewed online.
- Firebase Auth session restoration after browser/app refresh, so an approved
  user returns to the correct dashboard instead of being sent to login.
- Responsive Flutter layouts for mobile and web-sized screens.
- RecyConnect launcher branding for Android, iOS, and web/PWA installs using
  `web/recycon_icon.jpg`.

Registration identity documents and business permits are uploaded to Firebase
Storage, while their names, sizes, and download URLs are saved in Firestore.
Firebase Storage must first be initialized from the Firebase Console for this
upload flow to work. Recyclable-item photos are uploaded under the owning
household, and accepted-conversation photos are uploaded under the protected
conversation path. Firestore stores only secure download references.

## Main features

### Household / resident

- Register with contact information, account type, valid ID details, and
  required document selections.
- Verify the email address before signing in.
- Wait for administrator approval before using protected features.
- Create recyclable-material pickup posts.
- Select material, quantity, unit, address, schedule, notes, and optional
  high-value or price-request flags.
- Select a map location/pin and see the approximate location protection used
  before a provider accepts an offer.
- Receive, compare, accept, or decline collector/junk-shop offers.
- Offers are stored in Firestore and are reloaded for the household after a
  refresh; accepted providers can continue the same conversation.
- The app attempts to create an in-app notification for each approved
  collector and junk shop when a post is created, including ordinary/low-value
  materials; failed fan-out may be retried on a later authenticated session.
- Message the selected provider in real time after an offer is accepted;
  direct conversation metadata and messages are durable across devices.
- Share recyclable-item photos in accepted conversations; message records keep
  timestamps, read state, and Firebase Storage references.
- View notifications, collection history, and regular contacts (Suki).
- Use the rating/report screens and edit profile information; these records
  persist to Firebase.
- Explicitly migrate older posts to the protected pickup-details format from
  Collection History; existing posts are never migrated automatically.
- Log out of Firebase.

### Collector / junk shop

- Register as a collector or junk-shop owner.
- Junk shops can provide a business permit during registration.
- Browse available recycling requests.
- Older requests appear after the owning household confirms their privacy
  migration.
- Filter requests by material, distance, schedule, and other visible details.
- View the map pin or route information when permitted.
- Send an offer with amount, unit, and message.
- See eligible open posts and offer changes in real time while connected;
  legacy posts appear to providers after the household migrates them.
- View accepted jobs and collection history.
- Contact households through protected in-app messaging.
- Save regular contacts and receive notifications.
- Edit profile details and profile photos, saved to the Firebase profile and
  Storage.

### Administrator

- Review pending registrations.
- View account information and submitted document previews when the document
  metadata is present and Firebase Storage rules allow access.
- Approve, reject, suspend, reactivate, change roles, or delete Firestore
  profile documents. Deletion does not remove the Firebase Auth account or
  Storage files.
- Clear app-state lock indicators; the active Firebase login flow does not
  implement durable server-side account lockouts.
- Review persisted user reports, resolve or dismiss them with an optional
  moderation note, and remove inappropriate ratings.
- View dashboard activity and account statistics.
- Configure shared material categories, measurement units, and cancellation
  reasons in Firestore.
- Firebase Authentication handles sign-in and its own rate limiting; the app
  does not claim a custom server-enforced failed-login counter.
- Manage profile information and log out securely.

## User and data flow

```mermaid
flowchart TD
    A[Open RecyConnect] --> B[Firebase initializes]
    B --> C{Login or register}
    C -->|Register| D[Create Firebase Auth account]
    D --> E[Send verification email]
    E --> F[Create users/{uid} profile]
    F --> G[Administrator review]
    C -->|Login| H[Firebase email/password sign-in]
    H --> I[Read users/{uid}]
    I --> J{Verified and approved?}
    J -->|No| K[Show safe status message]
    J -->|Yes| L[Open role dashboard]
    L --> M[Household posts request]
    L --> N[Provider sends offer]
    M --> O[Firestore posts and offers]
    N --> O
    O --> P[Accept offer]
    P --> Q[Real-time protected messages and notifications]
    Q --> R[Collection / sold / cancelled history]
```

## Application architecture

```mermaid
flowchart LR
    UI[Flutter screens and widgets]
    STATE[Provider state: AppProvider and PostStore]
    AUTH[Firebase Authentication]
    DB[(Cloud Firestore)]
    FN[Cloud Function]
    PUSH[Android FCM]
    MAP[OpenStreetMap tiles]
    CACHE[(Local tile cache)]

    UI --> STATE
    STATE --> AUTH
    STATE --> DB
    DB --> FN --> PUSH
    UI --> MAP
    MAP --> CACHE
```

The application starts in `StartupApp`, initializes Firebase with Firestore
local persistence, initializes the offline map cache, and loads the saved
theme preference. The session gate restores the Firebase Auth session and
routes an approved user directly to the correct dashboard after a browser,
desktop, or mobile refresh. After authentication, `PostStore` subscribes to
open posts, household-owned posts, accepted-provider posts, offers,
notifications, direct conversations, and relevant post messages instead of
relying on delayed one-time refreshes.

Posts, offers, offer decisions, notifications, and messages are durable
Firestore records. A household UID is written when a post is created and is
never replaced by a provider UID during offer or status updates. Notification
records use stable IDs. The client attempts notification fan-out to approved
providers and retries eligible schema-version-2 posts when the household
reconnects; Firestore notifications remain the durable in-app record.

## Database design

The app uses the plural `users` collection. A profile document must use the
Firebase Authentication UID as its document ID:

```text
users/{firebaseAuthUid}
```

Example administrator profile:

```text
fullName: "System Administrator"        string
username: "admin"                       string
email: "admin@example.com"              string
role: "admin"                           string
status: "approved"                      string
idType: "other"                         string
phone: "..."                            string
address: "..."                          string
uid: "Firebase Auth UID"                string
emailVerified: false                     boolean
createdAt: server timestamp              timestamp
lastActive: server timestamp             timestamp
```

### Firestore collections

| Collection | Purpose | Main access rule |
| --- | --- | --- |
| `users` | Profiles, roles, status, contact details | Users see own profile; approved provider directory entries are readable; admins manage profiles |
| `users/{uid}/ratings` | One rating per reviewer/provider pair | Approved signed-in members can read; reviewer creates/updates; admins delete |
| `posts` | Household recyclable pickup requests | Authenticated users see permitted posts |
| `posts/{postId}/private/details` | Exact pickup location, address, and phone | Owner and accepted provider only |
| `posts/{postId}/offers` | Collector and junk-shop offers | Household owner, offer owner, or admin |
| `directConversations/{id}` | Durable direct-chat membership and last update | Conversation participants |
| `conversations/{id}/messages` | Direct and post-related messages | Message participants or admin |
| `notifications` | User-specific notifications | Recipient or admin actions |
| `activityLogs` | Append-only security and administrative activity records | Admin reads; signed-in actor creates only their own record |
| `favorites` | Suki / regular contacts | Owner or administrator |
| `reports` | User reports and moderation records | Reporter reads own reports; administrators review/update |
| `appConfig/systemSettings` | Shared material, unit, and cancellation lists | Approved members read; administrators write |
| `users/{uid}/devices` | Android FCM registrations | Owning account manages its tokens |

The source of truth for Firestore rules is [firestore.rules](firestore.rules).
New registrations use `users`. The admin directory also reads the legacy
singular `user` collection so existing records remain visible during migration;
new writes and account-management updates continue to use `users`. Move legacy
documents to `users` with the correct Firebase Auth UID when convenient.
Ratings and reports are stored in Firestore. Ratings are nested under the
reviewed provider's profile; report records are stored in the `reports`
collection.

## Uploaded images and documents

### Current behavior

The registration page accepts two valid-ID files (front and back) together,
plus a business permit for junk-shop accounts. JPG, JPEG, PNG, PDF, DOC, and
DOCX files are limited to 5 MB each. Household posts and profile editing also
allow image selection. Post photos and accepted-conversation photos are
uploaded to Firebase Storage after the related record is saved. The
registration documents are uploaded to Firebase Storage after the user account
is created. Firestore stores only document metadata and download URLs; binary
files are not placed directly inside Firestore documents.

### Firebase Spark plan and device synchronization

The application can use Firebase's no-cost Spark plan for a small number of
users and modest usage. Firebase Authentication and Firestore data remain
available across devices as long as every installed copy uses this same Firebase
project configuration, the user has internet access, and the deployed
Firestore rules allow the operation. Firestore usage is still subject to the
Spark plan's quotas.

The valid-ID front, valid-ID back, and business-permit files are now stored in
Firebase Storage and remain available to an administrator on another device.
Before testing registration uploads, open the Firebase Console, choose Storage,
click **Get started**, and select the project storage location. Do not put the
binary documents directly in Firestore.

### Production upload design

When permanent online uploads are enabled, use paths like:

```text
users/{uid}/profile/{fileName}
users/{uid}/verification/{fileName}
posts/{postId}/photo/{fileName}
```

The secure flow should be:

```mermaid
sequenceDiagram
    participant U as User
    participant A as Flutter app
    participant S as Firebase Storage
    participant F as Firestore
    participant Admin as Administrator

    U->>A: Select image or document
    A->>A: Validate type and size
    A->>S: Upload to user-owned path
    S-->>A: Return download URL
    A->>F: Save URL and metadata only
    Admin->>F: Read approved metadata
    Admin->>S: Read allowed verification file
```

Do not store passwords, private credentials, or unrestricted public file URLs.
Storage rules must validate authenticated ownership, file size, and content
type. Firebase Storage currently requires the Blaze billing plan for new or
continued Storage access, even though a no-cost usage quota may still apply.

## Security design

- Passwords are handled by Firebase Authentication and are never stored in
  Firestore.
- Registration requires email verification.
- Users sign in with the email address used during registration. The username
  is a profile identifier and is not queried before authentication.
- Registration sends the verification email immediately; login requires both
  administrator approval and a verified email address. If verification is still
  pending, the login form shows a bottom notice with resend and check actions.
- Password reset uses Firebase's reset-email flow. Gmail delivery also
  requires Email/Password Authentication and the reset email template/provider
  to be enabled in the Firebase Console; users are told to check spam.
- Users cannot update their own role or approval status after profile creation.
  The user-create rule permits only household/provider roles and requires the
  initial status to be `pending`.
- Users cannot self-register as administrators.
- Firestore rules deny all unmatched paths by default.
- Profiles are keyed by Firebase UID rather than a user-entered username.
- Messages are restricted to their sender and recipient.
- Notifications are restricted to their recipient.
- Every new household post attempts to create notifications for approved
  collector and junk-shop profiles; the provider dashboards also receive posts
  through a Firestore real-time listener.
- Android devices register FCM tokens in Firestore. A Cloud Function sends a
  generic push for each new notification document; this requires deploying
  the Function and configuring the Firebase project.
- Ratings and reports are persisted and have ownership/admin rules. The
  checked-in rules are not proof that the same rules are deployed to Firebase.
- New schema-version-2 posts keep exact coordinates, phone, and pickup address
  in an owner/accepted-provider-only private document. Open posts contain only
  an approximate point. The rules must be deployed before this boundary
  protects production data.
- Legacy posts require an explicit household migration in Collection History.
  Until migrated, the checked-in rules deny providers access to old open posts.
- Notes and photos remain visible to approved providers before acceptance;
  households should not place contact details in those fields.
- Household identity can be displayed anonymously before offer acceptance.
- Firebase Authentication applies its own sign-in throttling. The app does not
  claim a custom failed-login counter or account lockout.
- Device biometrics use the operating system prompt and never store fingerprint
  images, biometric templates, or passwords. Users can continue with their
  Firebase password when biometrics are unavailable or not enrolled.
- Logout signs out from Firebase and clears the current app state.
- Firebase local development files and environment overrides are excluded by
  [.gitignore](.gitignore).

Deploy Firestore rules with:

```powershell
firebase deploy --project recyconnect-mobile-app --only firestore:rules
```

Review [FIREBASE_SECURITY.md](FIREBASE_SECURITY.md) before deploying changes.
Security rules must be tested in the Firebase Emulator or Rules Playground
before production deployment.

## Offline map behavior

The map uses OpenStreetMap tiles and a persistent app-documents cache. A user
must open the needed map area once while online. Previously cached tiles can
then be viewed without an internet connection. New areas, routing requests,
and live location updates still require connectivity; no app can download an
arbitrary uncached map area while fully offline.

Offline map caching is not offline Firestore synchronization. Firestore data
can remain temporarily available in the app's local state, but the app should
not claim that every write is durable until it has successfully synchronized.

## Setup and run

Requirements:

- Flutter SDK compatible with the Dart SDK constraint in `pubspec.yaml`.
- Firebase project access.
- Android Studio/Xcode for mobile targets, or a supported browser for web.

Commands:

```powershell
flutter pub get
flutter analyze
flutter run
flutter build apk --release
flutter build web --release
```

The Android release artifact is available as
`build/app/outputs/flutter-apk/app-release.apk`. The installed Android
application display name is configured as `RecyConnect`.

## Release APK and installation

The current Android build is:

- The current local release is version `1.0.4+5`. GitHub release publishing is
  separate from pushing source code to `main`.

To install a newer local release on a connected Android phone or emulator:

```powershell
flutter pub get
flutter analyze
flutter test
flutter build apk --release
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

The phone may ask you to allow installation from the browser or file manager.
Only install APKs downloaded from a trusted project source. The APK connects
to the configured Firebase project when the device has internet access.

### Will the app work on different devices?

Yes, installed copies using the same Firebase project can share Firebase
Authentication accounts and records the app persists to Firestore: user
profiles and profile edits, posts, offers, messages, notifications, favorites,
ratings, reports, and activity-log records. Admin material/cancellation
settings are shared through Firestore. Android push availability depends on
the Cloud Function being deployed. Account deletion, biometric enrollment,
theme preference, and cached map tiles retain their existing account- or
device-specific limitations.

Before distributing the APK, confirm that the Firebase project is configured,
Email/Password Authentication is enabled, the Firestore database exists, and
the updated `firestore.rules` is deployed. The new app requires these rules
for private pickup-detail writes; older live rules may reject new posts and
continue exposing fields in legacy posts. Each device also needs internet
access.
Device-specific items are not shared: biometric enrollment, theme preference,
cached map tiles, and registration documents selected but not yet uploaded
remain local to that device. The current APK is connected to Firebase, but it
is not an automatically published public app; users still need the APK file or
a store-distributed build installed on their devices.

Before sharing a release with testers, verify:

1. A new user can register and receive an email verification message.
2. An administrator can approve the account and the approved user can sign in.
3. Household, collector, junk-shop, and administrator role restrictions work.
4. Posts, offers, messages, notifications, favorites, ratings, reports,
   profile edits, and activity-log records appear in Firestore/Storage.
5. Logout clears the session, and biometric verification offers password
   fallback when biometrics are unavailable or cancelled.
6. The app behaves safely with Wi-Fi disabled and then reconnects.

Do not use real passwords, identity documents, or private personal data for a
classroom demonstration. Create test accounts and remove test data afterward.

Firebase setup:

1. Enable Email/Password Authentication.
2. Create the Cloud Firestore database.
3. Deploy `firestore.rules`.
4. Create an administrator in Firebase Authentication.
5. Create the matching document at `users/{adminAuthUid}`.
6. Set `role` to `admin` and `status` to `approved`.
7. Verify the administrator email before signing in.

## Biometric authentication

After a successful Firebase login, approved household, collector, junk-shop,
and administrator users are shown a device biometric prompt. The app uses the
`local_auth` package and requests verification through the operating system;
the app never receives or stores the user's fingerprint or face data.

The login sequence is: Firebase email/password authentication, administrator
approval check, email verification check, then device biometric verification.
Biometrics never replace Firebase authentication or email verification.
Restoring an existing Firebase session after refresh routes directly to the
dashboard without repeating the login biometric step; the admin activity tab
has its own biometric gate.

On Android, the device must have a secure screen lock and at least one enrolled
fingerprint or other supported biometric. If biometrics are unavailable,
unenrolled, cancelled, or temporarily locked, the user can select **Continue
with password login**. Firebase email/password authentication remains the
account-level authentication method and is not replaced by local biometrics.

To test biometric authentication on Android:

1. Enroll a fingerprint in the device's security settings, or configure an
   enrolled biometric in a supported Android emulator.
2. Build and install the release APK with `flutter build apk --release`.
3. Sign in with an approved, email-verified account.
4. Complete the biometric prompt, or choose the password fallback.
5. Sign out and repeat the test with another approved role.

The admin activity log also remains protected by the biometric session check.

## GitHub teamwork

The local repository is initialized on the `main` branch. Create the remote
repository in GitHub, then run:

```powershell
git add .
git commit -m "Initial RecyConnect application"
git remote add origin https://github.com/YOUR-TEAM/YOUR-REPOSITORY.git
git push -u origin main
```

The repository is prepared for team collaboration with:

- [CONTRIBUTING.md](CONTRIBUTING.md) for branch, commit, review, and security
  rules.
- [Pull request template](.github/PULL_REQUEST_TEMPLATE.md) for consistent
  review information.
- [Bug report template](.github/ISSUE_TEMPLATE/bug_report.md) for reproducible
  issues.
- [Flutter validation workflow](.github/workflows/flutter.yml), which runs
  analysis, tests, and a web release build on pushes and pull requests to
  `main`.

After the first push, configure the GitHub repository with `main` as the
default branch, invite the team under **Settings > Collaborators**, and protect
`main` by requiring a pull request, one approval, and a successful validation
workflow before merging.

Daily team workflow:

```powershell
git switch main
git pull origin main
git switch -c feature/short-description
git add .
git commit -m "Describe the change"
git push -u origin feature/short-description
```

Open a pull request from the feature branch into `main`. Review the change,
run `flutter analyze` and relevant tests, then merge the pull request. Do not
commit passwords, Firebase service-account keys, `.env` files, or local build
directories.

## PIT alignment and remaining work

The current application demonstrates a functional Flutter/Firebase client with
authentication, role-based workflows, Firestore CRUD, notifications, reports,
responsive screens, and security rules.

If the PIT specifically requires a distributed-database prototype, Firebase
alone does not demonstrate the required database-node behavior. The mobile
client and the PIT demonstrator should therefore be presented as two connected
parts of the project, without claiming that Firebase itself is the PostgreSQL
node demonstration.

The separate PIT demonstrator is in [`pit_demo/`](pit_demo/README.md). It
contains a Docker Compose setup with household and provider PostgreSQL nodes,
replicated material reference data, a coordinator-side distributed join, and
successful/failure 2PC demonstrations. Run it from that folder with:

```powershell
docker compose up --abort-on-container-exit --build
docker compose down -v
```
