# RecyConnect documentation

This documentation describes the Flutter/Firebase application in this
repository based on the checked-in Dart code, Firebase configuration, and
security rules. It separates implemented behavior from UI-only or incomplete
behavior; a screen or a Firestore rule by itself does not prove that the app
persists a feature.

## Study guide

1. [System overview and development](system-overview.md) — purpose, users,
   capabilities, scope, technologies, setup, and repository map.
2. [Architecture and Firebase data model](architecture-and-data.md) — startup,
   app layers, collections, fields, relationships, and Storage paths.
3. [User workflows](workflows.md) — account creation, sign-in, posts, offers,
   feedback/reports, profile edits, chats, notifications, and admin actions.
4. [Security, deployment, testing, and limitations](security-deployment-testing.md)
   — rule behavior, important gaps, deploy/build commands, and actual local
   validation results.
5. [System defense notes](defense-notes.md) — short presentation script and
   likely questions with evidence-based answers.

The root [README](../README.md) remains the project entry point. The separate
[`pit_demo/`](../pit_demo/README.md) PostgreSQL exercise is a demonstrator, not
the database architecture of the Flutter app.

## Evidence and status language

- **Implemented/persisted** means the current app code writes or reads the
  feature through Firebase.
- **Implemented/local** means the UI and state logic exist but the state is
  not persisted to Firebase and should not be described as cross-device data.
- **Configured but not called** means there is a service method or security
  rule, but the inspected app flow does not use it.
- **Not verified** means no current test, emulator result, or deployment record
  was found to substantiate the claim.

The codebase and working tree may change after these notes are written. Check
the linked source files and deployed Firebase Console configuration before a
live demonstration.
