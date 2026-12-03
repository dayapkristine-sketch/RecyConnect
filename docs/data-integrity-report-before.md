# Data Integrity Report — Before

## Scope and evidence

This report describes checked-in code, rules, and the database shape supplied
with the investigation. The workspace has Firebase client configuration for
project `recyconnect-mobile-app`, but no authenticated Firebase Console or
Firestore export is available here. The reported three-collection live snapshot
is therefore user-supplied evidence, not independently queried. No live records
were read, changed, or recovered during this investigation.

The admin interface is part of this Flutter project: Flutter routes to
`lib/screens/admin/admin_dashboard.dart`, and `firebase.json` hosts `build/web`.
This is not a separate admin repository. The configured app targets Android,
iOS, and web. Windows/macOS target configuration is also present, but the
requested product targets are Android, iOS, and web.

## A1. Data-operation inventory

| File | Class / method | Operation (read/write/listen/delete) | Call used | Collection / document path | Fields | User role that triggers it |
|---|---|---|---|---|---|---|
| `lib/main.dart` | `_StartupAppState._initialize` | initialize/cache | `Firebase.initializeApp`, Firestore settings | Firebase project; local Firestore persistence | none | all |
| `lib/main.dart` | `_SessionGateState._restore` | read | `AppProvider.restoreFirebaseSession`; calls `PostStore.loadForCurrentUser` | `users/{uid}`, posts, notifications, settings | profile and role-specific data | all on startup |
| `lib/main.dart` | `_SessionGateState._restore` | listen/start | `startAdminUserSync`, `loadSystemSettings`, `loadProviderDirectoryFromFirebase` | `users`, `appConfig/systemSettings` | profiles/config | admin; household |
| `lib/providers/app_provider.dart` | `loadTheme`, `toggleTheme` | local read/write | `SharedPreferences.getInstance`, `getBool`, `setBool` | device preference `recyconnect_dark_mode` | theme | all |
| `lib/providers/app_provider.dart` | `register`, `_log`, getters | in-memory write/read | mutable `users`, `logs`, `ratings`, `reports`, categories, units, reasons | process memory only | account/feedback/config cache | UI actions/all |
| `lib/providers/app_provider.dart` | `loginWithFirebase`, `restoreFirebaseSession`, logout methods | auth/profile read/write | Firebase Auth and `FirebaseService` | Auth; `users/{uid}` | identity, role, status, lastActive | all |
| `lib/providers/app_provider.dart` | `loadUsersFromFirebase`, `startAdminUserSync` | read/listen | `get`, `snapshots` via `FirebaseService` | `users`, legacy `user` | profile/admin fields | admin |
| `lib/providers/app_provider.dart` | provider/settings/feedback loaders | read/listen | `get`, `snapshots`, `collectionGroup`, report queries via `FirebaseService` | `users`, `appConfig/systemSettings`, `users/{uid}/ratings`, `reports` | provider profile, category settings, ratings, reports | household/admin/member |
| `lib/providers/app_provider.dart` | admin profile/report/settings actions | write/delete | `set(merge:true)`, `update`, `delete` through `FirebaseService`; `_log` launches a log write | `users/{uid}`, `reports/{id}`, `appConfig/systemSettings`, `activityLogs/{id}` | status/role/profile, moderation, config, actor/type/message/timestamp | admin/member |
| `lib/services/firebase_service.dart` | `loadSystemSettings`, `watchSystemSettings`, `saveSystemSettings` | read/listen/write | `get`, `snapshots`, `set` (no merge) | `appConfig/systemSettings` | categories, units, cancellation reasons, updatedAt/by | approved member/admin |
| `lib/services/firebase_service.dart` | `registerUser`, `signIn`, `loadCurrentUserProfile` | write/read/auth | Auth create/sign-in/reload/sign-out; `set`, `get` | `users/{authUid}` | UID, name, username, email, role, status, contacts, document metadata, timestamps | registrant/all |
| `lib/services/firebase_service.dart` | email/reset/signout methods | auth write | `sendEmailVerification`, `sendPasswordResetEmail`, `signOut` | Firebase Auth | email/password handled by Auth | signed-in/user |
| `lib/services/firebase_service.dart` | activity methods | write/read | `add`, `orderBy(createdAt)`, `limit(200)`, `get` | `activityLogs/{autoId}` | actorUid, type, message, createdAt | signed-in/admin |
| `lib/services/firebase_service.dart` | `updateProfile`, registration upload | write/upload/read URL | `set(merge:true)`, `putData`, `getDownloadURL` | `users/{uid}`, `users/{uid}/profile/*`, `users/{uid}/verification/*` | profile fields, paths, URLs, file names/sizes | owner/admin upload flow |
| `lib/services/firebase_service.dart` | provider and admin loaders | read/listen | `where(role,status)`, `get`; `users.snapshots`; legacy `user.get` | `users`, `user` | profile fields | household/admin |
| `lib/services/firebase_service.dart` | rating/report methods | read/write/delete | `collectionGroup('ratings').get`, `set`, `delete`; reporter `where().get`; report `set`, `update` | `users/{providerUid}/ratings/{reviewerUid}`, `reports/{id}` | identities, stars/comment, reason/status/timestamps | approved member/admin |
| `lib/services/push_notification_service.dart` | token register/remove | write/delete | `set`, `delete` | `users/{uid}/devices/{tokenId}` | token, platform, updatedAt | Android signed-in user |
| `lib/providers/post_store.dart` | `addPost`, `_savePost`, migration | write/read-upload | batch `set/update/commit`, `putData`, `getDownloadURL`; merge used for post | `posts/{postId}`, `posts/{postId}/private/details`, Storage `posts/{uid}/{postId}/photo.jpg` | public post fields; private location/contact; photo URL; schemaVersion | household |
| `lib/providers/post_store.dart` | `_notifyAllProviders`, retry | read/write | users query `.where(role whereIn,status).get`; notification `set(merge:true)` | `users`; `notifications/{post-provider-id}` | role/status/username; from/to UID, postId, message, sentAt | household post creation/retry |
| `lib/providers/post_store.dart` | `_saveOffer`, `sendOffer`, `_watchOffers` | write/listen | subcollection `.set(merge:true)`, `.snapshots()`, provider `.where(providerUid)` | `posts/{postId}/offers/{offerId}` | provider identity/name/phone, amount/unit/message/status/sentAt | collector/junk shop; household listener |
| `lib/providers/post_store.dart` | `respondOffer` | write | separate offer `set`, other offer `set`s, post batch write | offers and `posts/{postId}` | offer status; accepted offer/provider; post status | household |
| `lib/providers/post_store.dart` | post/notification listeners | listen | `.where(...).snapshots()`; notification listener by `toUid`; no explicit orderBy | `posts`, `notifications` | post and recipient notification documents | household/provider |
| `lib/providers/post_store.dart` | `_saveNotification`, read markers | read/write | username query `.where(username).limit(1).get`; notification `set`, `update` | `users`, `notifications/{id}` | from/to IDs, message/postId/read/sentAt | members |
| `lib/providers/post_store.dart` | post/direct message writers/listeners | write/upload/listen/read | message `.set`; direct metadata `.set(merge:true)`; `where(fromUid/toUid).snapshots`; `putData/getDownloadURL`; read-state query `.get` + batch | `conversations/{id}/messages/{messageId}`, `directConversations/{id}`, Storage `messages/{id}/{messageId}.jpg` | participant UIDs/usernames, text/photoUrl/read/sentAt, memberUids | post participants/direct-chat users |
| `lib/providers/post_store.dart` | `_saveSuki`, `_loadSuki`, add/remove | read/write/delete | `set`, `where(ownerUid).get`, `delete` | `favorites/{id}` | owner, contact details, linked username, addedAt | signed-in user |
| `lib/providers/post_store.dart` | `_loadPrivateDetails`, `_uidForUsername` | read | `.get`; `where(username).limit(1).get` | private post details; `users` | exact coordinates/contact; UID lookup | owner/accepted provider/member |
| UI screens | `StreamBuilder` / `FutureBuilder` | listen/read | No direct `StreamBuilder` or `FutureBuilder` occurrence found; screens consume Provider caches | n/a | n/a | n/a |

