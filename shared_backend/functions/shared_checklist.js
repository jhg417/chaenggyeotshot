"use strict";

const { createHash, randomBytes } = require("node:crypto");
const { FieldValue, Timestamp } = require("firebase-admin/firestore");
const { HttpsError } = require("firebase-functions/v2/https");

const maxMembers = 8;
const maxItems = 100;
const inviteLifetime = 48 * 60 * 60 * 1000;
const receiptLifetime = 7 * 24 * 60 * 60 * 1000;
const categories = new Set([
  "unclassified", "documents", "clothing", "toiletries", "electronics", "other",
]);
const itemFields = ["name", "quantity", "category", "returnTarget", "returnOnly"];

function fail(code, message, details) {
  throw new HttpsError(code, message, details);
}

function acceptFields(data, fields) {
  if (!data || typeof data !== "object" || Array.isArray(data) ||
      Object.keys(data).some((key) => !fields.includes(key))) {
    fail("invalid-argument", "invalid-fields");
  }
}

function id(value) {
  if (typeof value !== "string" || !/^[a-zA-Z0-9_-]{1,128}$/.test(value)) {
    fail("invalid-argument", "invalid-id");
  }
  return value;
}

function label(value) {
  if (typeof value !== "string" || !value.trim() || value.trim().length > 120) {
    fail("invalid-argument", "invalid-name");
  }
  return value.trim();
}

function boolean(value) {
  if (typeof value !== "boolean") fail("invalid-argument", "invalid-flag");
  return value;
}

function revision(value) {
  if (!Number.isSafeInteger(value) || value < 0) {
    fail("invalid-argument", "invalid-revision");
  }
  return value;
}

function hash(value) {
  return createHash("sha256").update(value).digest("hex");
}

function payloadHash(value) {
  return hash(JSON.stringify(value));
}

function itemData(data) {
  if (!Number.isSafeInteger(data.quantity) || data.quantity < 1 ||
      !categories.has(data.category)) {
    fail("invalid-argument", "invalid-item");
  }
  return {
    name: label(data.name),
    quantity: data.quantity,
    category: data.category,
    returnTarget: boolean(data.returnTarget),
    returnOnly: boolean(data.returnOnly),
  };
}

function initialItem(data, position, departureChecked, returnChecked) {
  return {
    ...data,
    position,
    departureChecked,
    returnChecked,
    departureRevision: 0,
    returnRevision: 0,
  };
}

function listRef(db, data) {
  return db.collection("sharedLists").doc(id(data.listId));
}

function memberRef(ref, uid) {
  return ref.collection("members").doc(uid);
}

function indexRef(db, uid, listId) {
  return db.collection("sharedUsers").doc(uid).collection("lists").doc(listId);
}

function registryRef(ref) {
  return ref.collection("ownerPrivate").doc("invites");
}

function writeMember(transaction, db, ref, uid, name, role) {
  const member = { role, generation: randomBytes(16).toString("hex"), active: true };
  transaction.create(memberRef(ref, uid), member);
  transaction.set(indexRef(db, uid, ref.id), { name, ...member });
  return member;
}

async function requireMember(transaction, ref, uid, generation, owner = false) {
  const [list, member] = await transaction.getAll(ref, memberRef(ref, uid));
  const role = member.get("role");
  if (list.get("active") !== true || member.get("active") !== true ||
      member.get("generation") !== id(generation) ||
      (owner && (role !== "owner" || list.get("ownerUid") !== uid))) {
    fail("permission-denied", "not-an-active-member");
  }
  return list.data();
}

function receiptRef(ref, uid, requestId) {
  return ref.collection("receipts").doc(payloadHash([uid, id(requestId)]));
}

async function readReceipt(transaction, ref, digest) {
  const receipt = await transaction.get(ref);
  if (!receipt.exists) return null;
  if (receipt.get("hash") !== digest) fail("invalid-argument", "request-id-reused");
  if (receipt.get("expiresAt").toMillis() <= Date.now()) {
    fail("failed-precondition", "receipt-expired");
  }
  return receipt.get("result");
}

function writeReceipt(transaction, ref, digest, result) {
  transaction.create(ref, {
    hash: digest,
    result,
    expiresAt: Timestamp.fromMillis(Date.now() + receiptLifetime),
  });
}

