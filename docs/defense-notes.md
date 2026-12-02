# System defense notes

## A simple one-minute explanation

> RecyConnect is a Flutter application that coordinates recycling pickup
> between households and local collectors or junk shops. A household publishes
> a recyclable-material request. Approved providers can browse the request and
> submit an offer. The household can accept an offer, after which the two
> parties can coordinate using in-app messaging. Firebase Authentication
> handles accounts, Firestore stores the main marketplace records, and
> Firebase Storage holds uploaded documents and photos. Administrators review
> account registration and manage account status. Some screens—especially
> reports, ratings, and profile editing—are currently local-only and are
> identified as future completion work rather than cross-device features.

## Suggested demo sequence

1. Explain the four roles and the pending/approved account gate.
2. Show household registration fields and test-document validation.
3. As the admin, show the user list and approval/status actions.
4. Sign in as a household and create a recyclable pickup request.
5. Sign in as a provider, browse the request, and send an offer.
6. Return as household, accept the offer, then show the accepted chat.
7. Show in-app notifications and activity log.
8. State the two important scope boundaries: exact post fields currently reach
   signed-in clients under the existing read rule, and local-only features do
   not synchronize.
9. If the assessment asks for distributed database behavior, run the separate
   [`pit_demo/`](../pit_demo/README.md) instead of describing Firebase as a
   PostgreSQL multi-node system.

Use synthetic accounts and non-sensitive documents in a demo.

## Likely questions and answers

### What problem does the application address?

It gives households a shared place to publish recyclables for pickup and lets
collectors/junk shops respond with offers, reducing the coordination that
would otherwise happen through disconnected calls or messages.

### Who uses the system?

Households/residents, scrap collectors, junk-shop owners, and administrators.
The app models these roles in `UserRole`.

### What happens when a household posts material?

The app writes a post document in Firestore and listens for provider offers.
The current client also attempts to create in-app notification documents for
approved providers.

### How are user accounts authenticated?

Firebase Authentication email/password. A separate `users/{uid}` profile
stores role and approval status. The app checks email verification and profile
status before opening the role dashboard.

### Why is administrator approval needed?

It is the app's intended identity/business review step before provider or
household workflows. However, the current Firestore user-create rule does not
enforce an initial `pending` status, so that rule needs hardening before
approval is relied on as a security boundary.

### Where are messages and photos stored?

Message text and metadata are in Firestore under
`conversations/{conversationId}/messages`; message photos are uploaded to
Firebase Storage and referenced by URL.

### Does the app send phone push notifications?

No FCM setup was found. It creates in-app Firestore notification records that
appear when the app is running and subscribed.

### Is the app an offline-first system?

It enables Firestore persistence and an offline map-tile cache, but new map
areas and live location need connectivity. The app should not claim all
operations are fully offline or guaranteed to synchronize without testing.

### How is pickup privacy handled?

The interface displays an approximate map point before offer acceptance. But
the post document contains the exact coordinates and is readable to signed-in
users while posted under the current rule. So the UI currently masks display,
not the underlying Firestore fields; this requires a data/rule design
improvement.

### Which features are saved across devices?

Posts, offers, messages, notifications, favorites, and activity-log records
have Firestore persistence. Ratings, reports, profile edits, admin category
settings, and temporary login-lock state currently do not persist through
their UI workflows.

### What does biometric authentication do?

It asks the device's operating system to verify a local biometric. It is not a
password replacement and is not server-side identity proof. The app has a
login biometric step and a separate biometric gate for viewing admin activity;
restored Auth sessions do not repeat the login prompt.

### How is the application built and deployed?

Flutter/Dart builds the client. Firebase CLI deploys the Firestore/Storage
rules and Hosting configuration. Android demo APKs are generated with
`flutter build apk --release`. The current Android Gradle release config uses
debug signing, so production distribution needs proper release signing.

### Does RecyConnect implement the distributed-database PIT?

The Flutter app itself uses Firebase and does not implement a distributed
PostgreSQL coordinator. A separate `pit_demo/` folder contains two PostgreSQL
containers, fragments, replicated reference data, a coordinator query, and a
2PC demonstration. Present these as separate project components.

### What did the automated tests verify?

On the current checkout, `flutter analyze` passed and `flutter test` passed all
three widget tests. Those tests cover initial UI/theme-toggle behavior, not
Firebase integration, security rules, or end-to-end marketplace workflows.

## Suggested honest closing

> The current prototype demonstrates the core account, post, offer, and
> messaging flow. The next engineering work is to harden the Firestore rules,
> protect exact pickup information at the data boundary, persist the currently
> local-only profile/report/rating features, and add Firebase integration and
> security-rule tests.
