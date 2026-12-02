# Architecture and Firebase data model

## Runtime layers and communication

There is no custom HTTP API or server layer in the root Flutter app. Flutter
screens call `AppProvider` and `PostStore`; those providers use
`FirebaseService` and Firebase SDKs directly. `PostStore` maintains lists as a
UI cache and subscribes to Firestore snapshots for current posts, offers,
notifications, and conversations.

```mermaid
sequenceDiagram
    participant UI as Flutter screen
    participant State as Provider state
    participant Auth as Firebase Auth
    participant DB as Cloud Firestore
    participant Files as Firebase Storage
    UI->>State: User action
    State->>Auth: Register / sign in / sign out
    State->>DB: Read/write document or subscribe to snapshots
    State->>Files: Upload selected image/document
    Files-->>State: Download URL
    State->>DB: Persist URL and structured fields
    DB-->>State: Snapshot or write result
    State-->>UI: Notify listeners and update screen
```

At startup, `lib/main.dart` calls `Firebase.initializeApp` using
`DefaultFirebaseOptions.currentPlatform`, sets Firestore local persistence,
starts map-cache initialization without blocking the first screen, loads the
saved theme, and restores the current Auth user/profile. App state and theme
preferences are not server state.

## Firestore collections written/read by app code

The lists below are based on the collection paths and maps in
[`FirebaseService`](../lib/services/firebase_service.dart) and
[`PostStore`](../lib/providers/post_store.dart). Optional values may be absent
or `null`; timestamps are Firestore `Timestamp` values unless otherwise
indicated.

### `users/{authUid}`

Canonical profile document ID is the Firebase Auth UID. New registration
creates these fields:

| Field | Meaning |
| --- | --- |
| `uid` | Firebase Auth UID |
| `fullName`, `username`, `email` | Profile identity/contact |
| `emailVerified` | Initially `false`; Firebase Auth's verification state is checked separately at sign-in |
| `role`, `status`, `idType` | Enum names such as `household`, `pending`, `nationalId` |
| `phone`, `address` | Contact/address fields |
| `profilePhotoPath`, `profilePhotoUrl` | Optional uploaded profile-photo references |
| `createdAt`, `lastActive` | Server timestamps |
| `failedLoginAttempts` | Initial value `0`; current app lock logic is not durably updated |
| `documentsSubmitted` | Set false before uploads and true after upload flow completes |
| `idDocumentName` | Initial front-ID filename field written during profile creation |
| `idFrontDocumentName`, `idBackDocumentName`, `permitDocumentName` | Original selected filenames |
| `idFrontDocumentPath`, `idBackDocumentPath`, `permitDocumentPath` | Firebase Storage paths, when uploaded |
| `idFrontDocumentUrl`, `idBackDocumentUrl`, `permitDocumentUrl` | Download references returned by Firebase Storage |
| `idFrontDocumentSize`, `idBackDocumentSize`, `permitDocumentSize` | Byte counts |

Sign-in updates `lastActive`. Profile edits save `fullName`, `phone`, and
`address` to Firestore; an optional profile photo is uploaded to Storage and
its path and download URL are saved on the profile. Admin updates can set
`status`, `rejectionReason`, and `role`, along with `updatedAt`.

The legacy singular `user/{uid}` collection is read-only compatibility for
admin listing; new accounts use `users`.

### `posts/{postId}`

Post fields written by `_savePost`:

```text
householdUid, householdUsername, householdName, householdPhone
material, quantity, unit, latitude, longitude, address
scheduleLabel, scheduledAt, notes, photoUrl
priceRequested, highValue, anonymous
status, acceptedOfferId, acceptedProviderUid, collectorUsername
cancelReason, cancelledBy, completedAt, createdAt
```

`householdUid` is the Auth UID that owns the post. Status values are
`posted`, `accepted`, `collected`, `sold`, and `cancelled`. `scheduledAt` and
`completedAt` are timestamps when present. The complete pickup pin is written
as `latitude` and `longitude`; see the privacy caveat in
[security limitations](security-deployment-testing.md).

### `posts/{postId}/offers/{offerId}`

`collectorUsername`, `providerUid`, `collectorName`, `collectorPhone`,
`isJunkShop`, `amount`, `unit`, `message`, `status`, and `sentAt`.
Offer states are `pending`, `accepted`, and `declined`. A provider UID
identifies the Auth account that made the offer.