`FieldValue.serverTimestamp()` is used for many profile/settings/activity
records, but post/offer/message/notification writers often serialize client
`DateTime` to `Timestamp`. No `FieldValue.arrayUnion`, `arrayRemove`, or
`increment` usage was found. Offer and message lists are represented by
subcollections, but some Suki and other state updates are optimistic and
unawaited. Firestore `WriteBatch` is used for post/private-detail writes,
legacy privacy migration, and marking messages read. No `runTransaction` is
used before this report. Firebase Storage uses `putData` and
`getDownloadURL`; no `putFile` occurrence was found. `authStateChanges()` and
web `setPersistence()` are not used before this report.

## A2. Feature implementation status

“Implemented” means a connected code path exists, not that the live Firebase
deployment or end-to-end behavior was independently verified.

| Feature | Status | Files | Data destination / evidence | Missing or broken |
|---|---|---|---|---|
| Household registration UI | IMPLEMENTED | `register_page.dart`, `app_provider.dart`, `firebase_service.dart` | Auth + `users/{uid}` + Storage verification | User must still test uploads/deployment |
| Household login UI | PARTIAL | `login_page.dart`, `app_provider.dart`, `firebase_service.dart` | Firebase Auth + `users/{uid}` | Session restore reads `currentUser` before waiting for Auth initialization |
| Household dashboard | PARTIAL | `household_dashboard.dart`, `post_store.dart` | Provider cache backed by posts/offers/notifications | Error paths and some actions are optimistic/unawaited |
| Recyclable post form (type/quantity/photo/notes) | PARTIAL | `household_dashboard.dart`, `post_store.dart` | `posts/{postId}`, Storage photo | Real write exists; clients show optimistic state and client timestamps |
| Location pinning and coordinate persistence | IMPLEMENTED | `location_picker_page.dart`, `household_dashboard.dart`, `post_store.dart` | `posts/{id}/private/details` plus approximate coordinates in `posts/{id}` | Depends on rules deployed; legacy records require explicit migration |
| Pickup schedule | IMPLEMENTED | `household_dashboard.dart`, `post_store.dart` | `posts/{id}.scheduleLabel/scheduledAt` | Not independently verified against live database |
| Edit or cancel post | PARTIAL | `household_dashboard.dart`, `post_store.dart` | Post update; cancellation reason stored on post | No complete post-edit flow found; cancel write is unawaited |
| Price inquiry | PARTIAL | `household_dashboard.dart`, `recyclable_post.dart` | `priceRequested` on post | No separate inquiry record/workflow |
| Offer review/acceptance/contact collector | PARTIAL | `household_dashboard.dart`, `post_store.dart`, `post_chat_page.dart` | `posts/{id}/offers/{id}` and `conversations/{postId}/messages` | Offer schema lacks required stable reference fields; acceptance is not atomic and does not create a collection record |
| Suki contacts and notifications | PARTIAL | `suki_page.dart`, `post_store.dart` | `favorites/{id}`, `notifications/{id}` | Some operations are unawaited; notification target resolved by username |
| Collection status/cancellation reason | PARTIAL | `request_details_page.dart`, `household_dashboard.dart`, `post_store.dart` | Status/reason fields on `posts/{id}` | Status write is unawaited in UI path; no separate collection record |
| Collection history | PARTIAL | household/provider dashboards, `post_store.dart` | Reconstructed from posts | Provider history filters via username and in-memory offers; no collection entity |
| Map/location errors and fallback | PARTIAL | `location_picker_page.dart`, `location_helper.dart`, `route_map_page.dart` | Device location/map cache | Fallback/error behavior exists but requires device testing |
| Collector/junk-shop registration/login UI | IMPLEMENTED | `register_page.dart`, `login_page.dart`, `firebase_service.dart` | Auth + `users/{uid}` + verification Storage | Live role setup/deployment not verified |
| Junk-shop owner registration form | IMPLEMENTED | `register_page.dart`, `firebase_service.dart` | `users/{uid}` + Storage permit | Deployment/upload permissions must be tested |
| Provider dashboard | PARTIAL | `provider_dashboard.dart`, `post_store.dart` | Realtime open and accepted post listeners | Existing role/status filtering/index and rules deployment must be verified |
| Request list/filter/details | PARTIAL | provider dashboard, `request_details_page.dart` | `posts` snapshots; filtering mostly client-side | Area/material/quantity/distance filtering is incomplete or client-only |
| Offer sending | PARTIAL | `request_details_page.dart`, `post_store.dart` | `posts/{id}/offers/{id}` | Uses `amount/sentAt/providerUid`, not canonical `price/createdAt/offererId`; no loading guard at store level |
| Accepted request/contact/map | PARTIAL | request details, route map, post store | Private post details after acceptance | Access dependent on correct accepted offer identity and deployed rules |
| Provider Suki/notifications | PARTIAL | provider dashboard, `suki_page.dart`, `post_store.dart` | favorites/notifications | Optimistic/unawaited operations |
| Provider status/history | PARTIAL | `request_details_page.dart`, provider dashboard | Post status fields | Non-atomic writes; no dedicated collection record |
| Users/posts/locations backend | PARTIAL | Firebase service, post store, rules | `users`, `posts`, private post details | No referential integrity; schema split; live rules unknown |
| Offers backend | PARTIAL | `post_store.dart`, `firestore.rules` | `posts/{postId}/offers/{offerId}` | Stored path exists in code; field contract differs from requested canonical schema |
| Collections/transactions backend | NOT YET IMPLEMENTED | no collection writer/model found | Nowhere as a separate entity | Lifecycle currently encoded only on post |
| Authentication | PARTIAL | Firebase service, app provider, main | Firebase Auth | Auth-state listener/web persistence not used; status changes checked on restore/sign-in only |
| Account lockout | NOT YET IMPLEMENTED | no durable failed-attempt service found | Nowhere | Firebase Auth throttling is not an app-enforced lockout |
| Role-based access | PARTIAL | `user_model.dart`, `firestore.rules`, UI | `users/{uid}.role/status` | Rules are source-only evidence; status checks are inconsistent in some paths |
| Profile/post/location storage | IMPLEMENTED | Firebase service, post store | `users`, `posts`, private details | Existing write flows need end-to-end verification |
| Request browse/filter | PARTIAL | provider dashboard, post store | Post snapshots + local filtering | No consistent server-side filters/index evidence |
| Offer selection/contacts/notification | PARTIAL | PostStore and household/provider screens | Offer/notification subcollections | Acceptance and fan-out are not one atomic, confirmed workflow |
| Collection status/reasons/history | PARTIAL | dashboards, post store | fields on `posts` | No `collections` records/history |
| Map integration | PARTIAL | OSM/map/location helpers | OpenStreetMap + local tile cache | No separate location service; platform testing needed |
| Messaging/attachments | PARTIAL | chat pages, post store, rules | message subcollection + Storage | Text/direct sends launch writes without awaiting; direct chats are not tied to collection records |
| Ratings/reviews | PARTIAL | provider profile/rating widgets/Firebase service | `users/{providerUid}/ratings/{reviewerUid}` | Not linked to a completed transaction; no transaction-based eligibility |
| Admin login | PARTIAL | login page, Firebase service | Firebase Auth + `users/{uid}` role | Admin identity is profile-based; manual setup; live rules unknown |
| Biometric gate for activity log | PARTIAL | biometric service/activity tab | device-local biometric only | UI gate, not server-side identity assurance |
| Admin dashboard counts | PARTIAL | admin dashboard/home/app provider | In-memory admin `users` loaded from Firestore; no hardcoded count logic indicated | Query completeness/freshness depends on admin profile listeners; no direct live check |
| User management/approval/roles | IMPLEMENTED | admin user list/detail/app provider/Firebase service | `users/{uid}` | Deleting profile does not delete Auth user; action coverage/security deployment needs verification |
| Admin access control for private location/contact | PARTIAL | rules and post store | `posts/{id}/private/details` | Admin reads allowed; sensitive visibility and deployed rules not verified |
| Activity logs | PARTIAL | app provider/Firebase service/admin activity | `activityLogs/{id}` | `_log` is unawaited; load is one-time; log completeness not guaranteed |
| Admin profile/settings | PARTIAL | admin profile/settings/app provider | `users/{uid}`, `appConfig/systemSettings` | Settings `set` replaces whole document; defaults are in memory until configured |
| Configurable materials/status labels/reasons | PARTIAL | app provider/admin settings | `appConfig/systemSettings` for categories/units/reasons | Status labels are not separately configured |
| View collection records | NOT YET IMPLEMENTED | no dedicated collection-record screen/model | No separate path | Only posts are shown |
| Web hosting | IMPLEMENTED (configured) | `firebase.json`, `web/` | Firebase Hosting configured to `build/web` | Hosting deployment not verified |
| User profile view/edit | PARTIAL | profile/edit screens, Firebase service | `users/{uid}` and profile Storage | Fields and profile uploads need manual validation |
| Search/filtering | PARTIAL | provider/dashboard screens | Mostly local in-memory lists | Not all request criteria server-backed |
| Reports/summaries | PARTIAL | admin dashboard/reports | Firestore user records, `reports` | Live counts/report queries not independently verified |
| Logout confirmation | PARTIAL | household/provider/admin dashboards, logout page | Firebase Auth sign-out | Confirmation dialogs exist in primary dashboards; no success confirmation after logout |
| Password reset/change | PARTIAL | login page/Firebase service | Firebase Auth reset email | Reset exists; authenticated password-change flow not found |

