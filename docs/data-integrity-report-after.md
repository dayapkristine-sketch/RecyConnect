# Data Integrity Report — After

## Scope

This report records source and emulator verification completed in this
workspace. It does not claim that production Firebase records were queried,
copied, migrated, or deployed. No live Firestore or Storage data was changed.
The code changes add/extend durable Firestore paths, but no existing document
was renamed or deleted.

The admin interface is part of the Flutter project, not a separate codebase.
The project has Android, iOS, and web targets, plus existing Windows/macOS
configuration.

## What changed

### Authentication and logout

- [lib/main.dart](/c:/FlutterProjects/claude_recyconnect/mobile_app_recyconnect/application_recyconnect/lib/main.dart)
  now waits for Firebase initialization, enables web `Persistence.LOCAL`, and
  keeps startup state through a loading screen.
- [lib/providers/app_provider.dart](/c:/FlutterProjects/claude_recyconnect/mobile_app_recyconnect/application_recyconnect/lib/providers/app_provider.dart)
  waits for `FirebaseAuth.authStateChanges()` before restoring the profile.
- [lib/screens/auth/logout_loading_page.dart](/c:/FlutterProjects/claude_recyconnect/mobile_app_recyconnect/application_recyconnect/lib/screens/auth/logout_loading_page.dart)
  confirms successful Firebase sign-out and shows a success message on the
  login page.
- [lib/services/firebase_service.dart](/c:/FlutterProjects/claude_recyconnect/mobile_app_recyconnect/application_recyconnect/lib/services/firebase_service.dart)
  and [lib/models/user_model.dart](/c:/FlutterProjects/claude_recyconnect/mobile_app_recyconnect/application_recyconnect/lib/models/user_model.dart)
  now restore `lastActive` from Firestore for real inactive-account counts.

### Posts and notifications

- [lib/providers/post_store.dart](/c:/FlutterProjects/claude_recyconnect/mobile_app_recyconnect/application_recyconnect/lib/providers/post_store.dart)
  remains on real-time `snapshots()` for posts, offers, notifications, and
  accepted/direct conversations.
- New post writes use `FieldValue.serverTimestamp()` for `createdAt` and
  `updatedAt`. Post/private-detail writes remain merged and do not delete
  existing data.
- Provider notification fan-out is awaited and now uses
  `notifications/notification-{postId}-provider-{uid}` instead of prepending
  `post-` to an already prefixed post ID.
- Notification writes use merge semantics and stable IDs. Existing
  `post-post-*` notification IDs are never renamed or deleted.
- Post and offer snapshot/listener failures are logged rather than silently
  leaving stale realtime listeners undocumented.

### Offers and collections

- Offers now persist canonical fields together with compatibility fields:
  `postId`, `householdId`, `offererId`, `offererRole`, `price`, `createdAt`,
  plus `providerUid`, `amount`, `sentAt`, and existing UI fields.
- Offer acceptance is a Firestore batch:
  - the accepted offer becomes `accepted`;
  - all other pending offers become `declined`;
  - the post becomes `accepted`;
  - `collections/{postId}` is created as a shared collection record;
  - household/provider notifications are batch-created.
- [lib/screens/dashboards/household_dashboard.dart](/c:/FlutterProjects/claude_recyconnect/mobile_app_recyconnect/application_recyconnect/lib/screens/dashboards/household_dashboard.dart)
  disables repeated offer actions while the batch is running and reports the
  confirmed success/failure.
- [lib/screens/shared/request_details_page.dart](/c:/FlutterProjects/claude_recyconnect/mobile_app_recyconnect/application_recyconnect/lib/screens/shared/request_details_page.dart)
  disables the offer submit button while saving.

### Collection lifecycle

- `PostStore.cancelPost` now awaits a batch update of the post and
  `collections/{postId}`, stores the cancellation reason and actor, and sends a
  notification to the other participant.
- `PostStore.completeCollection` now awaits a batch update of the post and
  collection record for `collected` or `sold`, stores `completedAt`, and
  sends a household notification.
- Household cancellation and provider completion/cancellation screens now
  show confirmed write results and disable duplicate submissions while saving.

### Messaging and attachments

- Text post/direct messages and direct/post photo messages are awaited before
  adding them to the UI cache and before reporting success.
- Chat send controls display a loading indicator and prevent duplicate submits.
- Messages use server timestamps and merge semantics.
- Direct conversations remain keyed by sorted usernames for compatibility,
  with member UIDs based on the authenticated users.