### `conversations/{conversationId}/messages/{messageId}`

The app uses this common message path for accepted-post conversations and
direct conversations. A post conversation ID is the post ID. A direct
conversation ID is the two usernames sorted and joined with `__`.

Message fields include `fromUid`, `fromUsername`, `fromName`, `toUid`,
`toUsername`, `text`, `photoUrl`, `read`, and `sentAt`. Post messages are
enabled after offer acceptance. A direct-chat metadata document is stored
separately in `directConversations`.

### `directConversations/{conversationId}`

Fields: `memberUids` (the two Auth UIDs), `memberUsernames` (the sorted
usernames), and `updatedAt`. Membership enables the direct-chat listeners and
is checked by the security rules.

### `notifications/{notificationId}`

Fields written by notification flows include `fromUid`, `toUid`,
`toUsername`, `message`, optional `postId`, `read`, and `sentAt`. A notification
is addressed to a UID; a post-created provider notification uses a stable
document ID derived from the post ID and provider UID. This is an in-app
notification document, not a Firebase Cloud Messaging push notification.

### `favorites/{favoriteId}`

Used for saved Suki/regular contacts. Fields: `ownerUid`, `ownerUsername`,
`name`, `phone`, `address`, `linkedUsername`, and `addedAt`.

### `activityLogs/{logId}`

App-created activity records have `actorUid`, `type`, `message`, and
`createdAt`. The admin loads the newest 200 records. The activity screen is
gated by device biometrics in the UI.

### `users/{providerUid}/ratings/{reviewerUid}`

Each reviewer has one rating document per provider, so submitting again
updates that review rather than creating a duplicate. Fields: `fromUid`,
`fromName`, `fromUsername`, `fromRole`, `toUid`, `toName`, `toUsername`,
`toRole`, `stars` (1-5), `comment` (up to 200 characters), and `createdAt`.
Approved members can read ratings; reviewers create or update their own;
administrators can delete ratings.

### `reports/{reportId}`

Fields: `reporterUid`, `reporterName`, `reporterUsername`, `reporterRole`,
`reportedUid`, `reportedName`, `reportedUsername`, `reportedRole`, `reason`,
`details` (up to 300 characters), `status` (`open`, `resolved`, or
`dismissed`), `adminNote`, and timestamps. The reporter can read their own
reports; administrators can review and update moderation status.

## Relationships

```mermaid
erDiagram
    USER ||--o{ POST : creates
    POST ||--o{ OFFER : receives
    USER ||--o{ OFFER : submits
    POST ||--o{ POST_MESSAGE : coordinates
    DIRECT_CONVERSATION ||--o{ DIRECT_MESSAGE : contains
    USER ||--o{ NOTIFICATION : receives
    USER ||--o{ FAVORITE : owns
    USER ||--o{ ACTIVITY_LOG : acts
    USER ||--o{ RATING : writes
    USER ||--o{ REPORT : files
```

These are logical relationships represented by UID/string fields and document
paths, not SQL foreign keys. Firestore does not enforce referential integrity
between them.

## Firebase Storage

The client uploads bytes with Firebase Storage SDK and saves the returned
download URL and path in Firestore.

| Content | Path used by code |
| --- | --- |
| Registration ID front/back and junk-shop permit | `users/{uid}/verification/{key}_{microseconds}.{ext}` |
| Profile photo | `users/{uid}/profile/profile_image` |
| Post photo | `posts/{householdUid}/{postId}/photo.jpg` |
| Post/direct chat photo | `messages/{postId-or-directConversationId}/{messageId}.jpg` |

The registration UI allows JPG/JPEG, PNG, PDF, DOC, and DOCX files up to
5 MiB each. Post and message photos are image uploads. `storage.rules` sets a
5 MiB write limit and checks image content types for profile/post/message
paths; verification-path writes are owner-only and size-limited. See the rules
and deployment notes before enabling real identity-document uploads.

## Local persistence

The app enables Firestore persistence with an unlimited configured cache size;
the exact offline behavior still depends on platform SDK support and network
state. The dark-mode preference uses `SharedPreferences`. Map tiles use a
separate local tile cache. Selected registration files are held in memory
until the registration upload flow sends them to Firebase Storage.