## A3. Root causes and findings

1. **Field/collection contract mismatches:** Offers are written to
   `posts/{postId}/offers/{offerId}` with `providerUid`, `amount`, `sentAt`,
   `collectorUsername`; no writer persists the required `householdId`,
   `offererId`, `offererRole`, `price`, and `createdAt` contract. The reader
   `_offerFromMap` parses the legacy names. New chat messages store
   `fromUid`/`toUid`, while visible lists use usernames; notification reads are
   keyed by `toUid`. Role serialization is `junkShop` (enum name), not
   `junk_shop`. See `lib/providers/post_store.dart` `_saveOffer`,
   `_offerFromMap`, `_watchOffers`, and `lib/models/user_model.dart`.
2. **Document IDs:** Current post creation calls `newId('post')`, which yields
   `post-{microseconds}-{counter}`; `_savePost` writes to
   `.collection('posts').doc(post.id)`, and listeners use `doc.id`, so the post
   document itself is not double-prefixed. The provider-notification builder
   instead prepends `post-` to an already `post-*` post ID, producing a
   `post-post-*` notification document ID. General notification IDs use
   `newId('notification')`. Readers use `doc.id`; no reader reconstructs the
   notification ID. Existing `post-post-*` documents must be preserved; only
   new writes should use a corrected `notification-*` ID.