- [storage.rules](C:/FlutterProjects/claude_recyconnect/mobile_app_recyconnect/application_recyconnect/storage.rules)
  now denies unmatched paths and limits profile/post/message uploads to image
  types and 5 MiB. Verification uploads are owner/admin protected and limited.

### Rules, indexes, and configuration

- [firestore.rules](C:/FlutterProjects/claude_recyconnect/mobile_app_recyconnect/application_recyconnect/firestore.rules)
  now explicitly covers offers and `collections/{postId}` and checks approved
  account status more consistently.
- [storage.rules](C:/FlutterProjects/claude_recyconnect/mobile_app_recyconnect/application_recyconnect/storage.rules)
  replaces the earlier permissive/signed-in profile and post read behavior
  with approved-role checks for protected data.
- [firestore.indexes.json](C:/FlutterProjects/claude_recyconnect/mobile_app_recyconnect/application_recyconnect/firestore.indexes.json)
  declares only the demonstrated post retry/open query indexes.
- [firebase.json](C:/FlutterProjects/claude_recyconnect/mobile_app_recyconnect/application_recyconnect/firebase.json)
  now connects the Firestore index file.

### Rules tests

- [rules_tests/firestore-rules.test.js](C:/FlutterProjects/claude_recyconnect/mobile_app_recyconnect/application_recyconnect/rules_tests/firestore-rules.test.js)
  was expanded to cover offer/collection relationship acceptance.

## Root causes fixed

| Problem | Actual code-rooted cause | Fix |
|---|---|---|
| Refresh to login | Startup read `FirebaseAuth.currentUser` directly; no auth-state restore wait or web persistence setting | Wait for `authStateChanges()` and set web persistence |
| Missing logout confirmation | Sign-out page navigated directly to login with no success message | Sign-out awaits cleanup, then LoginPage receives success message |
| Notification/post delay | Several writer flows changed UI state or navigation before Firestore confirmation; notification fan-out was unawaited or swallowed | Await writes, return friendly success/failure, and keep realtime listeners |
| Notification ID mismatch | Provider notification used `post-$postId-provider-$uid`, double-prefixing IDs beginning with `post-` | New IDs use `notification-$postId-provider-$uid`; existing IDs preserved |
| Missing offer fields | Reader/writer contract used `amount/providerUid/sentAt/collectorUsername` only | Writer also stores `postId`, `householdId`, `offererId`, `offererRole`, `price`, `createdAt` |
| Offer acceptance partial writes | Separate offer, post, and notification writes could partially succeed | Single batch for accepted/rejected offers, post status, collection record, and notifications |
| Cancellation/completion unconfirmed | UI called void/unawaited methods and immediately reported success | Async batch methods await confirmation and return user-safe errors |
| Message success before persistence | Text/direct message sends inserted local state and launched Firestore writes without awaiting | Async send methods await writes/notifications and loading controls prevent duplicates |
| Admin inactive count | `AppUser.lastActive` was initialized to now in local constructors instead of Firestore value | Restore `lastActive` from `users/{uid}`; `isInactive` now reflects loaded data |

## Existing data preservation and migration

- No migration or cleanup ran against live Firestore.
- No existing post, offer, notification, collection, user, message, rating,
  report, or Storage object was copied from, deleted, overwritten, or renamed
  as a live migration.
- Legacy `post-post-*` notification/document IDs remain untouched.
- Existing posts remain in place. Legacy privacy migration is still explicit:
  it copies private fields to `posts/{postId}/private/details`, then copies
  the privacy fields into the public document update. It does not delete the
  legacy source document, and existing offers/history remain in place.
- Existing posts/offers that omit the new canonical offer fields remain
  readable through compatibility parsing of `amount` and `providerUid`.
- No existing data that was never saved can be recovered. A top-level collection
  absence does not prove subcollections never existed, but this workspace had
  no read-only export or live database access to recover or verify them.

## Test results

| Test | Result |
|---|---|
| `flutter analyze` | Passed — no issues |
| `flutter test` | Passed — 4 widget/unit tests |
| `firebase emulators:exec --only firestore --project demo-recyconnect "npm --prefix rules_tests test"` | Passed — 6/6 emulator rules tests |
| Firebase JSON/`firestore.indexes.json` syntax | Passed |
| Live Firestore project data read/query | Not run |
| Firestore/Storage/Functions production deployment | Not run |
| Two-account browser/mobile persistence testing | Needs manual testing |
| Refresh/restart/logout/login cross-device realtime test | Needs manual testing |
| Live Firebase Storage upload test | Needs manual testing |

