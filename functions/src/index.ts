import { getApps, initializeApp } from "firebase-admin/app";
import {
  FieldValue,
  getFirestore,
  Timestamp,
  WriteBatch,
} from "firebase-admin/firestore";
import { getMessaging } from "firebase-admin/messaging";
import { logger } from "firebase-functions";
import {
  onDocumentCreated,
  onDocumentUpdated,
} from "firebase-functions/v2/firestore";
import { onSchedule } from "firebase-functions/v2/scheduler";

if (getApps().length === 0) initializeApp();

const db = getFirestore();

// ---------------------------------------------------------------------------
// Settings for the automations. Change these and redeploy.
// ---------------------------------------------------------------------------
const REGION_TIMEZONE = "Asia/Manila";
/** Open posts with no accepted offer are closed after this many days. */
const POST_EXPIRY_DAYS = 7;
/** Remind both sides this many hours before a scheduled pickup. */
const PICKUP_REMINDER_HOURS = 24;
/** Open reports against one account before admins get an alert. */
const REPORT_ALERT_THRESHOLD = 3;
/** Ask the household to rate this many hours after pickup, if not rated. */
const RATE_REMINDER_HOURS = 2;

const SYSTEM = "system";

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

/**
 * Writes an in-app notification. A fixed id makes every automation
 * idempotent: running twice never sends the same notice twice.
 */
function queueNotification(
  batch: WriteBatch,
  id: string,
  toUid: string,
  toUsername: string,
  message: string,
  postId: string | null = null,
): void {
  batch.set(
    db.collection("notifications").doc(id),
    {
      fromUid: SYSTEM,
      toUid,
      toUsername,
      message,
      postId,
      read: false,
      automated: true,
      sentAt: FieldValue.serverTimestamp(),
      createdAt: FieldValue.serverTimestamp(),
    },
  );
}

async function notificationExists(id: string): Promise<boolean> {
  return (await db.collection("notifications").doc(id).get()).exists;
}

function toDate(value: unknown): Date | null {
  if (value instanceof Timestamp) return value.toDate();
  if (typeof value === "string") {
    const parsed = new Date(value);
    return isNaN(parsed.getTime()) ? null : parsed;
  }
  return null;
}

async function adminRecipients(): Promise<{ uid: string; username: string }[]> {
  // Single-field query: no composite index needed.
  const admins = await db.collection("users").where("role", "==", "admin").get();
  return admins.docs.map((doc) => ({
    uid: doc.id,
    username: (doc.get("username") as string) ?? "admin",
  }));
}

async function usernameOf(uid: string | undefined | null): Promise<string> {
  if (!uid) return "";
  const doc = await db.collection("users").doc(uid).get();
  return (doc.get("username") as string) ?? "";
}

// ---------------------------------------------------------------------------
// 1. Push notification for every in-app notification (shows the real text).
// ---------------------------------------------------------------------------
export const sendNotificationPush = onDocumentCreated(
  { document: "notifications/{notificationId}", retry: true },
  async (event) => {
    const notification = event.data?.data();
    const uid = notification?.toUid;
    if (typeof uid !== "string" || uid.length === 0) {
      logger.warn("Notification has no recipient UID", {
        notificationId: event.params.notificationId,
      });
      return;
    }
    const text =
      typeof notification?.message === "string" && notification.message.length > 0
        ? notification.message.slice(0, 180)
        : "You have a new update. Open RecyConnect to view it.";

    const devices = await db
      .collection("users")
      .doc(uid)
      .collection("devices")
      .get();
    const registrations = devices.docs.flatMap((device) => {
      const token = device.get("token");
      return typeof token === "string" && token.length > 0
        ? [{ ref: device.ref, token }]
        : [];
    });

    for (let offset = 0; offset < registrations.length; offset += 500) {
      const batch = registrations.slice(offset, offset + 500);
      const response = await getMessaging().sendEachForMulticast({
        tokens: batch.map((registration) => registration.token),
        notification: {
          title: "RecyConnect",
          body: text,
        },
        android: {
          priority: "high",
          notification: {
            channelId: "recyconnect_notifications",
          },
        },
        data: {
          notificationId: event.params.notificationId,
          postId: typeof notification?.postId === "string" ? notification.postId : "",
        },
      });

      const staleTokens = batch.filter((_, index) => {
        const result = response.responses[index];
        return (
          !result.success &&
          (result.error?.code === "messaging/invalid-registration-token" ||
            result.error?.code === "messaging/registration-token-not-registered")
        );
      });
      if (staleTokens.length > 0) {
        const cleanup = db.batch();
        for (const registration of staleTokens) {
          cleanup.delete(registration.ref);
        }
        await cleanup.commit();
      }

      if (response.failureCount > staleTokens.length) {
        logger.error("One or more RecyConnect push notifications failed", {
          notificationId: event.params.notificationId,
          failureCount: response.failureCount,
        });
      }
    }
  },
);

