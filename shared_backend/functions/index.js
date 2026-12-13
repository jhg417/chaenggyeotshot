"use strict";

const { initializeApp } = require("firebase-admin/app");
const { getFirestore } = require("firebase-admin/firestore");
const { onDocumentUpdated } = require("firebase-functions/v2/firestore");
const { HttpsError, onCall } = require("firebase-functions/v2/https");
const { execute, purgeClosedList } = require("./shared_checklist");

initializeApp();

const region = "us-central1";
const emulated = process.env.FUNCTIONS_EMULATOR === "true";

function firestore() {
  const project = process.env.GCLOUD_PROJECT ?? process.env.GOOGLE_CLOUD_PROJECT;
  if (emulated && (!project?.startsWith("demo-") || !process.env.FIRESTORE_EMULATOR_HOST ||
      !process.env.FIREBASE_AUTH_EMULATOR_HOST)) {
    throw new HttpsError("failed-precondition", "demo-emulators-required");
  }
  return getFirestore();
}

exports.sharedChecklist = onCall(
  { region, maxInstances: 5, enforceAppCheck: !emulated },
  (request) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "sign-in-required");
    return execute(firestore(), request.auth.uid, request.data);
  },
);

exports.purgeClosedSharedChecklist = onDocumentUpdated(
  { document: "sharedLists/{listId}", region, retry: true, maxInstances: 2 },
  (event) => {
    if (!event.data?.before.get("active") || event.data.after.get("active") !== false) {
      return;
    }
    return purgeClosedList(firestore(), event.params.listId);
  },
);
