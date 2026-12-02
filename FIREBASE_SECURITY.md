# RecyConnect Firebase security

This project uses Firebase Authentication and Cloud Firestore for the mobile
marketplace. Registration verification documents use Firebase Storage and must
be enabled in the Firebase Console before testing document uploads.

## Authentication

- Users sign in through Firebase Email/Password Authentication.
- Passwords are never stored in the Flutter app or Firestore.
- Registration sends an email-verification message.
- Password reset uses Firebase's password-reset email. If Gmail does not
  receive it, verify the Firebase Authentication email template, sender/domain
  configuration, and spam folder in the Firebase Console.
- Admin accounts must be created in Firebase Authentication and linked to a
  Firestore document with `role: "admin"` and `status: "approved"`.
- The old sample administrator credentials are no longer supported.

## Firestore access

- Users can read and edit only their own profile fields. Approved collector and
  junk-shop directory profiles are readable so households can notify every
  provider for every new post.
- Admin access is checked from the authenticated user's Firestore profile.
- New accounts cannot assign themselves the administrator role. The current
  create rule does not require `status: "pending"`, though, so it must be
  hardened before profile approval is treated as a security boundary.
- Households create their own posts. Accepted providers may also update a post
  under the current rule, but the rule does not restrict which fields they can
  change; add an affected-fields allowlist before relying on that authorization.
- The household owner UID is immutable after post creation, preventing a
  provider offer/status update from taking ownership of a post.
- Providers can create offers only for open posts.
- Offer creation is restricted to approved collector and junk-shop accounts;
  provider identity fields cannot be rewritten after creation.
- Messages are readable only by their participants.
- Notifications are readable only by their recipient.
- Recipients can change only a notification's `read` field; message, sender,
  recipient, and post identity are immutable.
- Direct conversation membership is stored in `directConversations`; only its
  two authenticated members can read it or its durable message records.
- The rules define reports as visible to the reporter and administrators, but
  the current report UI keeps records in app memory and does not write them to
  Firestore.
- The request-details UI masks the exact location until offer acceptance.
  However, a signed-in client can read the entire posted Firestore document,
  including exact coordinates and contact fields; this is not field-level
  protection and needs a data/rule design change.
- Activity log writes are append-only under the rules, but authenticated users
  can create records for their own UID; this is not a tamper-proof audit trail.
- Open posts, offers, notifications, and accepted-post messages are subscribed
  through Firestore snapshots for real-time updates. Firestore local
  persistence keeps previously synchronized data available during short
  connection outages.
- Stable notification IDs and reconnect retry logic prevent provider fan-out
  notifications from becoming temporary in-memory records. The household,
  collector, or junk shop can reopen the same accepted conversation after a
  refresh or on another device.

The active rules are in [firestore.rules](firestore.rules). Deploy rule changes
with:

```powershell
firebase deploy --project recyconnect-mobile-app --only firestore:rules
```

## Offline behavior and limitations

- Firestore data can be read from the local cache while offline and queued
  writes synchronize after reconnection, subject to Firebase limits.
- OpenStreetMap tiles remain available offline only for areas previously
  cached while online. New areas, routing, and live location require a
  connection.
- The app's in-app notifications are Firestore records. Device push
  notifications require a separate Firebase Cloud Messaging setup.
