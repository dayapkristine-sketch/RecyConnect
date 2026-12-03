const assert = require("node:assert/strict");
const { readFileSync } = require("node:fs");
const { resolve } = require("node:path");
const { after, before, beforeEach, test } = require("node:test");
const {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} = require("@firebase/rules-unit-testing");
const {
  deleteField,
  doc,
  getDoc,
  serverTimestamp,
  setDoc,
  updateDoc,
  writeBatch,
} = require("firebase/firestore");

const projectId = "demo-recyconnect";
const firestoreAddress = process.env.FIRESTORE_EMULATOR_HOST || "127.0.0.1:8080";
const [host, rawPort] = firestoreAddress.split(":");
let testEnv;

const publicPost = {
  schemaVersion: 2,
  householdUid: "household",
  householdUsername: "resident",
  householdName: "Household",
  material: "Paper",
  quantity: 3,
  unit: "kg",
  areaLabel: "Approximate pickup area",
  approxLatitude: 8.53,
  approxLongitude: 123.8,
  scheduleLabel: "Within 1-2 days",
  scheduledAt: null,
  notes: "",
  photoUrl: null,
  priceRequested: false,
  highValue: false,
  anonymous: false,
  status: "posted",
  acceptedOfferId: null,
  acceptedProviderUid: null,
  collectorUsername: null,
  cancelReason: null,
  cancelledBy: null,
  completedAt: null,
  createdAt: serverTimestamp(),
};

const privateDetails = {
  householdName: "Resident",
  householdPhone: "+639000000000",
  latitude: 8.531234,
  longitude: 123.812345,
  address: "Private pickup address",
  updatedAt: new Date(),
};

before(async () => {
  testEnv = await initializeTestEnvironment({
    projectId,
    firestore: {
      host,
      port: Number(rawPort),
      rules: readFileSync(resolve(__dirname, "..", "firestore.rules"), "utf8"),
    },
  });
});

after(async () => {
  await testEnv.cleanup();
});

beforeEach(async () => {
  await testEnv.clearFirestore();
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    for (const [uid, role] of [
      ["household", "household"],
      ["provider", "collector"],
      ["other-provider", "junkShop"],
      ["admin", "admin"],
    ]) {
      await setDoc(doc(db, "users", uid), {
        uid,
        role,
        status: "approved",
        username: uid,
        fullName: uid,
      });
    }
    await setDoc(doc(db, "posts", "open-post"), publicPost);
    await setDoc(
      doc(db, "posts", "open-post", "private", "details"),
      privateDetails,
    );
    await setDoc(doc(db, "posts", "legacy-post"), {
      householdUid: "household",
      householdUsername: "resident",
      householdName: "Resident",
      householdPhone: privateDetails.householdPhone,
      material: "Glass",
      quantity: 1,
      unit: "kg",
      latitude: privateDetails.latitude,
      longitude: privateDetails.longitude,
      address: privateDetails.address,
      status: "posted",
      createdAt: new Date(),
    });
  });
});

test("open providers read approximate post data but not private details", async () => {
  const providerDb = testEnv.authenticatedContext("provider").firestore();
  await assertSucceeds(getDoc(doc(providerDb, "posts", "open-post")));
  await assertFails(
    getDoc(doc(providerDb, "posts", "open-post", "private", "details")),
  );

  const ownerDb = testEnv.authenticatedContext("household").firestore();
  await assertSucceeds(
    getDoc(doc(ownerDb, "posts", "open-post", "private", "details")),
  );
  const unrelatedDb = testEnv
    .authenticatedContext("other-provider")
    .firestore();
  await assertFails(
    getDoc(doc(unrelatedDb, "posts", "open-post", "private", "details")),
  );
});

test("public schema-v2 posts cannot expose the household's real name", async () => {
  const ownerDb = testEnv.authenticatedContext("household").firestore();
  await assertFails(
    updateDoc(doc(ownerDb, "posts", "open-post"), {
      householdName: "Resident's real name",
    }),
  );
});

