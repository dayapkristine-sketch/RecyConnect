# RecyConnect

**A community recycling app for Oroquieta City.** Households post their recyclables, collectors and junk shops send offers, and the two sides agree on a pickup or drop-off. An administrator verifies every account before it can be used.

Built with **Flutter** and **Firebase**. It runs on Android (APK), iOS and the web.

> Current version: **1.2.6** (build label `Build 1.2.6`, shown on the login screen and in the Menu)

---

## Table of contents

1. [How it works](#how-it-works)
2. [User roles and features](#user-roles-and-features)
3. [Privacy and location safety](#privacy-and-location-safety)
4. [Ratings and reviews](#ratings-and-reviews)
5. [Account verification](#account-verification)
6. [Security features](#security-features)
7. [UI and UX](#ui-and-ux)
8. [System architecture (backend)](#system-architecture-backend)
9. [Database (Cloud Firestore)](#database-cloud-firestore)
10. [Project structure](#project-structure)
11. [Setup and running](#setup-and-running)
12. [Building and deploying](#building-and-deploying)
13. [Free (Spark) vs Blaze plan](#free-spark-vs-blaze-plan)
14. [Troubleshooting](#troubleshooting)
15. [What's new in 1.2.6](#whats-new-in-126)
16. [What's new in 1.2.5](#whats-new-in-125)

---

## How it works

```
Household posts recyclables (barangay only is public)
        │
        ▼
Collectors / junk shops see the post ──► send an offer (price, schedule)
        │
        ▼
Household compares offers ──► accepts one
        │
        ▼
Accepted collector now sees the exact pin + phone
        │   (can download the route map for offline use)
        ▼
Pickup done ──► marked Collected / Sold ──► both sides can rate each other
```

Households can also skip the pickup: they can open **Collectors & Shops**, find a junk shop's drop-off point on the map, and bring the materials themselves.

**Accepted materials:** Plastic, Metal, Glass, Appliances. The admin can edit this list in System Settings.

**Post statuses:** `posted` → `accepted` → `collected` / `sold`, or `cancelled` (with a reason).

---

## User roles and features

### Household
- **Post recyclables:** material, quantity and unit, photo, barangay, house address or landmark (private), pinned location (private), and an optional "high value" flag or anonymous posting.
- **Offers:** compare offers from collectors and junk shops, then accept or decline.
- **Collectors & Shops:** a directory with ratings, search, Collectors/Junk Shops filters and a "Top rated" sort. It includes a **map of drop-off points** with directions, so households can deliver materials themselves.
- **History:** past posts and pickups, plus ratings for completed collections.
- **Messages:** chat per post and direct messages, with photo attachments.
- **Suki:** save favourite collectors and shops.
- **Notifications:** new offers, accepted jobs, messages and status changes.

### Collector and junk shop
- **Requests:** open household posts, filtered by **barangay** and sorted by Newest or Biggest. Only the barangay is shown until the household accepts your offer.
- **Send offers:** total, per kg or per piece pricing, with a proposed schedule.
- **My Pickups Map:** shows only your accepted jobs.
- **Route guide:** turn-by-turn route (OSRM) with live tracking. **Download for offline use** saves the map tiles and route, for areas without signal.
- **My Jobs:** accepted, completed and cancelled jobs. You can rate households after a finished pickup.
- **Drop-off point:** an optional public pin, set in Edit profile, so households can find your shop.
- **Suki, Messages, Notifications:** the same as for households.

### Administrator
- **Dashboard:** user counts by role and status, pending approvals, and open reports. The admin account is **not counted** as a user.
- **Approvals:** review ID documents and permits, with **automatic verification checks** and a **"Ready to approve"** chip. Approve one account at a time or **Approve all ready**.
- **User management:** approve, reject (with reason), suspend or delete accounts, and see inactive users.
- **Reports and ratings:** handle user reports and review ratings.
- **Security & backup:** security incident reports, failed sign-in monitoring, suspended accounts, and data backup and restore.
- **System settings:** materials list, measurement units and cancellation reasons.
- **Activity log:** a full audit trail of registrations, approvals, logins and security events.

---

## Privacy and location safety

Pinning a home location publicly is dangerous, so RecyConnect only shares it when needed:

| Information | Who can see it |
|---|---|
| Barangay (e.g. *Villaflor, Oroquieta City*) | All approved collectors and junk shops |
| Exact pin, house address, phone number | **Only** the collector or junk shop whose offer was accepted |
| Full name, email, ID documents | Only the owner and the admin |
| Username, photo, role, verified badge, ratings | Any approved member (public profile) |

- The exact address and phone are stored in a separate **private** document (`posts/{id}/private/...`). Firestore rules block everyone else from reading it.
- Public profiles show **no personal details**, only the username, photo, role, verified check, member-since date and ratings.
- The app asks users to **turn on location**, with a banner and a shortcut to settings, so pins and routes are accurate.

---

## Ratings and reviews

- You can rate **only after a completed pickup** (`collected` or `sold`) between the two people. The Firestore rules check this on the server, so it can't be bypassed.
- Rating works **both ways:** households rate collectors and junk shops, and collectors and junk shops rate households.
- **Reviews & Reports** page:
  - **About me** shows ratings you received (for collectors and junk shops, these come from households).
  - **I gave** shows ratings you gave.
  - **My reports** shows reports you filed and their status.

---

## Account verification

Every new account starts as **pending** and must be approved by the admin.

When the admin is busy, the system **pre-checks** each account automatically:

| Check | Passes when |
|---|---|
| Email verified | The user opened the verification link |
| ID uploaded | Front and back of a valid ID are present |
| Business permit | Uploaded (junk shops only) |
| Full name | At least two words, letters only |
| Phone number | Philippine mobile format `09XXXXXXXXX` |
| Address | Mentions Oroquieta City or one of its 47 barangays |
| No duplicates | Phone and email not used by another account |

If every check passes, the account shows **Ready to approve**, and the admin can approve it in one tap or use **Approve all ready**. The admin still makes the final decision.

Approved accounts get a **blue verified check** next to their username.

---

## Security features

| Feature | Details |
|---|---|
| Account lockout | 5 wrong passwords lock sign-in on that device for 15 minutes |
| Email verification | Required before the account can be approved |
| Admin approval | No access to the system until an admin approves the account |
| Biometric check | Optional fingerprint or face confirmation on supported devices |
| Change password | Requires the current password (re-authentication) |
| Privacy notice | Must be accepted when registering, and can be viewed anytime |
| Role-based access | Enforced by `firestore.rules` on the server, not only in the app |
| Private documents | IDs and permits are readable only by the owner and the admin |
| Security incident reports | Users report problems; the admin resolves them with a note |
| Failed sign-in monitoring | Shown to the admin in Security & backup |
| Audit trail | Sign-ins, sign-outs and important changes are logged; logs cannot be edited or overwritten, even by a restore |
| App Check | The app proves to Firebase that requests come from the real app (turned on in the Firebase Console) |
| Safe messages | Users see short messages only; technical details stay in the developer log |
| Backup and restore | The admin downloads a JSON backup (including photos, documents and messages) and can restore from it |
| Suspension | The admin can suspend accounts that are reported repeatedly |

---

## UI and UX

- **Dark Forest Greens theme** (`#051F20`, `#0B2B26`, `#163832`, `#235347`, `#8EB69B`, `#DAF1DE`; header gradient `#163832` → `#235347` → `#2F6B59`) with white cards on a light gray background, plus **dark mode**.
- **Login screen** over the leafy background image, with the build version shown at the bottom.
- **Facebook-style Menu tab:** a profile card at the top ("See your profile"), shortcut tiles, and then:
  - Edit profile
  - Reviews & Reports
  - Messages, Notifications, Suki
  - **Settings & privacy** (account details, change password, privacy notice, dark mode)
  - **Help & support**
  - **Report a problem**
  - **Log out**
- **Verified badges** on usernames throughout the app.
- **Public profile pages** that anyone can open by tapping a username.
- **Pull-to-refresh** and a refresh button on data screens, plus a sync-error banner with retry.
- **Maps:** OpenStreetMap with cached tiles, so previously viewed areas work offline.
- A **build label** on the login screen shows which version is installed.
- Layouts adapt to phone, tablet and web.

---

## System architecture (backend)

RecyConnect uses **Firebase as its backend**, so there's no separate server to maintain.

```
┌──────────────────────────┐
│   Flutter app (Dart)     │  UI, state (Provider), maps
│  Android / iOS / Web     │
└────────────┬─────────────┘
             │ Firebase SDKs
┌────────────▼─────────────┐
│ Firebase Authentication  │  email + password, email verification
├──────────────────────────┤
│ Cloud Firestore          │  database, real-time listeners, offline cache
│   + firestore.rules      │  server-side security for every read/write
├──────────────────────────┤
│ Firebase Storage         │  files (Blaze plan); falls back to Firestore
├──────────────────────────┤
│ Cloud Functions (opt.)   │  push notifications + automation (Blaze plan)
└──────────────────────────┘
External: OpenStreetMap tiles, OSRM routing
```

**How the app connects to Firebase:**
- `lib/firebase_options.dart` holds the project ID and keys. It's generated by `flutterfire configure`.
- `main.dart` calls `Firebase.initializeApp(...)` at startup.
- `android/app/google-services.json` holds the same settings for Android.

**Key technologies:**

| Area | Package / service |
|---|---|
| State management | `provider` (`AppProvider`, `PostStore`) |
| Auth | `firebase_auth` |
| Database | `cloud_firestore` (with offline persistence and auto-reconnect) |
| Files | `firebase_storage`, with a fallback to the Firestore `media` collection |
| Image compression | `image` (photos resized to at most 1280 px, JPEG quality 70) |
| Maps | `flutter_map` **8.3.2** (pinned; 8.4.0 crashed the maps), `latlong2`, `flutter_map_cache` |
| Routing | OSRM public API (`http`) |
| Location | `geolocator` |
| Pickers | `image_picker`, `file_picker` |
| Push notifications | `firebase_messaging`, `flutter_local_notifications` |
| Biometrics | `local_auth` |
| Local storage | `shared_preferences`, `path_provider` |

**Cloud Functions** (`functions/src/index.ts`, Blaze plan only):

| Function | What it does |
|---|---|
| `sendNotificationPush` | Sends a phone push notification for each new notification |
| `notifyAdminsOfNewAccount` | Alerts admins when someone registers |
| `notifyAccountStatusChange` | Tells users when they are approved, rejected or suspended |
| `flagRepeatedlyReportedAccounts` | Flags accounts with many reports |
| `hourlyAutomation` | Expires old posts and sends pickup and rating reminders |

---

## Database (Cloud Firestore)

Firestore has no fixed schema: collections and fields are created automatically when the app writes them. Access is controlled by `firestore.rules`.

| Collection | Contents | Who can read |
|---|---|---|
| `users/{uid}` | Full account: name, email, phone, address, role, status, document links, drop-off pin | Owner, admin |
| `users/{uid}/ratings/{raterUid}` | A rating given to this user (stars, comment, postId) | Approved members |
| `users/{uid}/devices/{id}` | Push notification tokens | Owner |
| `publicProfiles/{uid}` | Username, photo, role, verified flag, drop-off pin, member since | Approved members |
| `usernames/{username}` | Username → uid lookup (keeps usernames unique) | Approved members |
| `posts/{postId}` | Public post: materials, quantity, barangay, status, photo | Owner, approved providers (open posts), accepted provider |
| `posts/{postId}/private/{id}` | Exact pin, house address, phone | Owner, accepted provider, admin |
| `posts/{postId}/offers/{offerId}` | Offers: price, unit, schedule, status | Post owner, the offering provider |
| `collections/{postId}` | Accepted job between household and provider | The two parties, admin |
| `conversations/{id}/messages/{id}` | Chat per post | Participants |
| `directConversations/{id}` | Direct messages | Members |
| `notifications/{id}` | In-app notifications | Recipient |
| `favorites/{id}` | Suki (favourites) | Owner |
| `reports/{id}` | User reports | Reporter, admin |
| `securityReports/{id}` | Security incident reports | Reporter, admin |
| `activityLogs/{id}` | Audit trail | Admin (no edits allowed) |
| `media/{id}` | Base64 files when Storage is not available (max 700 KB) | Owner, admin; public photos for approved members |
| `appConfig/systemSettings` | System settings (materials, units, reasons) | Approved members; only the admin writes |

---

## Project structure

```
lib/
├── main.dart                  App entry, Firebase init, session gate
├── firebase_options.dart      Firebase project settings (generated)
├── models/                    AppUser, RecyclablePost, Offer, Rating, ActivityLog
├── providers/
│   ├── app_provider.dart      Users, ratings, reports, settings, verification checks
│   └── post_store.dart        Posts, offers, messages, notifications, suki
├── services/
│   ├── firebase_service.dart  Auth, profiles, users, ratings
│   ├── media_service.dart     Uploads (Storage → Firestore fallback), compression
│   ├── security_service.dart  Lockout, change password, incidents, backup/restore
│   ├── session_loader.dart    Loads data after login, with retries
│   ├── push_notification_service.dart
│   └── biometric_service.dart
├── screens/
│   ├── auth/                  Login, register, verify email, biometrics
│   ├── dashboards/            Household / collector / junk shop dashboards
│   ├── shared/                Menu, profiles, offers, chats, maps, settings
│   └── admin/                 Admin home, approvals, users, reports, security
├── widgets/                   Maps, ratings, profile badges, banners, headers
├── theme/app_theme.dart       Dark Forest Greens light and dark themes
└── utils/                     Barangays, location helpers, build label
firestore.rules                Server-side security rules
functions/src/index.ts         Cloud Functions (Blaze plan)
```

---

## Setup and running

**Requirements:** Flutter SDK (Dart `^3.13.7`), Android Studio or VS Code, and the Firebase CLI (`npm install -g firebase-tools`).

```bash
# 1. Get the packages
flutter pub get

# 2. Check the code
flutter analyze

# 3. Run on a connected phone or emulator
flutter run
```

To connect a different Firebase project, run `flutterfire configure` to regenerate `lib/firebase_options.dart`.

**First admin account:** register normally, then in the Firebase Console set that user's document in `users` to `role: "admin"` and `status: "approved"`.

---

## Building and deploying

```bash
# Deploy the security rules (required after every rules change)
firebase deploy --only firestore:rules

# Build the Android app
flutter clean
flutter pub get
flutter build apk --release
# Output: build/app/outputs/flutter-apk/app-release.apk

# Optional: web version
flutter build web
firebase deploy --only hosting

# Optional (Blaze plan): Cloud Functions
cd functions && npm install && cd ..
firebase deploy --only functions
```

Update `kAppBuildLabel` in `lib/utils/app_info.dart` before each release, so testers can confirm they have the new build.

---

## Free (Spark) vs Blaze plan

| Feature | Spark (free) | Blaze |
|---|---|---|
| Login, posts, offers, chat, ratings, admin | ✅ | ✅ |
| In-app notifications | ✅ | ✅ |
| Photos and documents | ✅ saved in Firestore (max 700 KB each; photos auto-compressed) | ✅ Firebase Storage |
| Push notifications when the app is closed | ❌ | ✅ |
| Automatic post expiry and reminders | ❌ | ✅ |
| Daily limits | About 50,000 reads and 20,000 writes | Pay as you go |

---

## Troubleshooting

| Problem | Fix |
|---|---|
| Collectors can't see posts | Deploy `firestore.rules`; make sure everyone has the latest APK (check the build label) |
| Photos don't upload or show | Deploy the rules (the `media` rules are needed); use photos instead of large PDFs |
| Admin sees no users | Pull to refresh; the app retries automatically. Check your internet connection |
| Data stops loading for the day | Free-plan quota reached: check Firestore → Usage |
| Old data still shows | Clear the app's storage or reinstall (offline cache) |
| "Locked" at login | Wait 15 minutes after 5 wrong passwords |

---

## What's new in 1.2.6

- Security update for the PIT checklist (see `SECURITY.md`)
- Sign-in and sign-out are recorded in the activity log
- Every error message is short and safe; the release error screen shows no technical text
- One password rule for registration and change password
- Backup now includes photos, documents, messages, notifications and favourites
- Deleting an account also removes its documents, offers, notifications, favourites and post contact details
- Stricter rules for activity-log entries and uploaded file types
- App Check code added; Dependabot also checks `functions/`

## What's new in 1.2.5

- New Dark Forest Greens color palette across the app
- Suki list fills itself from finished pickups for households, collectors and junk shops
- Updated diagrams (DFD, flowchart, ERD, class, use case, sequence) for the v1.2.5 design

## What's new in 1.2.4

- Saved chat messages load again, also after the pickup
- Profile circle in conversations (View profile / Send a message)
- Profile photo crop with confirmation; admin profile saves without phone or address
- Registration documents upload together so the admin can review them
- Households cancelling an open post notify every collector and junk shop that sent an offer; posts you offered on stay visible as "No longer available"

## What's new in 1.2.3

- Fixed the red map error on web ("A TileProvider that does not override supportsCancelLoading…") for households, collectors and junk shops
- Original login screen is restored
- The build label shows the version only (`Build 1.2.3`)
- Edit profile shows the right address label for each role (Shop, Home or Office address)
- Profile photo saves in a few seconds: the app no longer waits 40 seconds for Firebase Storage on the Spark plan, and photos are resized to 512 px first
- "Pending Offers" for collectors and junk shops counts only offers still waiting for the household
- Chat history stays after a pickup is collected, sold or cancelled (read-only)
- Ratings, user reports and security reports save correctly once the latest `firestore.rules` is published
- Saved chat messages load again (also after the pickup), with the profile circle on each conversation (tap: View profile / Send a message)
- Suki list fills automatically from finished pickups, for households, collectors and junk shops
- Profile photo: move and zoom, then confirm; admin profile saves without phone/address; registration documents upload in parallel
- Admin lists show users' profile photos
- Cancelled open posts notify every collector and junk shop that sent an offer; posts you offered on stay visible as "No longer available"
- Tab labels and header buttons (Reviews & Reports, Notifications) are white and readable
- Faster startup: posts, settings, reviews and users load at the same time

## What's new in 1.2.2

- Fixed maps showing a red or grey screen: `flutter_map` pinned to 8.3.2 and a simple OpenStreetMap credit label
- Fixed the blank Menu tab: shortcut tiles no longer use a nested grid, and a "Loading your profile" screen with Reload and Log out replaces the empty page
- Release builds now show a readable error message instead of a blank screen

## What's new in 1.2.0

- Location privacy: only the barangay is shown before an offer is accepted
- Offline route maps for collectors
- Drop-off map so households can deliver materials themselves
- Ratings only after a completed pickup, in both directions
- Fixed wording on the Reviews page for collectors and junk shops
- Facebook-style Menu, verified badges and public profiles
- Location-required banner
- Automatic verification checks, "Ready to approve" and Approve all ready
- Photos and documents work on the free plan (Firestore fallback with compression)
- Fixed posts not saving or showing (failed Storage uploads blocked posts)
- Fixed the admin user list not loading on mobile (auto-reconnect)
- Admin no longer counted as a user
- Paper and Cardboard removed from the default materials