3. **Overwrites:** `saveSystemSettings` uses `.set()` without merge and can
   replace unknown fields at `appConfig/systemSettings`. User profile creation
   intentionally uses a full `set`; later profile writes generally merge.
   Offer/message writes use `set` without merge at generated IDs. There is no
   evidence that this explains missing offer records, but writes to reused IDs
   can overwrite.
4. **Read/rewrite arrays:** No Firestore `arrayUnion/arrayRemove` use found.
   Offers/messages use subcollections; UI holds lists in memory. Config lists
   are replaced as a complete settings document on admin save.
5. **Filters/current-user IDs:** Current open-post query filters
   `status=posted,schemaVersion=2`; own/accepted queries filter by UID.
   Notifications filter `toUid`; offer reader filters `providerUid` for
   non-household views. Legacy role values or offer field changes make these
   readers miss records. Username-based local collection history can omit
   posts if provider username changed.
6. **Composite index:** Existing multi-filter queries include open posts
   (`status`, `schemaVersion`), approved providers (`role`, `status`), retry
   posts (`householdUid`, `status`, `schemaVersion`), unread messages
   (`toUid`, `read`), and username lookups. No `firestore.indexes.json` exists.
   Query errors in `loadForCurrentUser`, `_notifyAllProviders`, and retry paths
   are swallowed by broad catches; listener subscriptions omit `onError`.