test("only the accepted provider gains access to exact pickup details", async () => {
  const providerDb = testEnv.authenticatedContext("provider").firestore();
  await setDoc(
    doc(providerDb, "posts", "open-post", "offers", "offer-provider"),
    {
      postId: "open-post",
      householdId: "household",
      offererId: "provider",
      offererRole: "collector",
      price: 10,
      createdAt: serverTimestamp(),
      collectorUsername: "provider",
      providerUid: "provider",
      collectorName: "Provider",
      collectorPhone: "000",
      isJunkShop: false,
      amount: 10,
      unit: "total",
      message: "",
      status: "pending",
      sentAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    },
  );

  const ownerDb = testEnv.authenticatedContext("household").firestore();
  const batch = writeBatch(ownerDb);
  batch.update(doc(ownerDb, "posts", "open-post"), {
    status: "accepted",
    acceptedOfferId: "offer-provider",
    acceptedProviderUid: "provider",
    collectorUsername: "provider",
    updatedAt: serverTimestamp(),
  });
  batch.update(
    doc(ownerDb, "posts", "open-post", "offers", "offer-provider"),
    { status: "accepted", updatedAt: serverTimestamp() },
  );
  batch.set(doc(ownerDb, "collections", "open-post"), {
    postId: "open-post",
    offerId: "offer-provider",
    householdId: "household",
    providerId: "provider",
    status: "scheduled",
    cancelReason: null,
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
  });
  await assertSucceeds(batch.commit());

  await assertSucceeds(
    getDoc(doc(ownerDb, "collections", "open-post")),
  );

  await assertSucceeds(
    getDoc(doc(providerDb, "posts", "open-post", "private", "details")),
  );
  const unrelatedDb = testEnv
    .authenticatedContext("other-provider")
    .firestore();
  await assertFails(
    getDoc(doc(unrelatedDb, "posts", "open-post", "private", "details")),
  );
});

test("legacy posts stay hidden to providers until owner migration", async () => {
  const providerDb = testEnv.authenticatedContext("provider").firestore();
  await assertFails(getDoc(doc(providerDb, "posts", "legacy-post")));
  const legacyOffer = doc(
    providerDb,
    "posts",
    "legacy-post",
    "offers",
    "before-migration",
  );
  await assertFails(
    setDoc(legacyOffer, {
      providerUid: "provider",
      status: "pending",
      amount: 10,
    }),
  );

  const ownerDb = testEnv.authenticatedContext("household").firestore();
  const batch = writeBatch(ownerDb);
  batch.set(
    doc(ownerDb, "posts", "legacy-post", "private", "details"),
    privateDetails,
  );
  batch.update(doc(ownerDb, "posts", "legacy-post"), {
    schemaVersion: 2,
    anonymous: false,
    householdName: "Household",
    areaLabel: "Approximate pickup area",
    approxLatitude: 8.53,
    approxLongitude: 123.81,
    householdPhone: deleteField(),
    latitude: deleteField(),
    longitude: deleteField(),
    address: deleteField(),
  });
  await assertSucceeds(batch.commit());

  const migratedPost = await getDoc(
    doc(ownerDb, "posts", "legacy-post"),
  );
  assert.equal(migratedPost.data().householdName, "Household");

  await assertSucceeds(getDoc(doc(providerDb, "posts", "legacy-post")));
  await assertSucceeds(
    setDoc(
      doc(
        providerDb,
        "posts",
        "legacy-post",
        "offers",
        "after-migration",
      ),
      {
        postId: "legacy-post",
        householdId: "household",
        offererId: "provider",
        offererRole: "collector",
        price: 10,
        createdAt: serverTimestamp(),
        providerUid: "provider",
        collectorUsername: "provider",
        collectorName: "Provider",
        collectorPhone: "000",
        isJunkShop: false,
        amount: 10,
        unit: "total",
        message: "",
        status: "pending",
        sentAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
      },
    ),
  );
  await assertFails(
    getDoc(doc(providerDb, "posts", "legacy-post", "private", "details")),
  );
});

test("only administrators can update shared app configuration", async () => {
  const configuration = {
    materialCategories: ["Plastic"],
    measurementUnits: ["kg"],
    cancellationReasons: ["Schedule conflict"],
    updatedAt: serverTimestamp(),
    updatedByUid: "admin",
  };
  const adminDb = testEnv.authenticatedContext("admin").firestore();
  await assertSucceeds(
    setDoc(doc(adminDb, "appConfig", "systemSettings"), configuration),
  );

  const providerDb = testEnv.authenticatedContext("provider").firestore();
  await assertFails(
    updateDoc(doc(providerDb, "appConfig", "systemSettings"), {
      materialCategories: ["Plastic", "Metal"],
      updatedByUid: "provider",
    }),
  );
});

test("FCM device tokens can only be managed by their owning account", async () => {
  const providerDb = testEnv.authenticatedContext("provider").firestore();
  await assertSucceeds(
    setDoc(doc(providerDb, "users", "provider", "devices", "token-id"), {
      token: "fcm-token",
      platform: "android",
      updatedAt: serverTimestamp(),
    }),
  );

  const unrelatedDb = testEnv
    .authenticatedContext("other-provider")
    .firestore();
  await assertFails(
    setDoc(
      doc(unrelatedDb, "users", "provider", "devices", "stolen-token-id"),
      {
        token: "fcm-token",
        platform: "android",
        updatedAt: serverTimestamp(),
      },
    ),
  );
});
