import { getApps, initializeApp } from "firebase-admin/app";
import { getFirestore } from "firebase-admin/firestore";
import { getMessaging } from "firebase-admin/messaging";
import { logger } from "firebase-functions";
import { onDocumentCreated } from "firebase-functions/v2/firestore";

if (getApps().length === 0) initializeApp();

const db = getFirestore();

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
          title: "RecyConnect update",
          body: "You have a new update. Open RecyConnect to view it.",
        },
        android: {
          priority: "high",
          notification: {
            channelId: "recyconnect_notifications",
          },
        },
        data: {
          notificationId: event.params.notificationId,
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