async function publish(db, uid, data) {
  acceptFields(data, ["action", "name", "items", "requestId"]);
  const name = label(data.name);
  if (!Array.isArray(data.items) || data.items.length > maxItems) {
    fail("invalid-argument", "item-count-out-of-range");
  }
  const items = data.items.map((item, position) => {
    acceptFields(item, [...itemFields, "departureChecked", "returnChecked"]);
    return initialItem(
      itemData(item), position, boolean(item.departureChecked), boolean(item.returnChecked),
    );
  });
  const digest = payloadHash([name, items]);
  const receipt = db.collection("sharedPublishReceipts").doc(payloadHash([uid, id(data.requestId)]));
  const ref = db.collection("sharedLists").doc();
  return db.runTransaction(async (transaction) => {
    const previous = await readReceipt(transaction, receipt, digest);
    if (previous) {
      const stored = await transaction.get(db.collection("sharedLists").doc(previous.listId));
      if (stored.get("active") !== true || stored.get("ownerUid") !== uid) {
        fail("failed-precondition", "shared-list-closed");
      }
      return previous;
    }
    transaction.create(ref, {
      name,
      ownerUid: uid,
      active: true,
      itemCount: items.length,
      memberCount: 1,
      nextPosition: items.length,
      createdAt: FieldValue.serverTimestamp(),
    });
    writeMember(transaction, db, ref, uid, name, "owner");
    for (const item of items) {
      transaction.create(ref.collection("items").doc(), item);
    }
    const result = { listId: ref.id };
    writeReceipt(transaction, receipt, digest, result);
    return result;
  });
}

function inviteUnavailable() {
  fail("failed-precondition", "invite-unavailable");
}

function lookupInvite(db, token) {
  if (typeof token !== "string" || !/^[a-zA-Z0-9_-]{43}$/.test(token)) inviteUnavailable();
  return db.collection("sharedInvites").doc(hash(token));
}

function availableInvite(invite) {
  return invite?.status === "open" && invite.expiresAt.toMillis() > Date.now();
}

async function inviteRows(transaction, db, registry) {
  const state = await transaction.get(registry);
  const digests = state.get("digests") ?? [];
  return digests.length
    ? transaction.getAll(...digests.map((digest) => db.collection("sharedInvites").doc(digest)))
    : [];
}

async function issueInvite(db, uid, data) {
  acceptFields(data, ["action", "listId", "generation"]);
  const ref = listRef(db, data);
  const registry = registryRef(ref);
  const token = randomBytes(32).toString("base64url");
  const secret = lookupInvite(db, token);
  const inviteId = randomBytes(16).toString("hex");
  return db.runTransaction(async (transaction) => {
    const list = await requireMember(transaction, ref, uid, data.generation, true);
    if (list.memberCount >= maxMembers) fail("resource-exhausted", "member-limit");
    const rows = await inviteRows(transaction, db, registry);
    const active = rows.filter((row) => availableInvite(row.data()));
    if (active.length >= maxMembers - 1) fail("resource-exhausted", "too-many-open-invites");
    const expiresAtMs = Date.now() + inviteLifetime;
    transaction.create(secret, {
      inviteId,
      listId: ref.id,
      status: "open",
      expiresAt: Timestamp.fromMillis(expiresAtMs),
    });
    transaction.set(registry, { digests: [...active.map((row) => row.id), secret.id] });
    for (const row of rows) {
      if (row.exists && !active.includes(row)) transaction.delete(row.ref);
    }
    return { inviteId, token, expiresAtMs };
  });
}

async function listInvites(db, uid, data) {
  acceptFields(data, ["action", "listId", "generation"]);
  const ref = listRef(db, data);
  return db.runTransaction(async (transaction) => {
    await requireMember(transaction, ref, uid, data.generation, true);
    const rows = await inviteRows(transaction, db, registryRef(ref));
    return {
      invites: rows.map((row) => row.data()).filter(availableInvite).map((value) => ({
        id: value.inviteId, expiresAtMs: value.expiresAt.toMillis(),
      })),
    };
  });
}

async function revokeInvite(db, uid, data) {
  acceptFields(data, ["action", "listId", "generation", "inviteId"]);
  const ref = listRef(db, data);
  const registry = registryRef(ref);
  const inviteId = id(data.inviteId);
  return db.runTransaction(async (transaction) => {
    await requireMember(transaction, ref, uid, data.generation, true);
    const rows = await inviteRows(transaction, db, registry);
    const target = rows.find((row) => row.get("inviteId") === inviteId);
    if (target) {
      transaction.update(target.ref, { status: "revoked" });
      transaction.set(registry, { digests: rows.filter((row) => row.id !== target.id).map((row) => row.id) });
    }
    return {};
  });
}

