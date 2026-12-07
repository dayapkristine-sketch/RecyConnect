# RecyConnect – Security checklist (PIT, items 1–20)

Version 1.2.6. "Met" means the code or rules do it today. "Met (limits)" and
"Partly" say plainly what is not covered; the same limits are listed again
under *Known limits* so they can be copied into the report.

| # | Requirement | How RecyConnect meets it | Status |
|---|---|---|---|
| 1 | Sign in before protected functions | Firebase Authentication; every Firestore and Storage rule requires `request.auth`. | Met |
| 2 | Verify identity | E-mail + password, e-mail verification, admin approval of ID/permit, optional biometric check on the device. | Met |
| 3 | Role-based access | Roles household / collector / junk shop / admin are checked in `firestore.rules` and `storage.rules` on the server. | Met |
| 4 | No access to other accounts | `users` is readable only by the owner and the admin; others use `publicProfiles`. | Met |
| 5 | Change / reset credentials | Change password (re-authentication) and "Forgot password" e-mail. Both screens use one password rule (8+ characters, a capital letter and a number). The reset form gives the same answer whether or not the e-mail is registered. | Met |
| 6 | Protect sensitive data | Exact pin, address and phone are in `posts/{id}/private` (owner, accepted provider, admin). ID documents are readable only by the owner and the admin. | Met (limits) |
| 7 | Protect against modification | Rules list the exact fields a user may change (`hasOnly` / `affectedKeys`); role and status can be changed only by the admin. | Met |
| 8 | Only needed information | Public profile holds username, photo, role and verified flag; posts show the barangay, not the exact pin. | Met |
| 9 | Secure submit / store / transmit | All Firebase traffic is HTTPS/TLS; values are validated and size-limited in the rules. | Met |
| 10 | Log out | Logout writes the sign-out log, signs out, clears listeners and local data. | Met |
| 11 | Record activities | Activity log records sign-in, sign-out, registration, approval, rejection, suspension, role change, deletion, ratings, reports and security events. The rules accept only known entry types, at most 500 characters, with a server timestamp. | Met (limits) |
| 12 | Review suspicious activity | Admin reviews the activity log, failed-sign-in counts, user reports and security incident reports. Sign-in lockout after 5 wrong passwords. | Partly |
| 13 | Safeguards against threats | Lockout, rules validation (field whitelists, sizes), upload type and size limits (Storage rules and a content-type allow-list for the Firestore `media` fallback), and App Check code (`app_check_service.dart`). | Met (limits) |
| 14 | Updates and maintenance | `.github/dependabot.yml` (weekly, pub and `functions/`), monthly routine below, `flutter test`. | Partly |
| 15 | Safe messages | `friendlyError()` is used for every message shown to the user. Technical details go to the debug log only, including the release-mode error screen. | Met |
| 16 | Regular backup | Admin "Backup" saves one JSON file with users, public profiles, posts (private details, offers), collections, chat messages, notifications, favourites, photos and documents, reports, security reports, settings and activity logs. Schedule: every Friday and before each release. | Partly |
| 17 | Restore | Admin "Restore" merges the file back (version 1 and 2 files). Activity logs are never rewritten. | Partly |
| 18 | Report an incident | "Report a security problem" in Privacy & security; the admin resolves it with a note. | Met |
| 19 | Security and privacy rules | The Privacy Notice must be accepted at registration (it includes keeping the password private); the Privacy & security page lists user duties. | Met |
| 20 | Remove / adjust access | Admin can change a role, suspend or delete an account. The rules re-check role and status on every request, so changes work at once. Deleting an account removes its profile, documents, offers, notifications, favourites, push tokens, ratings, reports and the contact details of its posts. | Met (limits) |

## What changed in 1.2.6

* Sign-in and sign-out are now written to the activity log (sign-out was lost before because the log was written after the user had signed out).
* Every user-visible error goes through `friendlyError()`; the release error screen no longer prints technical text; the "Forgot password" form no longer reveals which e-mails are registered.
* One password rule for registration and change password.
* Backup version 2 covers photos/documents, public profiles, messages, notifications and favourites; restore accepts them.
* Delete account removes uploaded documents, offers, notifications, favourites, push tokens and post contact details (new admin rules for offers, notifications, favourites and direct conversations).
* Activity-log entries are limited by the rules (known type, 500 characters, server time).
* The `media` fallback accepts only image, PDF and Word content types.
* App Check code added (needs the Console steps below).
* Dependabot now checks `functions/`.

## Deploy checklist

1. Copy the files over the project (same paths), then `flutter pub get`.
2. `flutter analyze` and `flutter test`.
3. `firebase deploy --only firestore:rules` (compatible with 1.2.5 apps).
4. Build the release APK and check the build label shows `Build 1.2.6`.
5. Turn on App Check (below).

## Maintenance routine (item 14)

Run once a month, and before every release:

```powershell
flutter pub outdated
flutter pub upgrade
flutter analyze
flutter test
```

Then publish the latest `firestore.rules` and rebuild the APK.

## Turn on App Check (item 13, console steps)

1. Firebase Console → Build → App Check → Get started.
2. Register the Android app with **Play Integrity** (production) or the **Debug provider** (testing; add the debug token printed in the log).
3. Under *APIs*, watch the metrics for Cloud Firestore for a few days, then enforce.

Play Integrity expects the app to come from Google Play. If the APK is handed out directly, keep App Check in *monitoring* mode (do not enforce) or testers will be locked out.

## Test evidence to record for the report

| Test | Expected result |
|---|---|
| Sign in, then open the admin activity log | A "signed in" entry appears |
| Log out, sign in as admin | A "logged out" entry appears |
| Wrong password 5 times | Locked for 15 minutes on that device |
| Cause an error (airplane mode, open a file) | Only a short sentence is shown |
| Change password to `abcdefgh1` | Refused (no capital letter) |
| Backup, delete a test post, restore | The post and its messages come back |
| Delete a test account | Its documents and open posts are gone; it cannot sign in |
| Try to read another user's `users/{uid}` (rules emulator) | Denied |

## Known limits (state them honestly in the report)

* The sign-in lockout is stored on the phone. Clearing app data or using another phone resets it. Firebase Authentication also throttles repeated attempts on its servers. Failed attempts are written to the activity log only after the next successful sign-in, so an attack on an account nobody signs into is not visible to the admin. Fixing this needs a Cloud Function (Blaze plan).
* An approved user can still write activity-log entries for their own account, so the log is protected against editing and deleting but not against false entries from that user.
* Backups are made by the admin by hand; there is no automatic schedule on the Spark plan. The backup file contains personal data and ID documents and is not encrypted: keep it private. A full backup reads every record and counts toward the free daily limit.
* Login accounts (e-mail and password) are not part of the backup. A deleted account's login e-mail must be removed by hand in Firebase Console → Authentication.
* Finished pickups and chat messages of a deleted account are kept so the other person keeps their history.
* Photos and documents are stored in Firestore (Spark plan), protected by rules but not encrypted again by the app.
* Push notifications need the Blaze plan to deploy the Cloud Function.
* Dependabot works only when the project is on GitHub.
