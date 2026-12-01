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
- New accounts cannot assign themselves the administrator role.
- Only household owners can create or cancel posts and accept offers.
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
- Reports are visible to the reporter and administrators.
- Exact pickup details are protected until an offer is accepted.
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