async function resolveInvite(db, uid, data, accept) {
  acceptFields(data, ["action", "token"]);
  const secret = lookupInvite(db, data.token);
  return db.runTransaction(async (transaction) => {
    const invite = (await transaction.get(secret)).data();
    if (!invite || invite.expiresAt.toMillis() <= Date.now() ||
        (invite.status !== "open" && invite.usedBy !== uid)) inviteUnavailable();
    const ref = db.collection("sharedLists").doc(invite.listId);
    const [list, member] = await transaction.getAll(ref, memberRef(ref, uid));
    if (list.get("active") !== true) inviteUnavailable();

    if (invite.status === "used" &&
        (member.get("active") !== true || member.get("generation") !== invite.usedGeneration)) {
      inviteUnavailable();
    }
    if (!accept) return { name: list.get("name") };
    if (member.get("active") === true) return { listId: ref.id };
    if (!availableInvite(invite)) inviteUnavailable();
    if (list.get("memberCount") >= maxMembers) fail("resource-exhausted", "member-limit");
    const registry = registryRef(ref);
    const registryState = await transaction.get(registry);

    const newMember = writeMember(transaction, db, ref, uid, list.get("name"), "member");
    transaction.update(ref, { memberCount: FieldValue.increment(1) });
    transaction.update(secret, {
      status: "used", usedBy: uid, usedGeneration: newMember.generation,
    });
    transaction.set(registry, {
      digests: (registryState.get("digests") ?? []).filter((digest) => digest !== secret.id),
    });
    return { listId: ref.id };
  });
}

async function setCheck(db, uid, data) {
  acceptFields(data, ["action", "listId", "generation", "itemId", "stage", "checked", "revision", "requestId"]);
  const ref = listRef(db, data);
  const item = ref.collection("items").doc(id(data.itemId));
  if (data.stage !== "departure" && data.stage !== "returning") {
    fail("invalid-argument", "invalid-stage");
  }
  const checked = boolean(data.checked);
  const expected = revision(data.revision);
  const departure = data.stage === "departure";
  const field = departure ? "departureChecked" : "returnChecked";
  const revisionField = departure ? "departureRevision" : "returnRevision";
  const receipt = receiptRef(ref, uid, data.requestId);
  const digest = payloadHash([data.action, data.generation, item.id, data.stage, checked, expected]);
  return db.runTransaction(async (transaction) => {
    await requireMember(transaction, ref, uid, data.generation);
    const previous = await readReceipt(transaction, receipt, digest);
    if (previous) return previous;
    const snapshot = await transaction.get(item);
    if (!snapshot.exists || (departure ? snapshot.get("returnOnly") : !snapshot.get("returnTarget"))) {
      fail("failed-precondition", "item-outside-stage");
    }
    const current = { checked: snapshot.get(field), revision: snapshot.get(revisionField) };
    if (current.checked !== checked && current.revision !== expected) {
      fail("aborted", "check-changed", current);
    }
    const result = current.checked === checked ? current : { checked, revision: expected + 1 };
    if (result !== current) {
      transaction.update(item, { [field]: result.checked, [revisionField]: result.revision });
    }
    writeReceipt(transaction, receipt, digest, result);
    return result;
  });
}

async function saveItem(db, uid, data) {
  acceptFields(data, ["action", "listId", "generation", "itemId", "requestId", ...itemFields]);
  const ref = listRef(db, data);
  const items = ref.collection("items");
  const editing = data.itemId != null;
  const item = editing ? items.doc(id(data.itemId)) : items.doc();
  const fields = itemData(data);
  const receipt = receiptRef(ref, uid, data.requestId);
  const digest = payloadHash([data.action, data.generation, editing ? item.id : null, fields]);
  return db.runTransaction(async (transaction) => {
    const list = await requireMember(transaction, ref, uid, data.generation, true);
    const previous = await readReceipt(transaction, receipt, digest);
    if (previous) return previous;
    if (editing) {
      const current = (await transaction.get(item)).data();
      if (!current) fail("not-found", "item-not-found");
      transaction.update(item, {
        ...fields,
        departureRevision: current.departureRevision + Number(current.returnOnly !== fields.returnOnly),
        returnRevision: current.returnRevision + Number(current.returnTarget !== fields.returnTarget),
      });
    } else {
      if (list.itemCount >= maxItems) fail("resource-exhausted", "item-limit");
      transaction.create(item, initialItem(fields, list.nextPosition, false, false));
      transaction.update(ref, {
        itemCount: FieldValue.increment(1), nextPosition: FieldValue.increment(1),
      });
    }
    const result = { itemId: item.id };
    writeReceipt(transaction, receipt, digest, result);
    return result;
  });
}