7. **One-time reads:** Admin activity, user directory, provider directory,
   ratings, and reports are loaded with `.get()`. Posts/offers/messages/
   notifications use snapshot listeners. Settings initially `.get()` and
   subsequently `.snapshots()`. Delays in post/notification delivery are not
   explained by these listeners alone; the awaited/unawaited write/error paths
   and server rules/index/deployment need verification.
8. **Auth timing/persistence:** Startup calls `restoreFirebaseSession()`,
   which checks `FirebaseAuth.currentUser` immediately instead of waiting for
   `authStateChanges()`. On web refresh, a temporarily null `currentUser`
   routes to login. No `FirebaseAuth.setPersistence()` call exists. Startup
   does show a loading screen while its direct current-user check runs.
9. **Streams/lifecycle:** `PostStore` owns and cancels most snapshot
   subscriptions in `_stopRealtimeListeners`/`dispose`, but Stream `.listen`
   calls do not provide `onError`. User/settings streams are managed by
   `AppProvider`; `PostStore.loadForCurrentUser` stops old listeners before
   attaching new ones. Erroring streams can leave stale UI state.
10. **Await/error handling:** `sendMessage`, `sendDirectMessage`, `cancelPost`,
    `completeCollection`, Suki operations, notification read updates, and
    activity logging launch Firestore calls without awaiting success. The
    UI can show success before the write completes. `respondOffer` saves the
    selected offer, then other offers, then the post in separate writes.
    Several data loaders catch and suppress errors.