## Manual test steps

1. Start the web app and sign in with an approved household account.
2. Refresh the browser. Verify the app restores the household dashboard instead
   of the login page.
3. Restart the app and verify session restoration again.
4. Sign out. Confirm the success SnackBar appears before/at login.
5. Log in with the household account, then a collector or junk-shop account
   from another browser/device.
6. Create a post from the household account. Verify the collector sees it
   without a refresh.
7. Send an offer from the provider. Verify the household sees the offer
   in realtime.
8. Accept the offer. Verify both accounts see accepted status and
   `collections/{postId}`, plus a chat.
9. Send text and image chat from each account. Verify both see it after
   navigation/restart and Storage download URLs persist.
10. Cancel or complete from the authorized account. Verify both sides see the
    updated status, reason, history, and notification without refresh.
11. Log out and back in. Verify data is not cleared and listeners restart.
12. Test the same flow on Android and web or laptop accounts. Verify approved
    status and role remain consistent.

## Updated feature status

| Area | Status | Evidence |
|---|---|---|
| Auth refresh/session restore | PARTIAL | Code fixed; live cross-device manual testing remains |
| Logout confirmation | IMPLEMENTED | Awaited sign-out and LoginPage success message |
| Posts | IMPLEMENTED | Realtime post listeners and awaited writes exist |
| Notifications | PARTIAL | Realtime records/fan-out fixed; live FCM deployment remains external |
| Offers | IMPLEMENTED | Canonical/compatibility fields and realtime subcollection stream |
| Acceptance + collection record | IMPLEMENTED | Atomic batch and collection record in source |
| Collection status/history | PARTIAL | Post and collection records update; live two-party test needed |
| Messaging and attachments | PARTIAL | Storage and realtime chat code exist; live Storage/rules/manual chat test needed |
| Ratings/reviews | PARTIAL | Stable user-subcollection documents and duplicate document ID exist, but no completed-collection eligibility link |
| Admin counts | PARTIAL | Counts derive from loaded Firestore users/reports; live admin dataset must be tested |
| Security rules | PARTIAL | Deny-default emulator-tested rules exist but not deployed or verified in production |

## Updated security requirement status

| # | Requirement | Status |
|---|---|---|
| 1 | Sign-in before protected functions | PARTIAL |
| 2 | Appropriate identity verification | PARTIAL |
| 3 | Access restricted by role/permission | PARTIAL |
| 4 | No access to another user's private data | PARTIAL |
| 5 | Credentials changed/reset securely | PARTIAL |
| 6 | Sensitive information hidden | PARTIAL |
| 7 | Unauthorized/accidental modification protection | PARTIAL |
| 8 | Role-appropriate UI/functions | PARTIAL |
| 9 | Secure submission/storage/transmission | PARTIAL |
| 10 | Secure logout/session end | PARTIAL |
| 11 | Important activities logged | PARTIAL |
| 12 | Suspicious activity review | PARTIAL |
| 13 | Input validation/upload checks | PARTIAL |
| 14 | Known weakness maintenance | PARTIAL |
| 15 | Safe error messages | PARTIAL |
| 16 | Regular backups | NOT YET IMPLEMENTED |
| 17 | Restoration procedure | NOT YET IMPLEMENTED |
| 18 | Security incident reporting | NOT YET IMPLEMENTED |
| 19 | Security/privacy notice | PARTIAL |
| 20 | Role/deactivation access adjustment | PARTIAL |

## Remaining NOT YET IMPLEMENTED items

1. Live, verified production Firestore/Storage rule deployment.
2. Scheduled Firestore backups and a tested restore procedure.
3. A dedicated security-incident reporting channel.
4. Complete in-app security/privacy policy.
5. Server-enforced custom account lockout after failed attempts.
6. Configurable status-label administration (only material categories, units,
   and cancellation reasons are configurable).
7. Complete collection-transaction-rating eligibility and duplicate protection
   against old records and concurrent submissions.
8. Server-side request filtering/distance queries and composite indexes for
   every future filter combination.
9. Admin suspicious-activity detection beyond open reports and status records.
10. Auth-level user disable/delete synchronization for suspended/deactivated
    accounts; the rules/UI currently operate mainly through the Firestore
    profile status.
