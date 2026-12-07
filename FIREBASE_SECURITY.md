# RecyConnect Firebase security

RecyConnect uses Firebase Authentication, Cloud Firestore and (on the Blaze
plan) Firebase Storage. This file describes the checked-in
[firestore.rules](firestore.rules) and [storage.rules](storage.rules). The PIT
checklist is in [SECURITY.md](SECURITY.md).

## Authentication

- Users sign in with Firebase Email/Password. Passwords are never stored in
  the app or in Firestore.
- Registration sends an e-mail verification. The admin approves each account
  after checking the documents.
- Password reset uses Firebase's reset e-mail; the form answers the same way
  whether or not the address is registered.
- The first admin is created in the Firebase Console: set the user's
  `users/{uid}` document to `role: "admin"` and `status: "approved"`.
- Every rule re-reads the caller's `users` document, so approval, suspension
  and role changes apply immediately.

## Firestore access

| Data | Who can read | Who can change |
|---|---|---|
| `users/{uid}` (name, e-mail, phone, address, documents) | Owner, admin | Owner (listed fields only), admin. Role, status and verification flags are admin-controlled. |
| `publicProfiles/{uid}` | Approved members | Owner (cannot change username or role, cannot self-verify), admin |
| `posts/{id}` (public part: materials, barangay, status) | Owner, accepted provider, approved providers while the post is open, admin | Owner (listed fields); accepted provider (status fields only) |
| `posts/{id}/private/details` (pin, address, phone) | Owner, accepted provider, admin | Owner |
| `posts/{id}/offers/{id}` | Post owner, the offering provider, admin | Provider creates once; owner changes `status` only; only the admin deletes |
| `collections/{id}` (accepted jobs) | The two parties, admin | The two parties (status fields only) |
| `conversations/{id}/messages`, `directConversations` | Participants, admin | Sender creates; recipient marks read |
| `notifications` | Recipient, admin | Recipient (`read` only) |
| `users/{uid}/ratings/{rater}` | Approved members | Only after a finished pickup between the two accounts |
| `reports`, `securityReports` | Reporter, admin | Reporter creates; admin resolves |
| `activityLogs` | Admin | Approved members append entries for their own UID (known type, 500 characters, server time); nobody edits or deletes |
| `media` (photos, documents when Storage is not available) | Owner, admin; public photos for approved members | Owner (image, PDF or Word content types, under 1 MB) |
| `appConfig/systemSettings` | Approved members | Admin |

The admin can also write back backed-up collections (restore). Activity logs
are not on that list, so the audit trail cannot be rewritten.

Test every rule change in the emulator first, then deploy:

```powershell
firebase deploy --project recyconnect-mobile-app --only firestore:rules
```

## Storage rules

Profile photos, post photos, verification documents and chat photos are
limited to 5 MB and to image, PDF or Word types, and are readable only by the
people who need them. Everything else is denied.

## Limits

- Activity-log entries come from the app: an approved user could write a
  false entry for their own account, so the log is protected against editing
  and deleting but is not a tamper-proof audit trail.
- Lockout after failed sign-ins is kept on the device; see SECURITY.md.
- Offline: Firestore serves cached data and syncs queued writes later. Map
  tiles are available offline only for areas cached while online.
- In-app notifications are Firestore records; phone push notifications need
  the Blaze plan and the Cloud Functions.