// ---------------------------------------------------------------------------
// 2. New account registered -> tell every admin there is one to review.
// ---------------------------------------------------------------------------
export const notifyAdminsOfNewAccount = onDocumentCreated(
  "users/{uid}",
  async (event) => {
    const user = event.data?.data();
    if (!user || user.role === "admin" || user.status !== "pending") return;
    const admins = await adminRecipients();
    if (admins.length === 0) return;
    const batch = db.batch();
    const name = user.fullName || user.username || "A new user";
    for (const admin of admins) {
      queueNotification(
        batch,
        `auto-new-account-${event.params.uid}-${admin.uid}`,
        admin.uid,
        admin.username,
        `${name} registered as ${user.role} and is waiting for approval.`,
      );
    }
    await batch.commit();
  },
);

// ---------------------------------------------------------------------------
// 3. Account approved/rejected -> tell the user automatically.
// ---------------------------------------------------------------------------
export const notifyAccountStatusChange = onDocumentUpdated(
  "users/{uid}",
  async (event) => {
    const before = event.data?.before.data();
    const after = event.data?.after.data();
    if (!before || !after || before.status === after.status) return;
    const messages: Record<string, string> = {
      approved: "Your RecyConnect account has been approved. Welcome!",
      rejected:
        "Your RecyConnect account was not approved. Please check your documents and contact the admin.",
      suspended:
        "Your RecyConnect account has been suspended. Please contact the admin.",
    };
    const message = messages[after.status as string];
    if (!message) return;
    const batch = db.batch();
    queueNotification(
      batch,
      `auto-account-${event.params.uid}-${after.status}-${Date.now()}`,
      event.params.uid,
      after.username ?? "",
      message,
    );
    await batch.commit();
  },
);

// ---------------------------------------------------------------------------
// 4. Report filed -> alert admins when an account reaches the threshold.
// ---------------------------------------------------------------------------
export const flagRepeatedlyReportedAccounts = onDocumentCreated(
  "reports/{reportId}",
  async (event) => {
    const report = event.data?.data();
    const reportedUid = report?.reportedUid;
    if (typeof reportedUid !== "string" || reportedUid.length === 0) return;

    // Single-field query, filter status in memory: no composite index.
    const all = await db
      .collection("reports")
      .where("reportedUid", "==", reportedUid)
      .get();
    const open = all.docs.filter((d) => (d.get("status") ?? "open") === "open");
    if (open.length < REPORT_ALERT_THRESHOLD) return;

    const admins = await adminRecipients();
    const batch = db.batch();
    const name = report?.reportedName || report?.reportedUsername || "An account";
    for (const admin of admins) {
      // One alert per account per threshold step (3, 6, 9 ...).
      const step = Math.floor(open.length / REPORT_ALERT_THRESHOLD);
      queueNotification(
        batch,
        `auto-reports-${reportedUid}-${step}-${admin.uid}`,
        admin.uid,
        admin.username,
        `${name} now has ${open.length} open reports. Please review the account.`,
      );
    }
    await batch.commit();
  },
);

// ---------------------------------------------------------------------------
// 5. Hourly housekeeping job.
//    a) Expire posts that stayed open with no accepted offer too long.
//    b) Pickup reminders before a scheduled pickup.
//    c) "Please rate" reminder if the household has not rated yet.
// ---------------------------------------------------------------------------
export const hourlyAutomation = onSchedule(
  { schedule: "every 60 minutes", timeZone: REGION_TIMEZONE },
  async () => {
    const now = Date.now();
    await expireStalePosts(now);
    await sendPickupReminders(now);
    await sendRateReminders(now);
  },
);