11. **Logout/startup clearing:** `PostStore.loadForCurrentUser` clears only
    in-memory lists; `AppProvider.logout` clears local admin/feedback caches.
    No Firestore collection/document clearing operation on login/logout/startup
    was found. Firebase Storage token cleanup is attempted on sign-out.
12. **Duplicate submissions:** Post form has a `_submitting` guard and offer
    form does not show a guaranteed save lock. Message send controls and
    cancellation/completion controls lack confirmed write-pending guards.

## A4. Security and data management

`firestore.rules` and `storage.rules` exist in the repository and have a
catch-all deny in Firestore plus a catch-all deny in Storage. Neither file
contains `allow read, write: if true` or a test-mode expiry. This does not
prove that these files are deployed to production.

| Collection/path | Read | Write (checked-in rules) |
|---|---|---|
| `users/{uid}` | owner/admin; approved members can read approved provider profiles | owner creates pending household/provider profile; owner edits allowlisted fields; admin updates/deletes |
| `users/{uid}/devices/{id}` | owner/admin | owner writes own Android token; owner/admin deletes |
| `users/{uid}/ratings/{reviewerUid}` | approved member/admin | approved reviewer writes own rating for provider; admin deletes |
| legacy `user/{uid}` | admin | denied |
| `posts/{id}` | admin, owner/accepted provider, approved provider for open schema-v2 posts | household creates; owner/admin or accepted provider updates limited fields; owner/admin delete |
| `posts/{id}/private/details` | admin, owner, accepted provider | owner writes; admin/owner deletes |
| `posts/{id}/offers/{id}` | household, provider matching `providerUid`, admin | approved provider creates for open schema-v2 post; household changes status; admin |
| `conversations/{id}/messages/{id}` | admin or verified participants under direct/post checks | participants create; recipient changes read; admin |
| `directConversations/{id}` | members | member create/update; admin delete |
| `notifications/{id}` | `toUid` recipient | signed-in sender creates; recipient changes read; admin delete |
| `favorites/{id}` | owner/admin per `ownerUid` | owner/admin; rules use resource/request resource fields |
| `reports/{id}` | admin or reporter | approved member creates; admin moderates/deletes |
| `activityLogs/{id}` | admin | signed-in actor creates own; no update/delete |
| `appConfig/{id}` | approved member/admin | admin creates/updates system settings; admin deletes |
| unmatched Firestore paths | nobody | nobody |
| Storage profile/post files | any signed-in user can read | owner upload, max 5 MiB and image content type |
| Storage verification files | owner/admin read | owner upload max 5 MiB; content type/extension not validated |
| Storage message files | direct/post participants | participants upload image max 5 MiB |
| unmatched Storage paths | nobody | nobody |

