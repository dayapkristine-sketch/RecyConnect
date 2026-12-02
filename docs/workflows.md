# User workflows

## Account registration and approval

1. The registration screen validates form input, username/email/password,
   role, contact fields, and required files.
2. Users select the front and back of a valid ID; junk-shop accounts also
   select a business permit. Each file must be at most 5 MiB and use JPG,
   JPEG, PNG, PDF, DOC, or DOCX.
3. `FirebaseService.registerUser` creates the Firebase Auth email/password
   account and sends a verification email.
4. It writes a `users/{uid}` profile with `status: pending`, uploads each file
   to `users/{uid}/verification/`, then saves names, paths, URLs, sizes, and
   `documentsSubmitted: true`.
5. The user must verify email and wait for an administrator to approve the
   profile before using the protected app flow. The current registration
   service signs out at the end.
6. The admin screen can load pending profiles and view file references while
   allowed by Firebase Storage rules. Admin approve/reject/suspend/reactivate
   actions write status fields to the profile.

The registration form's upload help text contains a stale statement that
documents are not uploaded; the current registration service does upload them.
Check Firebase Storage initialization and deployed rules before a live test.

## Login, session restoration, and logout

1. Login accepts an email and password and authenticates with Firebase Auth.
   The account's `users/{uid}` profile is loaded and `lastActive` is updated.
2. The app rejects pending, rejected, or suspended profiles. It also checks
   Firebase Auth's current `emailVerified` value.
   The forgot-password form calls Firebase Auth's password-reset email flow.
3. Successful login loads `PostStore` data and presents the device biometric
   verification page. The UI offers password continuation if biometrics
   cannot be used; biometric authentication is not a replacement for Firebase
   Auth.
4. The user's role routes to the administrator, household, or shared provider
   dashboard. The provider dashboard chooses the collector/junk-shop view.
5. On app/browser refresh, `_SessionGate` restores the Auth session and
   Firestore profile and routes directly to the role dashboard. It does not
   run the login-page biometric step again. The admin activity tab has its own
   biometric gate.
6. Logout signs out of Firebase and clears current in-memory app state.

## Household creates a pickup post

1. The household chooses recyclable material, quantity/unit, pickup address,
   schedule, optional note/photo, and flags such as high-value or price
   requested. Location may be selected on the map.
2. `PostStore.addPost` assigns the authenticated user's UID as `householdUid`
   and writes the post to `posts/{postId}`. A photo is uploaded to Storage and
   the URL is included in the post document.
3. Provider dashboards listen to open (`status == posted`) posts. The app also
   attempts to create a Firestore notification for each approved collector and
   junk-shop profile. Failed fan-out is caught and may be retried on a later
   authenticated session.
4. A provider opens request details. The UI displays an approximate pin until
   acceptance; see the important Firestore data disclosure noted in the
   [security guide](security-deployment-testing.md).

## Provider sends and household responds to an offer

1. An approved collector or junk shop opens an open post and submits an amount,
   unit, and optional message.
2. The offer is written under `posts/{postId}/offers/{offerId}` and the
   household is notified.
3. The household accepts or declines. Accepting marks that offer accepted,
   marks other still-pending offers declined, updates the post to
   `accepted`, records the accepted offer/provider, and notifies the provider.
4. The household and accepted provider can open the post conversation.
   Completion can set the post status to `collected` or `sold`; cancellation
   sets `cancelled` and records the reason/actor.

## Messaging

### Accepted-post chat

The post chat is available after offer acceptance. `PostStore` writes text
messages to `conversations/{postId}/messages/{messageId}`. Photo messages are
uploaded to `messages/{postId}/{messageId}.jpg`. Listeners query messages sent
to/from the current UID; recipients can mark messages as read. Chat activity
also creates in-app notifications.

### Direct chat

Direct conversations use a deterministic ID formed by sorting the two
usernames and joining them with `__`. The app writes `memberUids` and
`memberUsernames` to `directConversations/{id}`, then stores messages in
`conversations/{id}/messages/{messageId}`. Direct text and photo messages are
implemented in `DirectChatPage` and `PostStore`; Firebase rules require
conversation membership.

## Notifications

The app listens to `notifications` where `toUid` matches the signed-in UID.
Opening a notification marks it read and navigates to its post chat or the
communication page. Users may mark all notifications read. These records are
in-app only; there is no checked-in FCM setup for operating-system push alerts.

## Suki / regular contacts

The saved-contact screen adds/removes entries in `favorites` and can notify a
linked user when one is associated. Contact data is stored per owner UID.

## Profile and feedback

- Users edit their name, phone, and address in the profile screen. The app
  saves these fields to `users/{uid}`. An optional image is uploaded to
  `users/{uid}/profile/profile_image`; the profile stores its download URL.
- On login or session restore, household accounts load approved collectors
  and junk shops from Firestore. The directory uses persisted ratings to show
  provider averages and review counts.
- An approved member can submit a 1-5 star rating and an optional comment of
  up to 200 characters. The record is stored at
  `users/{providerUid}/ratings/{reviewerUid}`, so the same reviewer updates
  their prior rating instead of creating another.
- Users can submit a report about an approved provider with a reason and up
  to 300 characters of details. The report is stored in `reports` and is
  readable by its reporter and administrators. Administrators can resolve or
  dismiss it with an optional note; those moderation changes are persisted.

## Administrator workflow

- An administrator account must exist in Firebase Auth and have a matching
  `users/{uid}` profile with `role: admin` and an approved status.
- The dashboard loads profiles from `users`; it also reads legacy `user`
  documents for migration compatibility. Admin updates are written to the
  canonical `users` collection.
- Available account actions include approval, rejection with optional reason,
  suspension, reactivation, role change, temporary app-state lock clearing,
  and profile deletion.
- Actions that call `AppProvider._log` attempt to append activity records to
  `activityLogs` while a Firebase user is signed in. Registration and Firebase
  login are not guaranteed to appear as durable events. The activity view
  requires device biometric unlock.
- Reports and ratings are loaded from Firestore. Admin actions to resolve or
  dismiss reports and remove ratings update Firestore; a report can include an
  optional moderation note.
- Material lists and cancellation reasons are configurable in current app
  state, not a shared Firebase configuration record.

## Compact data-flow example

This is representative of the `PostStore` shape; actual writes also include
timestamps and optional fields:

```dart
await FirebaseService.db.collection('posts').doc(post.id).set({
  'householdUid': FirebaseAuth.instance.currentUser!.uid,
  'material': post.material,
  'quantity': post.quantity,
  'unit': post.unit,
  'latitude': post.location.latitude,
  'longitude': post.location.longitude,
  'status': post.status.name,
});
```

The security rules, not this UI code, are the final authorization boundary.
Always test changes to rules separately from widget-level tests.