async function expireStalePosts(now: number): Promise<void> {
  const cutoff = now - POST_EXPIRY_DAYS * 24 * 3600 * 1000;
  const open = await db.collection("posts").where("status", "==", "posted").get();
  let expired = 0;
  for (const doc of open.docs) {
    const created = toDate(doc.get("createdAt"));
    const scheduled = toDate(doc.get("scheduledAt"));
    // Expire when the post is too old, or the pickup date passed a day ago.
    const tooOld = created !== null && created.getTime() < cutoff;
    const pickupPassed =
      scheduled !== null && scheduled.getTime() < now - 24 * 3600 * 1000;
    if (!tooOld && !pickupPassed) continue;

    const batch = db.batch();
    batch.update(doc.ref, {
      status: "cancelled",
      cancelReason: pickupPassed
        ? "Closed automatically: the pickup date passed with no accepted offer."
        : `Closed automatically: no offer was accepted within ${POST_EXPIRY_DAYS} days.`,
      cancelledBy: "RecyConnect (automatic)",
      updatedAt: FieldValue.serverTimestamp(),
    });
    const offers = await doc.ref.collection("offers").get();
    for (const offer of offers.docs) {
      if (offer.get("status") !== "pending") continue;
      batch.update(offer.ref, {
        status: "declined",
        updatedAt: FieldValue.serverTimestamp(),
      });
      const providerUid = offer.get("providerUid") ?? offer.get("offererId");
      if (typeof providerUid === "string") {
        queueNotification(
          batch,
          `auto-expired-${doc.id}-${offer.id}`,
          providerUid,
          offer.get("collectorUsername") ?? "",
          `The ${doc.get("material") ?? ""} post you made an offer on has closed.`,
          doc.id,
        );
      }
    }
    queueNotification(
      batch,
      `auto-expired-${doc.id}`,
      doc.get("householdUid"),
      doc.get("householdUsername") ?? "",
      `Your ${doc.get("material") ?? ""} post was closed automatically because no offer was accepted in time. You can post it again anytime.`,
      doc.id,
    );
    await batch.commit();
    expired++;
  }
  if (expired > 0) logger.info(`Expired ${expired} stale post(s).`);
}

async function sendPickupReminders(now: number): Promise<void> {
  const accepted = await db
    .collection("posts")
    .where("status", "==", "accepted")
    .get();
  const windowEnd = now + PICKUP_REMINDER_HOURS * 3600 * 1000;
  for (const doc of accepted.docs) {
    const scheduled = toDate(doc.get("scheduledAt"));
    if (!scheduled) continue;
    const at = scheduled.getTime();
    if (at < now || at > windowEnd) continue;

    const id = `auto-pickup-${doc.id}`;
    if (await notificationExists(id)) continue;
    const when = scheduled.toLocaleString("en-PH", {
      timeZone: REGION_TIMEZONE,
      dateStyle: "medium",
      timeStyle: "short",
    });
    const material = doc.get("material") ?? "recyclables";
    const providerUid = doc.get("acceptedProviderUid");
    const batch = db.batch();
    queueNotification(
      batch,
      id,
      doc.get("householdUid"),
      doc.get("householdUsername") ?? "",
      `Reminder: your ${material} pickup is scheduled for ${when}. Please have it ready.`,
      doc.id,
    );
    if (typeof providerUid === "string") {
      queueNotification(
        batch,
        `${id}-provider`,
        providerUid,
        doc.get("collectorUsername") ?? (await usernameOf(providerUid)),
        `Reminder: you have a ${material} pickup on ${when}. Open the route guide to get there.`,
        doc.id,
      );
    }
    await batch.commit();
  }
}

async function sendRateReminders(now: number): Promise<void> {
  const cutoff = now - RATE_REMINDER_HOURS * 3600 * 1000;
  for (const status of ["collected", "sold"]) {
    const done = await db.collection("posts").where("status", "==", status).get();
    for (const doc of done.docs) {
      const completed = toDate(doc.get("completedAt"));
      // Only posts completed 2h-50h ago, so old history is left alone.
      if (!completed) continue;
      const t = completed.getTime();
      if (t > cutoff || t < cutoff - 48 * 3600 * 1000) continue;

      const id = `auto-rate-reminder-${doc.id}`;
      if (await notificationExists(id)) continue;
      const householdUid = doc.get("householdUid");
      const providerUid = doc.get("acceptedProviderUid");
      if (typeof householdUid !== "string" || typeof providerUid !== "string") {
        continue;
      }
      const rating = await db
        .collection("users")
        .doc(providerUid)
        .collection("ratings")
        .doc(householdUid)
        .get();
      if (rating.exists) continue;
      const batch = db.batch();
      queueNotification(
        batch,
        id,
        householdUid,
        doc.get("householdUsername") ?? "",
        `How was your pickup with ${doc.get("collectorUsername") ?? "your collector"}? Tap to leave a quick rating.`,
        doc.id,
      );
      await batch.commit();
    }
  }
}