| # | Security requirement | Status | Evidence / gap |
|---|---|---|---|
| 1 | Sign-in required for protected functions/information | PARTIAL | Firestore rules generally require signed-in/approved roles; some public-ish profile reads intended. Not all UI routes are enforcement boundaries; deployment unverified. |
| 2 | Appropriate identity verification | PARTIAL | Firebase Auth email/password and email verification; optional local biometric UI. Biometrics are not server-verifiable. |
| 3 | Access restricted by role/permission | PARTIAL | Rules check role/status for many paths; inconsistent checks for notifications, messaging, favorites, and some admin operations. |
| 4 | Users cannot access another user's account/private data | PARTIAL | Private post details and user profile have ownership checks; Storage profile/post reads allow any signed-in user; other flows need rule tests. |
| 5 | Credentials changed/reset securely | PARTIAL | Firebase password reset exists; no in-app authenticated password change. |
| 6 | Sensitive information hidden from unauthorized users | PARTIAL | Schema-v2 post separates private location/contact; legacy data may contain public sensitive fields until migrated/deployed rules. |
| 7 | Unauthorized/accidental modification protected | PARTIAL | Allowlisted fields and default deny exist; settings overwrite and some permissive admin/notification/favorites rules need tightening. |
| 8 | Role-appropriate information/functions | PARTIAL | Dashboards route by role; rules plus UI roles; not every data query/security path demonstrates least privilege. |
| 9 | Secure submission/storage/transmission | PARTIAL | Firebase SDK TLS, Storage rules/type limits on images; verification content type and client validation require review. |
| 10 | Secure logout/session end | PARTIAL | Firebase signOut and token removal exist; logout success acknowledgement absent; session cleanup tested only in code. |
| 11 | Important activities logged | PARTIAL | `activityLogs` writer exists but `_log` is unawaited and several actions may not log. |
| 12 | Admin review of suspicious activity | PARTIAL | Admin activity UI/log collection exists; logs are not complete, and suspicious detection is not implemented. |
| 13 | Input validation and upload checks | PARTIAL | UI validators and some rules limits exist; offer/message/profile/report validation and server-side file constraints are incomplete. |
| 14 | Known weakness maintenance | PARTIAL | Dependencies declared and lockfile present; no evidence here of routine vulnerability review; client Firebase config is not a private key. |
| 15 | Safe error messages | PARTIAL | Many user-friendly messages, but errors are interpolated into messages/logs and some auth errors expose SDK detail. |
| 16 | Regular backups | NOT YET IMPLEMENTED | No scheduled Firestore export/backup configuration found. |
| 17 | Data restoration | NOT YET IMPLEMENTED | No restore procedure or verified backup evidence found. |
| 18 | Suspected incident reporting | PARTIAL | User reports target user misconduct; no security incident reporting workflow identified. |
| 19 | Security/privacy notice | PARTIAL | App has confirmation/consent UI and deployment docs; no evidence of an in-app complete privacy/security policy. |
| 20 | Role changes/deactivation revoke access | PARTIAL | Rules check approved status on several reads/writes; admin updates profile status/role. Role/status checks are not universal; Auth session is not forcibly revoked on profile change. |

Input validation exists in select forms and rules, but validation is not
consistent across all writes. Duplicate prevention is partly client-side
(offer checks and a report pre-query) and vulnerable to concurrency. No
separate offer/collection/message/rating foreign-key integrity exists. Errors
are not handled on every read/write; UI success is sometimes shown before
Firestore confirms persistence.

## Data types missing, delayed, or not displaying

| Data | Root cause / code path | Affected paths / records |
|---|---|---|
| User-supplied live snapshot: no offers | App code writes offers to `posts/{postId}/offers/{offerId}`, but only if request rules and role/status permit it. The field contract currently differs from the requested offer contract. Existing database snapshot has no offers collection reported; no recovery claim is possible. | `posts/{id}/offers/{id}`; existing `posts` remain untouched |
| User-supplied live snapshot: no collection records | Status and cancellation are fields on the post; no separate collection writer/model exists. | No separate collection/transaction path |
| Messages/attachments | Message code paths exist but text/direct sends are unawaited. Direct messages also silently return if username cannot resolve; post messages can carry null recipient UID. Failures are not surfaced. | `conversations/{id}/messages/{id}`, `directConversations/{id}`, `messages/{id}/{messageId}.jpg` |
| Ratings/reports | Existing code writes these; live existence was not independently checked. Ratings live under user subcollections, not top-level `ratings`/`reviews`; reports use top-level `reports`. | `users/{providerUid}/ratings/{reviewerUid}`, `reports/{id}` |
| Locations | New post code stores exact data in `posts/{id}/private/details`; older post documents may hold the exact data in `posts/{id}`. Explicit copy-then-remove migration exists for legacy posts. | `posts/{id}`, `posts/{id}/private/details` |
| Admin settings/activity | Settings go to `appConfig/systemSettings`; logs to `activityLogs`, not among the three reported top-level collections. Activity calls are unawaited; rules in production unknown. | `appConfig`, `activityLogs` |
| Notifications delayed/missing | Snapshot read is realtime, but individual `_notify` and message flow writes are unawaited; provider fan-out uses a one-shot provider `.get()` and hides failures. | `notifications/{id}` |
| Post delay | `posts` are listened to using snapshots. Post creation awaits `_savePost`, but post UI/other operations include unawaited changes; listener errors are not surfaced; deployed rules/indexes cannot be confirmed. | `posts/{id}` |
| Refresh sends user to login | Restore checks `auth.currentUser` immediately and lacks Auth-state initialization wait/web persistence setting. | Auth session; no Firestore record |
| Doubled post prefix | Provider notification builder prepends `post-` to an already `post-*` post ID. Existing `post-post-*` notification IDs are not renamed; new writes should use a `notification-*` prefix. | Existing notification IDs preserved |