async function deleteItem(db, uid, data) {
  acceptFields(data, ["action", "listId", "generation", "itemId", "requestId"]);
  const ref = listRef(db, data);
  const item = ref.collection("items").doc(id(data.itemId));
  const receipt = receiptRef(ref, uid, data.requestId);
  const digest = payloadHash([data.action, data.generation, item.id]);
  return db.runTransaction(async (transaction) => {
    await requireMember(transaction, ref, uid, data.generation, true);
    const previous = await readReceipt(transaction, receipt, digest);
    if (previous) return previous;
    if ((await transaction.get(item)).exists) {
      transaction.delete(item);
      transaction.update(ref, { itemCount: FieldValue.increment(-1) });
    }
    const result = {};
    writeReceipt(transaction, receipt, digest, result);
    return result;
  });
}

async function removeMember(db, uid, data, leaving) {
  acceptFields(data, leaving
    ? ["action", "listId", "generation"]
    : ["action", "listId", "generation", "memberId"]);
  const ref = listRef(db, data);
  const targetUid = leaving ? uid : id(data.memberId);
  return db.runTransaction(async (transaction) => {
    const list = await requireMember(transaction, ref, uid, data.generation, !leaving);
    if (targetUid === list.ownerUid) fail("failed-precondition", "owner-must-close-list");
    const target = memberRef(ref, targetUid);
    if ((await transaction.get(target)).get("active") === true) {
      transaction.delete(target);
      transaction.delete(indexRef(db, targetUid, ref.id));
      transaction.update(ref, { memberCount: FieldValue.increment(-1) });
    }
    return {};
  });
}

async function close(db, uid, data) {
  acceptFields(data, ["action", "listId", "generation"]);
  const ref = listRef(db, data);
  return db.runTransaction(async (transaction) => {
    await requireMember(transaction, ref, uid, data.generation, true);
    const members = await transaction.get(ref.collection("members"));
    for (const member of members.docs) {
      transaction.delete(indexRef(db, member.id, ref.id));
    }
    transaction.update(ref, { active: false, closedAt: FieldValue.serverTimestamp() });
    return {};
  });
}

async function purgeClosedList(db, listId) {
  const ref = db.collection("sharedLists").doc(listId);
  if ((await ref.get()).get("active") === true) return;
  const invites = await db.collection("sharedInvites").where("listId", "==", listId).get();
  const writer = db.bulkWriter();
  const results = invites.docs.map((doc) => writer.delete(doc.ref));
  await Promise.all([writer.close(), ...results]);
  await db.recursiveDelete(ref);
}

async function requireBudget(db, uid, action) {
  // Preserving a stable UID bucket bounds storage regardless of request volume.
  const publishing = action === "publish";
  const inviting = ["previewInvite", "acceptInvite", "issueInvite"].includes(action);
  const family = publishing ? "publish" : (inviting ? "invite" : "edit");
  const duration = publishing ? 15 * 60_000 : 60_000;
  const maximum = publishing ? 6 : (inviting ? 60 : 120);
  const ref = db.collection("sharedBudgets").doc(payloadHash([uid, family]));
  await db.runTransaction(async (transaction) => {
    const state = await transaction.get(ref);
    const now = Date.now();
    const current = state.get("expiresAt")?.toMillis() > now;
    const count = current ? state.get("count") : 0;
    if (count >= maximum) fail("resource-exhausted", "too-many-requests");
    transaction.set(ref, {
      count: count + 1,
      expiresAt: current ? state.get("expiresAt") : Timestamp.fromMillis(now + duration),
    });
  });
}

const actions = new Map(Object.entries({
  publish,
  previewInvite: (db, uid, data) => resolveInvite(db, uid, data, false),
  acceptInvite: (db, uid, data) => resolveInvite(db, uid, data, true),
  issueInvite,
  listInvites,
  revokeInvite,
  setCheck,
  saveItem,
  deleteItem,
  removeMember: (db, uid, data) => removeMember(db, uid, data, false),
  leave: (db, uid, data) => removeMember(db, uid, data, true),
  close,
}));

async function execute(db, uid, data) {
  const action = actions.get(data?.action);
  if (!action) fail("invalid-argument", "invalid-action");
  id(uid);
  await requireBudget(db, uid, data.action);
  return action(db, uid, data);
}

module.exports = { execute, purgeClosedList };