Data is only recoverable if still present in Firebase Auth, Firestore, Storage,
or device caches; access to those sources was not available. The only records
verified to exist are the user-supplied names `users`, `posts`, and
`notifications`. Offers, collection transactions, messages, attachments,
ratings/reviews, locations, activity logs, categories, and cancellation
reasons cannot be declared recovered or never saved based solely on a partial
top-level collection listing: some are subcollections, nested paths, or
`appConfig`. If there are no corresponding Firestore documents/Storage objects
or local copies, data that was never persisted cannot be reconstructed.

## Planned fixes

1. Await the initial Firebase Auth state on startup, configure web persistence,
   keep a loading state during profile restoration, and show logout success.
2. Preserve Firestore snapshot listeners and existing document IDs; surface
   listener/write errors and make notification/post IDs use one stable,
   non-reconstructed strategy. Do not rename `post-post-*` records.
3. Store offers with canonical relationship fields (`postId`, `householdId`,
   `offererId`, `offererRole`, `price`, `status`, `createdAt`) while retaining
   compatibility fields until readers/rules are updated.
4. Make offer acceptance one atomic batch: accepted/rejected offers, post
   status/selection, a shared collection record, and notifications to both
   participants.
5. Await collection state, cancellation, messaging, attachment, and notification
   writes before reporting success; prevent repeat submits while in flight.
6. Keep features without an existing working partial implementation out of
   scope; mark collections/transaction history (before a shared record is
   added), configured status labels, backups/restoration, and security incident
   handling as not implemented.
7. Tighten/extend Firestore and Storage rules and add indexes only for queries
   demonstrated by the changed code. Test rules in the emulator; do not deploy
   production rules or modify existing database documents from this workspace.

## Target Firestore schema

The following is a target, not a claim that the records currently exist.

| Path | ID strategy | Required fields / relationships |
|---|---|---|
| `posts/{postId}/offers/{offerId}` | Random Firestore ID or stable generated `offer-*`; `postId` field equals containing post ID | `postId`, `householdId`, `offererId`, `offererRole`, `price`, `unit`, `message`, `status`, `createdAt`; compatibility aliases only during transition |
| `collections/{postId}` | Post ID as unique record key prevents duplicate collection per accepted post | `postId`, `offerId`, `householdId`, `providerId`, status, schedule, cancellation reason/by, `createdAt`, `updatedAt`, `completedAt` |
| `conversations/{conversationId}/messages/{messageId}` | Post ID for accepted-post chat; stable participant-derived ID for direct chat | `conversationId`, optional `postId`/`collectionId`, sender/recipient UIDs, text, attachment URL/path, read state, `createdAt` |
| `directConversations/{conversationId}` | Stable pair ID derived from sorted UIDs, not usernames | `memberUids` (exactly two), `memberUsernames`, optional collection/post reference, `updatedAt` |
| Firebase Storage `messages/{conversationId}/{messageId}/{fileName}` | Message ID scoped under conversation | Participant-only read/write; size and MIME constraints; message stores `attachmentPath` and download URL |
| `collections/{postId}/ratings/{reviewerUid}` | One reviewer per completed collection | `collectionId`, `postId`, `reviewerUid`, `revieweeUid`, role fields, stars/comment, `createdAt`; completed participant eligibility |
| `collections/{postId}/reviews/{reviewerUid}` | Same uniqueness key if narrative reviews are separate from ratings | `collectionId`, `reviewerUid`, `revieweeUid`, review text, `createdAt` |

## Open questions

1. Can an authorized operator provide a read-only export or Console evidence for
   all nested Firestore paths and Storage objects? The reported top-level list
   cannot establish whether subcollections/config data exist.
2. Is the reported live database the same project ID as checked-in
   `recyconnect-mobile-app`, and are the checked-in rules deployed?
3. Should a collection record be created only on offer acceptance (as planned)
   or only when pickup is scheduled/completed?
4. Which terminal statuses are valid for collectors versus junk shops, and
   should both be allowed to mark `collected`/`sold`?
5. Is direct messaging intended before a post/offer relationship, or only
   after accepted collection? Current rules and UI paths differ.
6. Should ratings/reviews be one combined record or separate records, and who
   may review (both sides, only the household, or both household/provider)?
7. What retention and backup schedule is required, and who is authorized to
   restore production data?
