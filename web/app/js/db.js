// IndexedDB storage + repositories + export/import.
// Sessions embed their exercises and sets as one document (the active-session
// screen is one unit of work), which keeps reads/writes join-free.
import * as C from "./core.js";
import { clearClockRecord, clearAnyClockRecord } from "./workout-clock.js";
import { clearGymTagDay } from "./gym-tag.js";
import { SEED } from "./seed.js";
import { BODY_SITES, normalizeBodySite } from "./constants.js";
import { PLATE_THEME_IDS, isPlateThemeID, inferredPlateTheme } from "./plate-theme.js";

const DB_NAME = "cadence";
const DB_VERSION = 11;
export const BACKUP_SCHEMA_VERSION = 16;
const STORES = {
  settings: { keyPath: "id" },           // single row id:"app"
  exercises: { keyPath: "name" },
  gyms: { keyPath: "name" },
  tracks: { keyPath: "exerciseName" },
  sessions: { keyPath: "id", autoIncrement: true },
  bodyweight: { keyPath: "id", autoIncrement: true },
  checkins: { keyPath: "id", autoIncrement: true },
  milestones: { keyPath: "id", autoIncrement: true },
  programs: { keyPath: "id", autoIncrement: true },
  checkpoints: { keyPath: "id", autoIncrement: true },
  coachingDecisions: { keyPath: "id" },
  // V7: typed calendar spans (deload/rest/away/activeRecovery). Portable
  // UUID keys so an interval survives backup restore with its identity.
  intervals: { keyPath: "id" },
};

let _db = null;
let _opening = null;
function open() {
  if (_db) return Promise.resolve(_db);
  if (_opening) return _opening;
  _opening = new Promise((resolve, reject) => {
    const req = indexedDB.open(DB_NAME, DB_VERSION);
    let settled = false;
    const fail = (error) => {
      if (settled) return;
      settled = true;
      _opening = null;
      reject(error);
    };
    req.onupgradeneeded = (event) => {
      const db = req.result;
      for (const [name, opts] of Object.entries(STORES)) {
        if (!db.objectStoreNames.contains(name)) db.createObjectStore(name, opts);
      }
      if (event.oldVersion < 4) migrateToV4(req.transaction);
      else if (event.oldVersion < 6) migrateToV6(req.transaction);
      if (event.oldVersion < 5) migrateToV5(req.result);
      if (event.oldVersion < 8) migrateToV8(req.transaction);
      // Older upgraders already rewrite these stores. Do not race their
      // cursor writes with a second pass holding pre-normalized documents.
      if (event.oldVersion === 8) migrateToV9(req.transaction);
      // No older upgrader rewrites gyms, so every pre-V10 store takes this pass.
      if (event.oldVersion < 10) migrateToV10(req.transaction);
      // Pre-V8 upgrades already normalize exercises; avoid competing cursor
      // writes. V8–V10 need just the new user-owned favorite default.
      if (event.oldVersion >= 8 && event.oldVersion < 11) migrateToV11(req.transaction);
    };
    req.onsuccess = () => {
      if (settled) { req.result.close(); return; }
      settled = true;
      const db = req.result;
      db.onversionchange = () => {
        db.close();
        if (_db === db) _db = null;
      };
      db.onclose = () => { if (_db === db) _db = null; };
      _db = db;
      _opening = null;
      resolve(db);
    };
    req.onblocked = () => fail(new Error("Cadence storage is open in another tab. Close it and retry."));
    req.onerror = () => fail(req.error || new Error("Couldn't open Cadence storage."));
  });
  return _opening;
}

/// IndexedDB V4 preserves every V3 document and only adds migration-safe
/// defaults. Historical sets keep nil planned snapshots rather than having a
/// current program retroactively assigned to them.
function migrateToV9(transaction) {
  for (const [name,field] of [["programs","tfhPolicy"],["sessions","tfhPolicyId"]]) {
    const store = transaction.objectStore(name);
    store.openCursor().onsuccess = e => {
      const cursor = e.target.result;
      if (!cursor) return;
      // Additive opt-in only. Old records never become TFH evidence.
      cursor.update({...cursor.value,[field]:cursor.value[field] ?? null});
      cursor.continue();
    };
  }
}

// V11 (#63): a missing favorite becomes false, preserving all other fields.
function migrateToV11(transaction) {
  transaction.objectStore("exercises").openCursor().onsuccess = (event) => {
    const cursor = event.target.result;
    if (!cursor) return;
    cursor.update({ ...cursor.value, isFavorite: cursor.value.isFavorite === true });
    cursor.continue();
  };
}

// V10 (#55): each gym records its plate theme. A gym that predates themes
// takes the one its enabled inventory implies (single-unit → that unit's
// plainest real set, mixed or empty → custom), exactly once, in the upgrade
// transaction. Mirrors native Seeder.inferLegacyGymPlateThemes.
function migrateToV10(transaction) {
  transaction.objectStore("gyms").openCursor().onsuccess = (event) => {
    const cursor = event.target.result;
    if (!cursor) return;
    const gym = cursor.value;
    if (!isPlateThemeID(gym.plateTheme)) {
      const units = (gym.plateToggles || []).filter((t) => t.enabled).map((t) => t.unit);
      cursor.update({ ...gym, plateTheme: inferredPlateTheme(units) });
    }
    cursor.continue();
  };
}

function migrateToV4(transaction) {
  const rewrite = (storeName, transform) => {
    const store = transaction.objectStore(storeName);
    store.openCursor().onsuccess = (event) => {
      const cursor = event.target.result;
      if (!cursor) return;
      cursor.update(transform(cursor.value));
      cursor.continue();
    };
  };
  rewrite("exercises", normalizeExercise);
  rewrite("programs", normalizeProgram);
  rewrite("sessions", normalizeSession);
}

// V8 (schema V11, epic #155 Stage 2): stable portable identity. The name
// keys stay untouched — this only persists derived ids (and a unique byId
// index on exercises) so joins and backups can carry identity. Idempotent:
// records that already hold a portable id are rewritten unchanged.
function migrateToV8(transaction) {
  const rewrite = (storeName, transform) => {
    const store = transaction.objectStore(storeName);
    store.openCursor().onsuccess = (event) => {
      const cursor = event.target.result;
      if (!cursor) return;
      cursor.update(transform(cursor.value));
      cursor.continue();
    };
  };
  const derive = (name) => (name ? C.exerciseLegacyID(name) : null);
  const exercises = transaction.objectStore("exercises");
  if (!exercises.indexNames.contains("byId")) exercises.createIndex("byId", "id", { unique: true });
  rewrite("exercises", normalizeExercise);
  rewrite("programs", normalizeProgram);
  rewrite("sessions", (session) => ({
    ...session,
    programTemplateId: session.programTemplateId || null,
    exercises: (session.exercises || []).map((entry) => ({
      ...entry,
      exerciseId: isPortableUUID(entry.exerciseId) ? entry.exerciseId : derive(entry.exerciseName),
    })),
  }));
  rewrite("tracks", (track) => ({
    ...track,
    exerciseId: isPortableUUID(track.exerciseId) ? track.exerciseId : derive(track.exerciseName),
  }));
  rewrite("milestones", (milestone) => ({
    ...milestone,
    exerciseId: isPortableUUID(milestone.exerciseId) ? milestone.exerciseId : derive(milestone.exerciseName),
  }));
}

// V5 retires protein logging. The store is deleted outright rather than left
// orphaned: serving-level logging only works with a real meal-entry surface,
// which this app will never have, so keeping a store nothing writes to would
// just be a place for stale rows to sit. Protein is advisory now — see
// core.js proteinSummary. `settings.proteinTargetGrams` goes with it and is
// dropped by normalizeSettings; `birthYear` replaces it.
function migrateToV5(db) {
  if (db.objectStoreNames.contains("protein")) db.deleteObjectStore("protein");
}

// V6 adds only explicit program semantics. A legacy program remains exactly
// as permissive as before (`any` equipment), and an unlabelled day remains
// neutral (`general`). Older-than-V4 stores already pass through the current
// normalizeProgram in migrateToV4, so they must not be cursor-rewritten twice.
function migrateToV6(transaction) {
  const store = transaction.objectStore("programs");
  store.openCursor().onsuccess = (event) => {
    const cursor = event.target.result;
    if (!cursor) return;
    cursor.update(normalizeProgram(cursor.value));
    cursor.continue();
  };
}

// One transaction over one or more stores. fn receives a store getter and is
// queued synchronously; a synchronous throw (e.g. put() on a bad record) or a
// rejection aborts the WHOLE transaction — queued writes must never
// auto-commit around a failure.
export function runAll(stores, mode, fn) {
  return open().then((db) => {
    let tx;
    try {
      tx = db.transaction(stores, mode);
    } catch (error) {
      // Safari can retain a cached connection after suspending the PWA. A
      // failure to CREATE the transaction is safe to retry; a transaction
      // that already started is never replayed.
      if (error?.name === "InvalidStateError" && _db === db) {
        db.close(); _db = null;
        return open().then((fresh) => runTransaction(fresh, stores, mode, fn));
      }
      throw error;
    }
    return runTransaction(db, stores, mode, fn, tx);
  });
}
function runTransaction(db, stores, mode, fn, existingTransaction = null) {
  return new Promise((resolve, reject) => {
    const tx = existingTransaction || db.transaction(stores, mode);
    let out;
    tx.oncomplete = () => resolve(out);
    tx.onerror = () => reject(tx.error);
    tx.onabort = () => reject(tx.error || new Error("transaction aborted"));
    const abort = (e) => { try { tx.abort(); } catch { /* already aborting */ } reject(e); };
    try {
      Promise.resolve(fn((name) => tx.objectStore(name))).then((v) => { out = v; }, abort);
    } catch (e) { abort(e); }
  });
}
function run(store, mode, fn) { return runAll([store], mode, (os) => fn(os(store))); }
const reqP = (r) => new Promise((res, rej) => { r.onsuccess = () => res(r.result); r.onerror = () => rej(r.error); });

const getAll = (store) => run(store, "readonly", (os) => reqP(os.getAll()));
const get = (store, key) => run(store, "readonly", (os) => reqP(os.get(key)));
const put = (store, value) => run(store, "readwrite", (os) => reqP(os.put(value)));
const del = (store, key) => run(store, "readwrite", (os) => reqP(os.delete(key)));
const clear = (store) => run(store, "readwrite", (os) => reqP(os.clear()));

// Deterministic UUID-shaped migration IDs keep fixture exports reproducible.
// Once written they never follow a later rename. Imported v2 IDs win. The
// algorithm now lives in core.js (mirrored by CadenceCore StableID) so both
// clients derive identical ids.
const stableID = C.stableID;
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const isPortableUUID = (value) => typeof value === "string" && UUID_RE.test(value);
const EQUIPMENT_POLICIES = ["any", "freeWeightsOnly"];
const DAY_TRAINING_INTENTS = ["general", "heavy", "volume", "technique", "explosive"];
const normalizeProgram = (p) => {
  const uuid = isPortableUUID(p.uuid) ? p.uuid : (isPortableUUID(p.id) ? p.id : stableID(`program:${p.name}`));
  // Day orders are preserved VERBATIM. Renumbering them to a contiguous
  // 0..n-1 would be tidier, but a day's order is the identity that every
  // session's programTag.dayIndex refers to, and this runs on every save with
  // no access to those sessions — renumbering here would leave already-banked
  // sessions unable to resume and would misattribute their work to the wrong
  // day in history and coaching. Gaps are handled where they matter instead,
  // by core scheduleAdvance walking real order values.
  return {
    ...p,
    uuid,
    equipmentPolicy: EQUIPMENT_POLICIES.includes(p.equipmentPolicy) ? p.equipmentPolicy : "any",
    coachEnabled: p.coachEnabled !== false,
    reliableHistoryStart: p.reliableHistoryStart || null,
    preferredSessionSpacingDays: Number.isInteger(p.preferredSessionSpacingDays) ? p.preferredSessionSpacingDays : 3,
    maximumAddedSetsPerRotation: Number.isInteger(p.maximumAddedSetsPerRotation) ? p.maximumAddedSetsPerRotation : 6,
    days: (p.days || []).map((day, dayIndex) => normalizeDaySlotOrders({
      ...day,
      trainingIntent: DAY_TRAINING_INTENTS.includes(day.trainingIntent) ? day.trainingIntent : "general",
      lifts: (day.lifts || []).map((lift, slotIndex) => ({
        ...lift,
        id: isPortableUUID(lift.id) ? lift.id : stableID(`slot:${uuid}:day:${day.order ?? dayIndex}:lift:${slotIndex}`),
        exerciseId: isPortableUUID(lift.exerciseId) ? lift.exerciseId : C.exerciseLegacyID(lift.exerciseName),
        order: Number.isInteger(lift.order) ? lift.order : slotIndex,
        prescription: lift.prescription || "automatic",
        warmupPolicy: lift.warmupPolicy || "automatic",
        loadOffsetLb: Number.isFinite(lift.loadOffsetLb) ? lift.loadOffsetLb : 0,
        peakOffsetLb: Number.isFinite(lift.peakOffsetLb) ? lift.peakOffsetLb : 0,
        deloadMultiplier: Number.isFinite(lift.deloadMultiplier) ? lift.deloadMultiplier : 0.775,
        doubleProgressionSets: Number.isInteger(lift.doubleProgressionSets) ? lift.doubleProgressionSets : 3,
        minimumReps: Number.isInteger(lift.minimumReps) ? lift.minimumReps : 5,
        maximumReps: Number.isInteger(lift.maximumReps) ? lift.maximumReps : 8,
        currentReps: Number.isInteger(lift.currentReps) ? lift.currentReps : 5,
        peakSingleEnabled: !!lift.peakSingleEnabled,
        lastPeakSingleLb: Number.isFinite(lift.lastPeakSingleLb) ? lift.lastPeakSingleLb : 0,
        peakSingleIncrementLb: Number.isFinite(lift.peakSingleIncrementLb) ? lift.peakSingleIncrementLb : 5,
        phasePrimerEnabled: lift.phasePrimerEnabled !== false,
        dropIncrementLb: Number.isFinite(lift.dropIncrementLb) ? lift.dropIncrementLb : 0,
        capacityManaged: lift.capacityManaged !== false,
        maximumSets: Number.isInteger(lift.maximumSets) ? lift.maximumSets : 6,
      })),
      accessories: (day.accessories || []).map((accessory, slotIndex) => ({
        ...accessory,
        id: isPortableUUID(accessory.id) ? accessory.id : stableID(`slot:${uuid}:day:${day.order ?? dayIndex}:accessory:${slotIndex}`),
        exerciseId: isPortableUUID(accessory.exerciseId) ? accessory.exerciseId : C.exerciseLegacyID(accessory.exerciseName),
        order: Number.isInteger(accessory.order) ? accessory.order : slotIndex,
        targetSeconds: Number.isInteger(accessory.targetSeconds) ? accessory.targetSeconds : 30,
        durationStepSeconds: Number.isInteger(accessory.durationStepSeconds) ? accessory.durationStepSeconds : 5,
        capacityManaged: accessory.capacityManaged !== false,
        maximumSets: Number.isInteger(accessory.maximumSets) ? accessory.maximumSets : 6,
        conditioningEffort: accessory.conditioningEffort || "easy",
        targetRPE: Number.isInteger(accessory.targetRPE) ? accessory.targetRPE : 0,
      })),
    })),
  };
};
// An all-tied day predates authored slot ordering: an explicitly tied file
// imported before the authored-order fix (pre-#69 native exports carried
// order 0 on every slot), or a degenerate editor sequence. The tie holds no
// information, so array position — the authored sequence — is stamped, per
// kind, exactly as the importers do. Distinct and partially tied orders are
// the author's numbers and pass through verbatim (core authoredSlotOrders).
const normalizeDaySlotOrders = (day) => {
  C.authoredSlotOrders(day.lifts.map((lift) => lift.order))
    .forEach((order, i) => { day.lifts[i].order = order; });
  C.authoredSlotOrders(day.accessories.map((accessory) => accessory.order))
    .forEach((order, i) => { day.accessories[i].order = order; });
  return day;
};
// Detects that normalization repaired a resident store's slot orders, so
// Programs.all persists the repair once instead of re-deriving it per read.
const slotOrdersRepaired = (raw, normalized) => (raw.days || []).some((day, dayIndex) =>
  ["lifts", "accessories"].some((kind) => (day[kind] || []).some((slot, slotIndex) =>
    slot.order !== normalized.days[dayIndex][kind][slotIndex].order)));
const normalizeGym = (g) => ({
  ...g,
  id: isPortableUUID(g.id) ? g.id : stableID(`gym:${g.name}`),
  collarWeightLb: Number.isFinite(g.collarWeightLb) ? Math.max(0, g.collarWeightLb) : 0,
  loadingPolicy: C.LOADING_POLICIES.includes(g.loadingPolicy) ? g.loadingPolicy : "closest",
  plateTheme: isPlateThemeID(g.plateTheme) ? g.plateTheme : "custom",
});
const hasPortableProgramSlots = (program) => (program.days || []).every((day) =>
  [...(day.lifts || []), ...(day.accessories || [])].every((slot) => isPortableUUID(slot.id)));
const normalizeSession = (session) => ({
  ...session,
  completedAt: session.completedAt || null,
  exercises: (session.exercises || []).map((exercise) => ({
    ...exercise,
    targetWeightLb: exercise.targetWeightLb ?? null,
    plannedDurationSeconds: exercise.plannedDurationSeconds ?? null,
    fallbackWeightLb: exercise.fallbackWeightLb ?? null,
    prescriptionStyle: exercise.prescriptionStyle || null,
    sets: (exercise.sets || []).map((set) => ({
      ...set,
      // Pre-v2 completed history is known performed work. An open record is
      // ambiguous, so it migrates conservatively as planned.
      status: C.resolveSetStatus(set.status, !!session.isCompleted),
      flags: C.normalizedSetFlags(C.setQuality(set.flags), (set.flags || []).includes("stopped early"), C.setRIR(set.flags)),
      bodyFlagSite: normalizeBodySite(set.bodyFlagSite),
      targetWeightLb: set.targetWeightLb ?? null,
      plannedWeightLb: set.plannedWeightLb ?? null,
      plannedReps: set.plannedReps ?? null,
      plannedDurationSeconds: set.plannedDurationSeconds ?? null,
      prescriptionBlock: C.resolvedPrescriptionBlock(set),
    })),
  })),
});

const normalizeExercise = (exercise) => ({
  ...exercise,
  isFavorite: exercise.isFavorite === true,
  // Schema V11 identity: a portable id already present (v11 backup, a
  // user-created exercise's random UUID) is kept; anything else derives the
  // deterministic legacy id from the name — identical on both clients.
  id: isPortableUUID(exercise.id) ? exercise.id : C.exerciseLegacyID(exercise.name),
  movementPattern: C.MOVEMENT_PATTERNS.includes(exercise.movementPattern)
    ? exercise.movementPattern : C.movementPattern(exercise.name, exercise.movementGroup),
  secondaryMovementPattern: C.MOVEMENT_PATTERNS.includes(exercise.secondaryMovementPattern)
    ? exercise.secondaryMovementPattern : null,
  aliases: Array.isArray(exercise.aliases) ? exercise.aliases : [],
  strategyTags: Array.isArray(exercise.strategyTags) ? exercise.strategyTags : [],
  gateStatus: C.exerciseGateStatus(exercise),
  gateSite: normalizeBodySite(exercise.gateSite),
  reEntryCriteria: Array.isArray(exercise.reEntryCriteria) ? exercise.reEntryCriteria : [],
  completedReEntryCriteria: Array.isArray(exercise.completedReEntryCriteria) ? exercise.completedReEntryCriteria : [],
  reEntryTestWeightLb: Number.isFinite(exercise.reEntryTestWeightLb) ? exercise.reEntryTestWeightLb : 0,
  reEntryTestSets: Number.isInteger(exercise.reEntryTestSets) ? exercise.reEntryTestSets : 3,
  reEntryTestReps: Number.isInteger(exercise.reEntryTestReps) ? exercise.reEntryTestReps : 5,
  // The plate denomination this lift's STATION stocks; null = the gym
  // inventory, exactly what every lift did before stations existed (v8).
  stationDenomination: ["lb", "kg"].includes(exercise.stationDenomination)
    ? exercise.stationDenomination : null,
});

// ---- Date helpers ----
export const iso = (d) => (d instanceof Date ? d : new Date(d)).toISOString();
// The one spelling of "which local calendar day is this" — zero-padded
// ISO-style (en-CA), the same shape the gym-tag stamp stores. The previous
// hand-rolled version used the 0-BASED month and no padding, so any adopter
// would have minted keys that never matched the stamp.
export const localDayKey = (d) => (d instanceof Date ? d : new Date(d)).toLocaleDateString("en-CA");
// `isToday` went with the protein tracker — it had no other caller.

// ---- Settings ----
// get/save both run normalizeSettings, so every consumer sees a COMPLETE
// nested `rest` object (no view-side re-merging) and the legacy flat
// accessoryRestSeconds mirror stays in sync for old exports.
export const Settings = {
  async get() {
    let s = await get("settings", "app");
    if (!s) { s = { id: "app", ...defaultSettings() }; await put("settings", s); }
    return normalizeSettings(s);
  },
  save: (s) => put("settings", { ...normalizeSettings(s), id: "app" }),
};
function defaultSettings() {
  return {
    unitDisplay: "lbPrimary",
    theme: "carbon",
    birthYear: 0,
    accessoryRestSeconds: 90, // legacy — superseded by rest.accessorySeconds, kept for old exports
    // Five configurable rest buckets (seconds) — the shared core defaults,
    // spread so the seed can never drift from C.REST_DEFAULTS / RestConfig.
    rest: { ...C.REST_DEFAULTS },
    autoStartRest: false, // manual start by default — auto lies if you rested first
    haptics: true,
    gymTagFirstLaunchOfDay: false,
    loadSemanticsMigrated: false,
    // Fresh installs seed a stamp-free library — nothing to migrate (see
    // RETIRED_REST_STAMPS). Absent on pre-bucket stores, so they get the
    // one-shot clear in syncLibrary.
    restSeedStampsCleared: true,
    // Fresh installs seed vertical pulling as Main already — nothing to
    // promote. Absent on older stores, so they get the one-shot in syncLibrary.
    verticalPullMainsPromoted: true,
    seededAt: null,
  };
}

// ---- Repositories ----
export const Exercises = {
  async all() {
    return (await getAll("exercises")).map((exercise) => normalizeExercise({
      ...exercise, watchSite: normalizeBodySite(exercise.watchSite),
    }));
  },
  async byName(name) {
    const exercise = await get("exercises", name);
    return exercise ? normalizeExercise({ ...exercise, watchSite: normalizeBodySite(exercise.watchSite) }) : null;
  },
  save(exercise) {
    const value = normalizeExercise({ ...exercise, watchSite: normalizeBodySite(exercise.watchSite) });
    return run("exercises", "readwrite", async (os) => {
      const [existing, target] = await Promise.all([
        reqP(os.index("byId").get(value.id)), reqP(os.get(value.name)),
      ]);
      if (target && target.id !== value.id) throw new Error(`An exercise named ${value.name} already exists.`);
      // Names are store keys; portable identity survives a rename. Delete and
      // put share a transaction so a failed write retains the old definition.
      if (existing && existing.name !== value.name) os.delete(existing.name);
      return reqP(os.put(value));
    });
  },
};
export const Gyms = {
  async all() {
    const all = await getAll("gyms");
    const normalized = all.map(normalizeGym);
    await Promise.all(normalized.filter((g, i) => g.id !== all[i].id).map((g) => put("gyms", g)));
    return normalized;
  },
  save: (g) => put("gyms", normalizeGym(g)),
  del: (name) => del("gyms", name),
  async default() { const all = await Gyms.all(); return all.find((g) => g.isDefault) || all[0] || null; },
  async resolve(id, name) { const all = await Gyms.all(); return all.find((g) => g.id === id) || all.find((g) => g.name === name) || all.find((g) => g.isDefault) || all[0] || null; },
};
export const Tracks = {
  all: () => getAll("tracks"),
  byName: (n) => get("tracks", n),
  save: (t) => put("tracks", t),
};
export const Sessions = {
  async all() { return (await getAll("sessions")).map(normalizeSession); },
  async get(id) { const session = await get("sessions", id); return session ? normalizeSession(session) : null; },
  save: (s) => { C.tfhValidateSession(s); return put("sessions", normalizeSession(s)); },
  // A delayed picker must not replace edits saved by another logger. Compare
  // the whole normalized snapshot and put within one read/write transaction.
  // The logger sorts on render, so storage order alone is not an edit.
  saveIfCurrent(session, expected) {
    C.tfhValidateSession(session);
    const next = normalizeSession(session);
    const snapshot = (value) => {
      const normalized = normalizeSession(value);
      normalized.exercises.sort((a, b) => a.order - b.order);
      for (const entry of normalized.exercises) entry.sets.sort((a, b) => a.order - b.order);
      return JSON.stringify(normalized);
    };
    const before = snapshot(expected);
    return run("sessions", "readwrite", (store) => new Promise((resolve, reject) => {
      const read = store.get(next.id);
      read.onerror = () => reject(read.error);
      read.onsuccess = () => {
        try {
          if (!read.result || read.result.isCompleted || snapshot(read.result) !== before) {
            reject(new Error("The workout changed in another window. Check the saved workout and try again."));
            return;
          }
          reqP(store.put(next)).then(resolve, reject);
        } catch (error) { reject(error); }
      };
    }));
  },
  // Deleting a session drops its durable stopwatch record here, at the one
  // choke point every deletion path flows through — a leftover record would
  // resurrect the discarded stopwatch onto whatever session reuses the id
  // (backups and restores preserve ids). Ownership-checked: another
  // session's running clock is never touched.
  del: async (id) => { await del("sessions", id); clearClockRecord(id); },
  // The banked-correction boundary (epic #155 Stage 0): apply every buffered
  // correction through the shared rule, then persist the session in one
  // write. Mirrors native SessionCorrectionService. Deliberately does NOT
  // re-run bank-time grading, milestones, or program advancement — that
  // reconciliation is Stage 6; charts, exports, recalls, and prior-best
  // evidence read the canonical sets and follow the correction on their own.
  async applyCorrections(session, entries) {
    for (const { set, correction } of entries || []) {
      Object.assign(set, C.correctedSetValues(set, correction));
    }
    await Sessions.save(session);
  },
  async openAll() { const all = await Sessions.all(); return all.filter((s) => !s.isCompleted).sort((a, b) => new Date(b.date) - new Date(a.date)); },
  async open() { const all = await Sessions.all(); return all.filter((s) => !s.isCompleted).sort((a, b) => new Date(b.date) - new Date(a.date))[0] || null; },
  async completed() { const all = await Sessions.all(); return all.filter((s) => s.isCompleted).sort((a, b) => new Date(b.date) - new Date(a.date)); },
};
export const Bodyweight = {
  all: () => getAll("bodyweight"),
  add: (e) => put("bodyweight", e),
  del: (id) => del("bodyweight", id),
};
export const Checkins = {
  async all() {
    return (await getAll("checkins")).map((entry) => ({
      ...entry, site: normalizeBodySite(entry.site),
    }));
  },
  add: (c) => put("checkins", { ...c, site: normalizeBodySite(c.site) }),
};
export const Milestones = {
  all: () => getAll("milestones"),
  add: (m) => put("milestones", m),
  del: (id) => del("milestones", id),
};
export const CoachingDecisions = {
  all: () => getAll("coachingDecisions"),
  save: (decision) => put("coachingDecisions", decision),
  del: (id) => del("coachingDecisions", id),
};
// Typed calendar spans. Kind vocabulary is core-owned
// (C.TRAINING_INTERVAL_KINDS); inclusive day-granular ISO date bounds; the
// entry affordance (days count vs date range) is remembered so editing
// reopens in the shape it was created with. Mirrors native TrainingInterval.
export function normalizeInterval(interval) {
  const kind = C.TRAINING_INTERVAL_KINDS.includes(interval?.kind) ? interval.kind : "rest";
  const startDate = interval?.startDate || iso(new Date());
  const endDate = interval?.endDate && interval.endDate >= startDate ? interval.endDate : startDate;
  return {
    id: isPortableUUID(interval?.id) ? interval.id : crypto.randomUUID(),
    kind, startDate, endDate,
    enteredAsDays: interval?.enteredAsDays !== false,
    note: interval?.note || "",
    programId: interval?.programId || null,
    createdAt: interval?.createdAt || iso(new Date()),
  };
}
export const Intervals = {
  async all() {
    return (await getAll("intervals")).map(normalizeInterval)
      .sort((a, b) => (a.startDate < b.startDate ? -1 : a.startDate > b.startDate ? 1 : 0));
  },
  save: (interval) => put("intervals", normalizeInterval(interval)),
  del: (id) => del("intervals", id),
};
// The engine-facing snapshot shape: inclusive day-bounded epoch millis so the
// shared core stays pure number math (start-of-day local → end-of-day local).
export function intervalSnapshots(intervals) {
  return (intervals || []).map((interval) => ({
    kind: interval.kind,
    startMs: new Date(`${interval.startDate}T00:00:00`).getTime(),
    endMs: new Date(`${interval.endDate}T23:59:59.999`).getTime(),
  }));
}
export const Programs = {
  async all() {
    const all = await getAll("programs");
    const normalized = all.map(normalizeProgram);
    await Promise.all(normalized.filter((p, i) => p.uuid !== all[i].uuid || !hasPortableProgramSlots(all[i]) || slotOrdersRepaired(all[i], p)).map((p) => put("programs", p)));
    return normalized;
  },
  get: (id) => get("programs", id),
  save: (p) => { C.tfhValidateProgram(p); return put("programs", normalizeProgram(p)); },
  saveWithDecision: (p, decision) => {
    const normalized = normalizeProgram(p);
    return runAll(["programs", "coachingDecisions"], "readwrite", (os) => {
      // Queue the key-bearing audit record first. An invalid/missing decision
      // ID then throws before any program write has even been requested.
      const decisionRequest = os("coachingDecisions").put(decision);
      let programRequest;
      try { programRequest = os("programs").put(normalized); }
      catch (error) {
        // The transaction abort below will fail the already queued request;
        // consume that event so a synchronous program-key error cannot leak an
        // unhandled rejection in browsers or fake-indexeddb.
        decisionRequest.onerror = () => {};
        throw error;
      }
      return Promise.all([reqP(programRequest), reqP(decisionRequest)]);
    });
  },
  // Activation is exclusive, so every changed flag lands in ONE transaction:
  // a failed write aborts all of them instead of leaving no program active
  // (or two). Request callbacks, not awaits, keep the transaction alive
  // between the read and the writes. Mirrors native ProgramActivationService.
  setActive: (id) => runAll(["programs"], "readwrite", (os) => new Promise((resolve, reject) => {
    const store = os("programs");
    const read = store.getAll();
    read.onerror = () => reject(read.error);
    read.onsuccess = () => {
      const writes = [];
      try {
        if (!read.result.some((program) => program.id === id)) throw new Error("Program not found");
        for (const program of read.result) {
          const want = program.id === id;
          if (program.isActive === want) continue;
          const next = { ...program, isActive: want };
          C.tfhValidateProgram(next);
          writes.push(reqP(store.put(normalizeProgram(next))));
        }
        Promise.all(writes).then(resolve, reject);
      } catch (error) {
        // The abort fails every already queued put; consume those so a
        // synchronous write error cannot surface as an unhandled rejection.
        for (const write of writes) write.catch(() => {});
        reject(error);
      }
    };
  })),
  del: (id) => del("programs", id),
  async active() { const all = await Programs.all(); return all.find((p) => p.isActive) || all[0] || null; },
  async byStableId(id) { const all = await Programs.all(); return all.find((p) => p.uuid === id || p.id === id) || null; },
};

// ---- Session helpers (working with embedded docs) ----
export function topSet(sessionExercise) {
  const working = sessionExercise.sets.filter((s) => !s.isWarmup && s.status === "completed");
  return working.reduce((best, s) => (!best || s.weightLb > best.weightLb ? s : best), null);
}
export function workingVolume(sessionExercise, exercise = null) {
  // A carried pack is not tonnage: 20 lb for three miles is not 20 lb of
  // volume. Conditioning never reached this number until loaded carries
  // began storing a weight instead of a forced zero. The library TYPE
  // decides first (a conditioning movement contributes nothing even when a
  // set carries plain weight×reps data); the per-set DATA still excludes a
  // cardio set whose library entry is gone, so restored history behaves.
  // Mirrors native SessionExercise.workingVolumeLb.
  if (exercise?.type === "conditioning") return 0;
  // [INV-CARRY-LOGS-DISTANCE] A distance carry is excluded like a ruck: its
  // load × yards is compared only with other carries, never summed as tonnage.
  return sessionExercise.sets.filter((s) => !s.isWarmup && s.status === "completed")
    .filter(C.countsTowardTonnage)
    .reduce((sum, set) => sum + (C.loadVolume(set) ?? 0), 0);
}
// Session→program linkage, spelled once. The name fallback exists ONLY for
// ID-less legacy tags: a tag carrying a non-nil programId belongs to that
// program and no other — a deleted program's sessions must never be attributed
// to a later program that reuses the display name. Programs carry both a
// legacy numeric id and a portable uuid, so either identifies the program.
// Mirrors native WorkoutSession.belongs(to:).
export function sessionBelongsToProgram(session, program) {
  const tag = session.programTag;
  if (!tag) return false;
  if (tag.programId != null) return tag.programId === program.uuid || tag.programId === program.id;
  return tag.programName === program.name;
}
// ---- Seeding ----
export async function ensureSeeded() {
  const s = await Settings.get();
  if (s.seededAt) return;
  const [existingExercises, existingGyms] = await Promise.all([getAll("exercises"), getAll("gyms")]);
  const exerciseNames = new Set(existingExercises.map((exercise) => exercise.name));
  await runAll(["exercises", "gyms", "settings"], "readwrite", (os) => {
    // A missing seed stamp must never be an excuse to erase user-owned data.
    // Add only absent reference records and leave every mutable store intact.
    for (const exercise of SEED.exercises) {
      if (!exerciseNames.has(exercise.name)) os("exercises").put(normalizeExercise(exercise));
    }
    if (!existingGyms.length) for (const gym of SEED.gyms) os("gyms").put(gym);
    os("settings").put({ ...normalizeSettings(s), seededAt: iso(new Date()), id: "app" });
  });
}

// name → the defaultRestSeconds the pre-bucket seeds stamped on every record
// (values that merely duplicated the rest buckets and are now 0 in seed.js).
// Deliberate deviations (180/120/60 accessories) are NOT here — they stay
// per-exercise. Mirror of Seeder.retiredRestStamps.
// Names the seed shipped as accessories and now ships as main lifts.
// "Assisted Pull-up" is deliberately absent — it is a regression toward a
// pull-up whose progression runs backwards. Mirror of
// Seeder.verticalPullPromotions.
const VERTICAL_PULL_PROMOTIONS = ["Pull-ups", "Chin-ups"];

const RETIRED_REST_STAMPS = {
  Deadlift: 300, "Back Squat": 300, "Front Squat": 300, "Overhead Squat": 300,
  "Barbell Bench": 300, "Overhead Press": 300, "Push Press": 300, "Push Jerk": 300,
  "Split Jerk": 300, "Incline DB Press": 300, "Flat DB Press": 300,
  "Seated Upright DB Press": 300, "Overhead DB Press": 300,
  Snatch: 240, "Clean & Jerk": 240, Clean: 240, "Power Clean": 240, "Power Snatch": 240,
  "Turkish Get-up": 90, "Single-arm DB Row": 90, "Lat Pulldown": 90, "Chest-supported Row": 90,
  "Ring Row": 90, "Face Pulls": 90, "DB Curls": 90, "DB Overhead Triceps Extension": 90,
  "Walking Lunges": 90, "GHD Sit-up": 90, "KB Swing": 90, "KB Clean": 90, Dips: 90,
  // Template-declared exercises that carried the old blanket 90 default.
  "Back Extension": 90, "Hanging Knee Raise": 90,
};

// A released inverse-relationship bug could overwrite one program day's
// two-lift role matrix with an exact copy of a sibling day. Recover only that
// narrow corruption shape from the newest completed session already tagged
// for the affected day. Stable slots keep their IDs, exercises, bases, maxes,
// and progression state; only role/order are restored.
async function restoreMirroredProgramDayMatrices() {
  const [programs, sessions] = await Promise.all([Programs.all(), Sessions.completed()]);
  const matrix = (day) => (day.lifts || []).map((lift) => ({
    exerciseName: lift.exerciseName, role: lift.role,
  }));
  const signature = (entries) => [...entries]
    .map((entry) => `${entry.exerciseName}\u0000${entry.role}`).sort().join("\u0001");
  const names = (entries) => [...entries].map((entry) => entry.exerciseName).sort().join("\u0001");

  for (const program of programs) {
    const histories = sessions.filter((session) => sessionBelongsToProgram(session, program))
      .sort((left, right) => new Date(right.completedAt || right.date)
      - new Date(left.completedAt || left.date));
    let changed = false;

    for (const day of program.days || []) {
      const current = matrix(day);
      if (current.length !== 2 || new Set(current.map((entry) => entry.exerciseName)).size !== 2) continue;
      const currentSignature = signature(current);
      const mirrored = (program.days || []).some((sibling) => sibling !== day
        && signature(matrix(sibling)) === currentSignature);
      if (!mirrored) continue;

      for (const session of histories.filter((candidate) => candidate.programTag.dayIndex === day.order)) {
        const historical = (session.exercises || [])
          .filter((entry) => ["main", "complementary"].includes(entry.programRole))
          .sort((left, right) => (left.order ?? 0) - (right.order ?? 0))
          .map((entry) => ({ exerciseName: entry.exerciseName, role: entry.programRole }));
        if (historical.length !== 2 || names(historical) !== names(current)
          || new Set(historical.map((entry) => entry.role)).size !== 2
          || signature(historical) === currentSignature) continue;

        historical.forEach((entry, order) => {
          const lift = (day.lifts || []).find((candidate) => candidate.exerciseName === entry.exerciseName);
          if (lift) { lift.role = entry.role; lift.order = order; }
        });
        changed = true;
        break;
      }
    }
    if (changed) await Programs.save(program);
  }
}

// Idempotent library top-up, run every launch: adds any SEED exercises an
// already-seeded install is missing (new movements ship over time) and
// backfills movementGroup on older records — WITHOUT clobbering user edits to
// exercises that already exist (rest, shelved, watch site, etc.).
export async function syncLibrary() {
  // Early gym documents used [] for an inventory that had never been
  // initialized. Persist the standard rack so the editor is populated. A
  // nonempty/all-disabled list remains an intentional bar-only rack.
  for (const gym of await Gyms.all()) {
    if (!Array.isArray(gym.plateToggles) || !gym.plateToggles.length) {
      await Gyms.save({ ...gym, plateToggles: C.ALL_STANDARD.map((plate) => ({ ...plate, enabled: true })) });
    }
  }
  const have = new Map((await Exercises.all()).map((e) => [e.name, e]));
  for (const seed of SEED.exercises) {
    const cur = have.get(seed.name);
    if (!cur) { await put("exercises", normalizeExercise(seed)); continue; }
    let changed = false;
    if (!cur.movementGroup && seed.movementGroup) { cur.movementGroup = seed.movementGroup; changed = true; }
    if (!C.MOVEMENT_PATTERNS.includes(cur.movementPattern) && seed.movementPattern) { cur.movementPattern = seed.movementPattern; changed = true; }
    if (!cur.secondaryMovementPattern && seed.secondaryMovementPattern) { cur.secondaryMovementPattern = seed.secondaryMovementPattern; changed = true; }
    if (!(cur.aliases || []).length && (seed.aliases || []).length) { cur.aliases = seed.aliases; changed = true; }
    if (!(cur.strategyTags || []).length && (seed.strategyTags || []).length) { cur.strategyTags = seed.strategyTags; changed = true; }
    if (!C.LOAD_BASES.includes(cur.loadBasis)) { cur.loadBasis = seed.loadBasis; changed = true; }
    if (!(cur.implementCount > 0)) { cur.implementCount = seed.implementCount; changed = true; }
    if (changed) await put("exercises", cur);
  }
  await restoreMirroredProgramDayMatrices();
  // One-shot repair: old seeds stamped EVERY exercise with a rest, and the
  // per-exercise value wins over the buckets — so the rest settings (and the
  // complementary/accessory role timers) never applied to any seeded movement.
  // Clear values that still exactly equal the retired stamps; a value the user
  // changed no longer matches and is left alone.
  const settings = await Settings.get();
  if (!settings.restSeedStampsCleared) {
    for (const [name, stamp] of Object.entries(RETIRED_REST_STAMPS)) {
      const cur = have.get(name);
      if (cur && cur.defaultRestSeconds === stamp) { cur.defaultRestSeconds = 0; await put("exercises", cur); }
    }
    settings.restSeedStampsCleared = true;
    await Settings.save(settings);
  }

  // Vertical pulling became primary work, but the loop above only ever fills
  // BLANK fields — it never revisits a category — so an already-seeded store
  // would keep pull-ups as accessories forever and they would never reach the
  // Main-only chart picker. Mirror of Seeder.promoteVerticalPullMains: promote
  // only a row still marked exactly what the old seed wrote, and stamp it so a
  // category set back to Accessory on purpose is never overwritten.
  if (!settings.verticalPullMainsPromoted) {
    for (const name of VERTICAL_PULL_PROMOTIONS) {
      const cur = have.get(name);
      if (cur && cur.category === "Accessory") { cur.category = "Main"; await put("exercises", cur); }
    }
    settings.verticalPullMainsPromoted = true;
    await Settings.save(settings);
  }

  // One-time snapshot of legacy load meaning. Historical sets must keep the
  // interpretation they had at migration time even if the library definition
  // is edited later (for example, a cable entry changed from stack total to
  // per-handle).
  if (!settings.loadSemanticsMigrated) {
    const exerciseMap = new Map((await Exercises.all()).map((exercise) => [exercise.name, exercise]));
    const sessions = await Sessions.all();
    for (const session of sessions) {
      for (const entry of session.exercises || []) {
        const exercise = exerciseMap.get(entry.exerciseName);
        for (const set of entry.sets || []) {
          if (!C.LOAD_BASES.includes(set.loadBasis)) set.loadBasis = C.resolvedLoadBasis(exercise);
          if (!(set.implementCount > 0)) set.implementCount = C.resolvedImplementCount(exercise);
        }
      }
    }
    settings.loadSemanticsMigrated = true;
    await runAll(["sessions", "settings"], "readwrite", (os) => {
      for (const session of sessions) os("sessions").put(session);
      os("settings").put({ ...normalizeSettings(settings), id: "app" });
    });
  }
}

// ---- Export / Import ----
// The bundle is the Safari-eviction recovery path: it must round-trip ALL
// mutable state, not just the log — tracks (live per-lift progression), gyms
// (barcode image, plate inventory, default bar), the exercise library (rest,
// shelved, watch sites), and settings ride along with sessions.

// Authored slot order for the portable contracts: order field, ORDINAL name
// tiebreak (Swift tuple `<`), role-blind — role-first is a display rule, not
// part of the serialized sequence. Mirrors ProgramDay.authoredLifts.
const authoredExportSlots = (slots) => [...(slots || [])]
  .sort((a, b) => (a.order ?? 0) - (b.order ?? 0)
    || (String(a.exerciseName) < String(b.exerciseName) ? -1
      : String(a.exerciseName) > String(b.exerciseName) ? 1 : 0));

// v12 activity DTO — ONE spelling shared by export and import (like the
// programTag mappers), so a kind's facts can never drift between the two
// directions (INV-WOOD-WORK-ROUND-TRIPS).
const portableActivity = (a) => ({
  kind: a.kind,
  sessionRPE: a.sessionRPE ?? null,
  rounds: a.rounds ?? null,
  splitPieces: a.splitPieces ?? null,
  estimatedStrikes: a.estimatedStrikes ?? null,
  cordVolume: a.cordVolume ?? null,
});

export async function exportBundle() {
  const sessionFingerprint = (session) => JSON.stringify({
    date: iso(session.date), notes: session.notes || "", gym: session.gymName || "",
    program: session.programTag || null,
    exercises: (session.exercises || []).map((entry) => ({
      name: entry.exerciseName, role: entry.programRole || null,
      sets: (entry.sets || []).map((set) => [set.weightLb, set.reps, !!set.isWarmup]),
    })),
  });
  const portableSessionID = (session) => isPortableUUID(session.id)
    ? session.id : stableID(`session:${session.id ?? sessionFingerprint(session)}`);
  const [sessions, bodyweight, checkins, milestones, programs, tracks, gyms, exercises, settings, coachingDecisions, intervals] = await Promise.all([
    Sessions.all().then((all) => all.sort((a, b) => new Date(b.date) - new Date(a.date)
      || portableSessionID(a).localeCompare(portableSessionID(b)))),
    Bodyweight.all(), Checkins.all(), Milestones.all(), Programs.all(),
    Tracks.all(), Gyms.all(), Exercises.all(), Settings.get(), CoachingDecisions.all(),
    Intervals.all(),
  ]);
  const programsById = new Map(programs.flatMap((p) => [[p.id, p], [p.uuid, p]]));
  const programsByName = new Map(programs.map((p) => [p.name, p]));
  const gymsByName = new Map(gyms.map((g) => [g.name, g]));
  const exerciseByName = new Map(exercises.map((exercise) => [exercise.name, exercise]));
  const exportProgramTag = (tag) => {
    if (!tag) return null;
    const linked = programsById.get(tag.programId) || programsByName.get(tag.programName);
    const programName = tag.programName || linked?.name || null;
    const portableTagID = isPortableUUID(tag.programId) || String(tag.programId || "").startsWith("legacy:")
      ? tag.programId
      : linked?.uuid;
    const programId = portableTagID
      || (programName ? `legacy:${programName}` : null);
    if (!programName || !programId) return null; // orphaned local IDs are not portable linkage
    return {
      programId,
      programName,
      cycleNumber: tag.cycleNumber ?? null,
      week: tag.week ?? null,
      dayIndex: tag.dayIndex ?? null,
      planNames: tag.planNames || null,
    };
  };
  const { id: _settingsRowId, ...settingsOut } = settings; // strip the fixed row key
  return {
    schemaVersion: BACKUP_SCHEMA_VERSION,
    exportedAt: iso(new Date()),
    appVersion: "web",
    sessions: sessions.map((s) => ({
      id: portableSessionID(s),
      programTemplateId: s.programTemplateId || null,
      date: iso(s.date), notes: s.notes || "", gym: s.gymName || null,
      gymId: s.gymId || gymsByName.get(s.gymName)?.id || null, isCompleted: !!s.isCompleted,
      completedAt: s.completedAt || null,
      programTag: exportProgramTag(s.programTag),
      ...(s.tfhPolicyId != null ? {tfhPolicyId:s.tfhPolicyId,tfhContext:s.tfhContext ?? null,
        tfhExcludedFromProgression:s.tfhExcludedFromProgression ?? null} : {}),
      // v12 typed ad-hoc activity facts, emitted only when the session has
      // them (like flights): stamping the key onto every record would break
      // byte-stable re-export of older backups. Duration and implement load
      // stay on the canonical conditioning set.
      ...(s.activity ? { activity: portableActivity(s.activity) } : {}),
      exercises: (s.exercises || []).map((e) => ({
        name: e.exerciseName, exerciseId: e.exerciseId || null, notes: e.notes || "",
        phase: e.phase ? C.portablePhaseLabel(e.phase) : null,
        role: e.programRole || null,
        programSlotId: e.programSlotId || null,
        barId: e.barId || null,
        ...(e.barIdManual ? { barIdManual: true } : {}),
        plannedWeightLb: e.plannedWeightLb ?? null, targetWeightLb: e.targetWeightLb ?? null,
        plannedSets: e.plannedSets ?? null, plannedReps: e.plannedReps ?? null,
        plannedDurationSeconds: e.plannedDurationSeconds ?? null,
        fallbackWeightLb: e.fallbackWeightLb ?? null,
        prescriptionStyle: e.prescriptionStyle || null,
        ...(e.tfhAnchor != null ? {tfhAnchor:e.tfhAnchor} : {}),
        sets: (e.sets || []).map((x) => ({
          weightLb: x.weightLb, reps: x.reps,
          targetWeightLb: x.targetWeightLb ?? null, plannedWeightLb: x.plannedWeightLb ?? null,
          plannedReps: x.plannedReps ?? null, plannedDurationSeconds: x.plannedDurationSeconds ?? null,
          prescriptionBlock: C.resolvedPrescriptionBlock(x),
          isWarmup: !!x.isWarmup, isPerSide: !!x.isPerSide,
          status: x.status || (s.isCompleted ? "completed" : "planned"),
          loadBasis: C.LOAD_BASES.includes(x.loadBasis) ? x.loadBasis : C.resolvedLoadBasis(exerciseByName.get(e.exerciseName)),
          implementCount: x.implementCount || C.resolvedImplementCount(exerciseByName.get(e.exerciseName)),
          enteredUnit: x.enteredUnit || "lb",
          flags: x.flags || [], bodyFlagSite: normalizeBodySite(x.bodyFlagSite), bodyFlagNote: x.bodyFlagNote || null,
          durationSeconds: x.durationSeconds ?? null, distanceMiles: x.distanceMiles ?? null,
          // Keys emitted only when set (like revertToExerciseName): stamping
          // null onto every record would break byte-stable re-export of
          // pre-incline and pre-flights backups.
          ...(x.flights != null ? { flights: x.flights } : {}),
          ...(x.inclinePercent != null ? { inclinePercent: x.inclinePercent } : {}),
          autoregReason: x.autoregReason || null,
          ...(x.tfhBenchmark != null ? {tfhBenchmark:x.tfhBenchmark} : {}),
        })),
      })),
    })),
    bodyweight: bodyweight.map((b) => ({ date: iso(b.date), weightLb: b.weightLb, bodyFatPercent: b.bodyFatPercent ?? null, milestoneLabel: b.milestoneLabel || null })),
    checkIns: checkins.map((c) => ({ date: iso(c.date), site: normalizeBodySite(c.site), response: c.response, note: c.note || "" })),
    milestones: milestones.map((m) => ({ date: iso(m.date), exercise: m.exerciseName || null, exerciseId: m.exerciseId || null, kind: m.kind, label: m.label })),
    programs: programs.map((p) => ({
      ...(p.tfhPolicy != null ? {tfhPolicy:p.tfhPolicy} : {}),
      id: p.uuid, templateId: p.templateId || null, name: p.name, focus: p.focus, equipmentPolicy: p.equipmentPolicy,
      cycleNumber: p.cycleNumber, currentWeek: p.currentWeek,
      nextDayIndex: p.nextDayIndex, roundingLb: p.roundingLb, isActive: !!p.isActive,
      coachEnabled: p.coachEnabled !== false, reliableHistoryStart: p.reliableHistoryStart || null,
      preferredSessionSpacingDays: p.preferredSessionSpacingDays ?? 3,
      maximumAddedSetsPerRotation: p.maximumAddedSetsPerRotation ?? 6,
      // Authored order (order field, ordinal name tiebreak), not raw array
      // position: the editor reorders by mutating order fields only, and the
      // native exporter emits the same authored sequence — the two clients'
      // backups of one store must serialize the same bytes.
      days: [...(p.days || [])].sort((a, b) => (a.order ?? 0) - (b.order ?? 0)).map((d) => ({
        name: d.name, order: d.order, trainingIntent: d.trainingIntent,
        lifts: authoredExportSlots(d.lifts).map((l) => ({
          id: l.id, exerciseName: l.exerciseName, exerciseId: l.exerciseId || null, role: l.role, order: l.order ?? 0,
          prescription: l.prescription || "automatic", warmupPolicy: l.warmupPolicy || "automatic",
          loadOffsetLb: l.loadOffsetLb ?? 0, peakOffsetLb: l.peakOffsetLb ?? 0,
          deloadMultiplier: l.deloadMultiplier ?? 0.775,
          doubleProgressionSets: l.doubleProgressionSets ?? 3,
          minimumReps: l.minimumReps ?? 5, maximumReps: l.maximumReps ?? 8,
          currentReps: l.currentReps ?? 5,
          peakSingleEnabled: !!l.peakSingleEnabled, lastPeakSingleLb: l.lastPeakSingleLb ?? 0,
          peakSingleIncrementLb: l.peakSingleIncrementLb ?? 5,
          phasePrimerEnabled: l.phasePrimerEnabled !== false,
          dropIncrementLb: l.dropIncrementLb ?? 0,
          capacityManaged: l.capacityManaged !== false, maximumSets: l.maximumSets ?? 6,
          baseWeightLb: l.baseWeightLb, estimatedMaxLb: l.estimatedMaxLb,
          stallCount: l.stallCount || 0, lastIncrementLb: l.lastIncrementLb || 0,
          // Mid-cycle backup: the week-3 Peak stashes a pending result that is
          // applied at rollover — losing it turns the next rollover into a stall.
          pending: l.pending || null,
          // Cycle-scoped swap marker: losing it turns a temporary swap into a
          // permanent rename on restore. Key emitted only when set, so
          // marker-free exports (and the synthetic fixture) stay byte-stable.
          ...(l.revertToExerciseName ? { revertToExerciseName: l.revertToExerciseName } : {}),
        })),
        accessories: authoredExportSlots(d.accessories).map((a) => ({ id: a.id, exerciseName: a.exerciseName, exerciseId: a.exerciseId || null, order: a.order ?? 0, sets: a.sets, minReps: a.minReps, maxReps: a.maxReps, currentReps: a.currentReps, targetSeconds: a.targetSeconds ?? 30, durationStepSeconds: a.durationStepSeconds ?? 5, capacityManaged: a.capacityManaged !== false, maximumSets: a.maximumSets ?? 6, conditioningEffort: a.conditioningEffort || "easy", targetRPE: a.targetRPE ?? 0, weightLb: a.weightLb, incrementLb: a.incrementLb, stallCount: a.stallCount || 0, ...(a.revertToExerciseName ? { revertToExerciseName: a.revertToExerciseName } : {}) })),
      })),
    })),
    // V10: typed calendar spans. Inclusive day-granular dates; ids are
    // portable UUIDs so restore preserves identity.
    intervals: intervals.map((interval) => ({
      id: interval.id, kind: interval.kind,
      startDate: interval.startDate, endDate: interval.endDate,
      enteredAsDays: interval.enteredAsDays !== false,
      note: interval.note || "", programId: interval.programId || null,
    })),
    tracks, gyms: gyms.map(normalizeGym),
    exercises: exercises.map((exercise) => ({ ...exercise,
      loadBasis: C.resolvedLoadBasis(exercise), implementCount: C.backupImplementCount(exercise),
      watchSite: normalizeBodySite(exercise.watchSite), gateSite: normalizeBodySite(exercise.gateSite) })),
    settings: settingsOut,
    coachingDecisions: coachingDecisions.map((decision) => ({
      ...decision, date: iso(decision.date), programId: decision.programId || decision.programID,
      ruleId: decision.ruleId || decision.ruleID, recommendationId: decision.recommendationId || decision.recommendationID,
    })),
  };
}
export const exportJSON = async () => JSON.stringify(await exportBundle(), null, 2);

export async function exportCSV() {
  const sessions = await Sessions.completed();
  const head = ["date", "exercise", "set_index", "weight_lb", "weight_kg", "reps", "is_warmup", "status", "per_side", "load_basis", "implement_count", "flags", "body_flag_site", "body_flag_note", "autoreg_reason", "session_notes"];
  const esc = C.csvField; // formula-safe, shared with native CSVExport ([INV-CSV-NO-FORMULA])
  const rows = [head.join(",")];
  for (const s of sessions) {
    for (const e of s.exercises || []) {
      (e.sets || []).forEach((x, i) => {
        rows.push([
          iso(s.date), e.exerciseName, i, C.trim(x.weightLb), C.trim(C.kgFromLb(x.weightLb)), x.reps,
          x.isWarmup, x.status || "completed", x.isPerSide, x.loadBasis || "", x.implementCount || 1,
          (x.flags || []).join(";"), normalizeBodySite(x.bodyFlagSite) || "", x.bodyFlagNote || "",
          x.autoregReason || "", s.notes || "",
        ].map(esc).join(","));
      });
    }
  }
  return rows.join("\n");
}

// Three local recovery points protect against an accidental valid import or
// reset. They live beside the primary data, so they are NOT a substitute for a
// downloaded JSON backup when Safari evicts the entire origin.
const CHECKPOINT_LIMIT = 3;
export const Checkpoints = {
  async all() {
    return (await getAll("checkpoints")).sort((a, b) => (new Date(b.createdAt) - new Date(a.createdAt)) || (b.id - a.id));
  },
  async latest() { return (await Checkpoints.all())[0] || null; },
  async create(reason = "automatic") {
    const record = { createdAt: iso(new Date()), reason, bundle: await exportBundle() };
    await run("checkpoints", "readwrite", async (store) => {
      const existing = await reqP(store.getAll());
      const id = await reqP(store.add(record));
      const all = [...existing, { ...record, id }].sort((a, b) => (new Date(b.createdAt) - new Date(a.createdAt)) || (b.id - a.id));
      for (const old of all.slice(CHECKPOINT_LIMIT)) store.delete(old.id);
    });
    return record;
  },
  async restoreLatest() {
    const latest = await Checkpoints.latest();
    if (!latest) throw new Error("No local recovery checkpoint exists.");
    // Preserve the current state too; undoing a recovery should be possible.
    await Checkpoints.create("before-checkpoint-restore");
    await importBundle(latest.bundle, { createCheckpoint: false });
    return latest;
  },
};

// Accepts both the current "R{n}" prefix and legacy "Wk{n}" from older backups.
const recoverPhase = (label) => { const m = /(?:R|Wk)(\d)/.exec(label || ""); return m ? Number(m[1]) : null; };

// Rest buckets arrive nested under `rest` (web's canonical shape) or flat as
// `*RestSeconds` keys (native backups) — normalize to a complete nested object
// so a restore never leaves missing buckets (which would render as NaN).
// Precedence: defaults ← legacy accessory ← native flat keys ← nested rest.
function normalizeSettings(s) {
  const num = (v) => (Number.isFinite(v) ? v : undefined);
  const flat = {
    mainCompoundSeconds: num(s.mainCompoundRestSeconds),
    olympicSeconds: num(s.olympicRestSeconds),
    mainUpperSeconds: num(s.mainUpperRestSeconds),
    secondarySeconds: num(s.secondaryRestSeconds),
    accessorySeconds: num(s.accessoryRestSeconds),
  };
  Object.keys(flat).forEach((k) => flat[k] === undefined && delete flat[k]);
  const rest = { ...C.REST_DEFAULTS, ...flat, ...(s.rest || {}) };
  // proteinTargetGrams is dropped rather than carried: backup schema 6 has no
  // such field, and a settings row that keeps writing it would put it straight
  // back into every export.
  const { proteinTargetGrams, ...rest0 } = s;
  // birthYear is clamped to the not-set sentinel unless it is a plausible
  // year, using the SAME rule the importer validates against. Merely checking
  // Number.isInteger would let a corrupted value persist, ride out in an
  // export, and then be rejected on the way back in — an app must never write
  // a backup it cannot itself restore. Reverting to 0 also keeps the guidance
  // on the conservative older-adult threshold rather than a garbage age.
  // Integer too: the importer validates `integer: true`, and 1958.5 would slip
  // past a plausibility check alone.
  const birthYear = Number.isInteger(s.birthYear)
    && C.ageFromBirthYear(s.birthYear, new Date().getFullYear()) !== null
    ? s.birthYear : 0;
  return { ...rest0, rest, accessoryRestSeconds: rest.accessorySeconds,
    birthYear,
    gymTagFirstLaunchOfDay: s.gymTagFirstLaunchOfDay === true };
}

// Exported so the program-file contract validates against the SAME allowed
// values as the backup importer. A second hand-written copy of these lists is
// a drift source: it goes stale the first time a prescription style is added.
export const BACKUP_ENUMS = {
  units: ["lb", "kg"], unitDisplay: ["lbPrimary", "kgPrimary", "both"],
  themes: ["memento", "carbon", "slate", "system", "titanium"],
  roles: ["main", "complementary", "accessory"], liftRoles: ["main", "complementary"],
  statuses: C.SET_STATUSES,
  flags: [...C.SET_QUALITIES, ...C.SET_RIRS, "stopped early"],
  reasons: ["bar speed", "wobble", "joint signal", "heat", "fatigue", "not there"],
  sites: BODY_SITES,
  categories: ["Main", "Accessory", "Conditioning"],
  exerciseTypes: ["barbell", "dumbbell", "kettlebell", "bodyweight", "band", "machine", "timed", "conditioning"],
  focuses: ["strength", "hypertrophy", "maintain"], modes: ["cycle", "linear"],
  equipmentPolicies: EQUIPMENT_POLICIES, dayTrainingIntents: DAY_TRAINING_INTENTS,
  trainingIntervalKinds: C.TRAINING_INTERVAL_KINDS,
  prescriptions: ["automatic", "wave", "offsetWave", "secondary", "hypertrophy", "technique", "doubleProgression",
    "linearFives", "texasVolume", "texasLight", "texasIntensity", "fiveThreeOne", "maxEffort", "dynamicEffort"],
  warmupPolicies: ["automatic", "full", "short", "none"],
  prescriptionBlocks: ["warmup", "primer", "topSingle", "ramp", "work", "amrap", "backoff", "conditioning"],
  movementPatterns: C.MOVEMENT_PATTERNS,
  gateStatuses: ["open", "watch", "shelved", "re-entry"],
  conditioningEfforts: ["easy", "interval", "mixed"],
  coachingActions: ["accepted", "deferred", "dismissed", "overridden"],
  milestoneKinds: ["heaviestSet", "volumePR", "firstScheme", "repPR", "programNote"],
  loadBases: C.LOAD_BASES, loadingPolicies: C.LOADING_POLICIES,
  plateThemes: PLATE_THEME_IDS,
};

// Validate the entire payload before the first read or write. IndexedDB will
// reject missing key-paths, but that is too late: it does not catch corrupt
// dates, unknown enum values, or plausible-looking records that would silently
// default to something else on iOS.
export function validateBackup(bundle) {
  if (!bundle || typeof bundle !== "object" || Array.isArray(bundle)) throw new Error("Not a Cadence backup");
  const schemaVersion = bundle.schemaVersion ?? 0;
  if (!Number.isInteger(schemaVersion) || schemaVersion < 0 || schemaVersion > BACKUP_SCHEMA_VERSION) {
    throw new Error(`Unsupported Cadence backup schema version: ${schemaVersion}`);
  }
  const invalid = (path, message) => { throw new Error(`Backup validation failed at ${path}: ${message}. Nothing was changed.`); };
  const array = (owner, key, path = key) => {
    if (!(key in owner)) return null;
    if (!Array.isArray(owner[key])) invalid(path, "expected a list");
    return owner[key];
  };
  const object = (value, path) => {
    if (!value || typeof value !== "object" || Array.isArray(value)) invalid(path, "expected an object");
    return value;
  };
  const textValue = (value, path, required = false) => {
    if (value == null && !required) return;
    if (typeof value !== "string" || (required && !value.trim())) invalid(path, "expected non-empty text");
  };
  const portableID = (value, path, allowLegacy = false) => {
    textValue(value, path, true);
    if (!UUID_RE.test(value) && !(allowLegacy && value.startsWith("legacy:"))) invalid(path, "expected a UUID");
  };
  const numberValue = (value, path, { required = false, integer = false, min = -Infinity, max = Infinity } = {}) => {
    if (value == null && !required) return;
    if (!Number.isFinite(value) || (integer && !Number.isInteger(value)) || value < min || value > max) {
      const kind = integer ? "integer" : "number";
      invalid(path, `expected a finite ${kind} from ${min} to ${max}`);
    }
  };
  const dateValue = (value, path, required = false) => {
    if (value == null && !required) return;
    if (typeof value !== "string" || !Number.isFinite(Date.parse(value))) invalid(path, "expected an ISO-8601 date");
  };
  const enumValue = (value, allowed, path, required = false) => {
    if (value == null) {
      if (required) invalid(path, "expected a known value");
      return;
    }
    if (!allowed.includes(value)) invalid(path, `unknown value ${JSON.stringify(value)}`);
  };
  const bodySiteValue = (value, path, required = false) => {
    if (value == null) {
      if (required) invalid(path, "expected a known body site");
      return;
    }
    if (!normalizeBodySite(value)) invalid(path, `unknown body site ${JSON.stringify(value)}`);
  };
  const unique = (records, value, path) => {
    const seen = new Set();
    records.forEach((record, index) => {
      const key = value(record);
      if (seen.has(key)) invalid(`${path}[${index}]`, `duplicate identifier ${JSON.stringify(key)}`);
      seen.add(key);
    });
  };
  const each = (records, path, fn) => records?.forEach((record, index) => fn(object(record, `${path}[${index}]`), `${path}[${index}]`));

  // V10 typed calendar spans. Present values validate at any version (the
  // vocabulary is closed); the kind is required on v10 bundles.
  const intervals = array(bundle, "intervals");
  each(intervals, "intervals", (interval, path) => {
    portableID(interval.id, `${path}.id`);
    enumValue(interval.kind, C.TRAINING_INTERVAL_KINDS, `${path}.kind`, schemaVersion >= 10);
    dateValue(interval.startDate, `${path}.startDate`, true);
    dateValue(interval.endDate, `${path}.endDate`, true);
    if (Date.parse(interval.endDate) < Date.parse(interval.startDate)) {
      invalid(`${path}.endDate`, "expected endDate on or after startDate");
    }
    textValue(interval.note, `${path}.note`);
    if (interval.programId != null) portableID(interval.programId, `${path}.programId`, true);
  });
  if (intervals) unique(intervals, (interval) => interval.id, "intervals");

  const sessions = array(bundle, "sessions");
  each(sessions, "sessions", (session, path) => {
    C.tfhValidateSession(session,schemaVersion);
    if (session.id != null) portableID(session.id, `${path}.id`);
    dateValue(session.date, `${path}.date`, true);
    dateValue(session.completedAt, `${path}.completedAt`);
    const tag = session.programTag;
    if (tag != null) {
      object(tag, `${path}.programTag`);
      textValue(tag.programName, `${path}.programTag.programName`, schemaVersion >= 1);
      if (schemaVersion >= 2) portableID(tag.programId, `${path}.programTag.programId`, true);
      numberValue(tag.cycleNumber, `${path}.programTag.cycleNumber`, { integer: true, min: 1 });
      numberValue(tag.week, `${path}.programTag.week`, { integer: true, min: 1 });
      numberValue(tag.dayIndex, `${path}.programTag.dayIndex`, { integer: true, min: 0 });
      const names = array(tag, "planNames", `${path}.programTag.planNames`);
      names?.forEach((name, i) => textValue(name, `${path}.programTag.planNames[${i}]`, true));
    }
    // v12 typed ad-hoc activity facts. The kind is required and validated
    // against the registered whitelist (a later kind is a new enum value,
    // so adding one bumps the version — the v4/v5 pattern); every fact is
    // optional; RPE follows the recorded 1.0–10.0 contract, counts are
    // whole and non-negative.
    if (session.activity != null) {
      const activity = object(session.activity, `${path}.activity`);
      enumValue(activity.kind, C.ACTIVITY_KINDS, `${path}.activity.kind`, true);
      numberValue(activity.sessionRPE, `${path}.activity.sessionRPE`,
        { min: C.ACTIVITY_SESSION_RPE.min, max: C.ACTIVITY_SESSION_RPE.max });
      numberValue(activity.rounds, `${path}.activity.rounds`, { integer: true, min: 0 });
      numberValue(activity.splitPieces, `${path}.activity.splitPieces`, { integer: true, min: 0 });
      numberValue(activity.estimatedStrikes, `${path}.activity.estimatedStrikes`, { integer: true, min: 0 });
      numberValue(activity.cordVolume, `${path}.activity.cordVolume`, { min: 0 });
      // The importer is a second write path: it refuses what the creator
      // refuses. An activity session is one completed, off-program session
      // holding exactly the kind's canonical entry with one timed set
      // (INV-WOOD-WORK-USES-ONE-TIMELINE). Mirrors native ImportService.
      if (session.isCompleted !== true) invalid(`${path}.activity`, "an activity session must be completed");
      if (session.programTag != null) invalid(`${path}.activity`, "an activity session carries no program tag");
      const entries = Array.isArray(session.exercises) ? session.exercises : [];
      const canonicalName = C.activityExerciseName(activity.kind);
      if (entries.length !== 1 || typeof entries[0]?.name !== "string" || entries[0].name.trim() !== canonicalName) {
        invalid(`${path}.exercises`, `an activity session holds exactly one ${canonicalName} entry`);
      }
      const sets = Array.isArray(entries[0].sets) ? entries[0].sets : [];
      if (sets.length !== 1) invalid(`${path}.exercises[0].sets`, "an activity session holds exactly one set");
      numberValue(sets[0].durationSeconds, `${path}.exercises[0].sets[0].durationSeconds`, { required: true, integer: true, min: 1 });
      if (session.programTemplateId != null || entries[0].role != null || entries[0].programSlotId != null
          || sets[0].isWarmup !== false || sets[0].status !== "completed"
          || sets[0].prescriptionBlock !== "conditioning" || sets[0].reps !== 0) {
        invalid(`${path}.activity`, "expected one completed, non-warmup, off-program conditioning set");
      }
    }
    each(array(session, "exercises", `${path}.exercises`), `${path}.exercises`, (exercise, exercisePath) => {
      textValue(exercise.name, `${exercisePath}.name`, true);
      enumValue(exercise.role, BACKUP_ENUMS.roles, `${exercisePath}.role`);
      if (exercise.programSlotId != null) portableID(exercise.programSlotId, `${exercisePath}.programSlotId`);
      textValue(exercise.barId, `${exercisePath}.barId`);
      numberValue(exercise.plannedWeightLb, `${exercisePath}.plannedWeightLb`, { min: 0 });
      numberValue(exercise.targetWeightLb, `${exercisePath}.targetWeightLb`, { min: 0 });
      numberValue(exercise.plannedSets, `${exercisePath}.plannedSets`, { integer: true, min: 0 });
      numberValue(exercise.plannedReps, `${exercisePath}.plannedReps`, { integer: true, min: 0 });
      numberValue(exercise.plannedDurationSeconds, `${exercisePath}.plannedDurationSeconds`, { integer: true, min: 0 });
      numberValue(exercise.fallbackWeightLb, `${exercisePath}.fallbackWeightLb`, { min: 0 });
      enumValue(exercise.prescriptionStyle, BACKUP_ENUMS.prescriptions, `${exercisePath}.prescriptionStyle`);
      each(array(exercise, "sets", `${exercisePath}.sets`), `${exercisePath}.sets`, (set, setPath) => {
        numberValue(set.weightLb, `${setPath}.weightLb`, { required: true, min: 0 });
        numberValue(set.reps, `${setPath}.reps`, { required: true, integer: true, min: 0 });
        numberValue(set.targetWeightLb, `${setPath}.targetWeightLb`, { min: 0 });
        numberValue(set.plannedWeightLb, `${setPath}.plannedWeightLb`, { min: 0 });
        numberValue(set.plannedReps, `${setPath}.plannedReps`, { integer: true, min: 0 });
        numberValue(set.plannedDurationSeconds, `${setPath}.plannedDurationSeconds`, { integer: true, min: 0 });
        enumValue(set.prescriptionBlock, BACKUP_ENUMS.prescriptionBlocks, `${setPath}.prescriptionBlock`, schemaVersion >= 3);
        enumValue(set.status, BACKUP_ENUMS.statuses, `${setPath}.status`, schemaVersion >= 2);
        enumValue(set.loadBasis, BACKUP_ENUMS.loadBases, `${setPath}.loadBasis`);
        numberValue(set.implementCount, `${setPath}.implementCount`, { integer: true, min: 1, max: 4 });
        enumValue(set.enteredUnit, BACKUP_ENUMS.units, `${setPath}.enteredUnit`, schemaVersion >= 1);
        const flags = array(set, "flags", `${setPath}.flags`);
        flags?.forEach((flag, i) => enumValue(flag, BACKUP_ENUMS.flags, `${setPath}.flags[${i}]`));
        if (schemaVersion >= 2 && (flags || []).filter((flag) => C.SET_QUALITIES.includes(flag)).length > 1) {
          invalid(`${setPath}.flags`, "quality must be mutually exclusive");
        }
        // RIR is its own exclusive group, NOT part of the quality group: a set
        // can be clean at 3+ reps in reserve or clean at 1, and those say
        // different things. Folding them together would make the two exclude
        // each other.
        if (schemaVersion >= 5 && (flags || []).filter((flag) => C.SET_RIRS.includes(flag)).length > 1) {
          invalid(`${setPath}.flags`, "reps in reserve must be mutually exclusive");
        }
        bodySiteValue(set.bodyFlagSite, `${setPath}.bodyFlagSite`);
        enumValue(set.autoregReason, BACKUP_ENUMS.reasons, `${setPath}.autoregReason`);
        numberValue(set.durationSeconds, `${setPath}.durationSeconds`, { integer: true, min: 0 });
        numberValue(set.distanceMiles, `${setPath}.distanceMiles`, { min: 0 });
        numberValue(set.flights, `${setPath}.flights`, { min: 0 });
        numberValue(set.inclinePercent, `${setPath}.inclinePercent`, { min: -100, max: 100 });
      });
    });
  });
  if (sessions) unique(sessions.filter((session) => session.id != null), (session) => session.id, "sessions.id");

  const bodyweight = array(bundle, "bodyweight");
  each(bodyweight, "bodyweight", (entry, path) => {
    dateValue(entry.date, `${path}.date`, true); numberValue(entry.weightLb, `${path}.weightLb`, { required: true, min: 0 });
    numberValue(entry.bodyFatPercent, `${path}.bodyFatPercent`, { min: 0, max: 100 });
  });
  const checkIns = array(bundle, "checkIns");
  each(checkIns, "checkIns", (entry, path) => {
    dateValue(entry.date, `${path}.date`, true); bodySiteValue(entry.site, `${path}.site`, true);
    textValue(entry.response, `${path}.response`, true);
  });
  const milestones = array(bundle, "milestones");
  each(milestones, "milestones", (entry, path) => {
    dateValue(entry.date, `${path}.date`, true); enumValue(entry.kind, BACKUP_ENUMS.milestoneKinds, `${path}.kind`, true);
    textValue(entry.label, `${path}.label`, true);
  });

  const programs = array(bundle, "programs");
  each(programs, "programs", (program, path) => {
    C.tfhValidateProgram(program,schemaVersion);
    if (schemaVersion >= 2) portableID(program.id, `${path}.id`);
    textValue(program.name, `${path}.name`, true); enumValue(program.focus, BACKUP_ENUMS.focuses, `${path}.focus`, schemaVersion >= 1);
    enumValue(program.equipmentPolicy, BACKUP_ENUMS.equipmentPolicies, `${path}.equipmentPolicy`, schemaVersion >= 9);
    numberValue(program.cycleNumber, `${path}.cycleNumber`, { integer: true, min: 1 });
    numberValue(program.currentWeek, `${path}.currentWeek`, { integer: true, min: 1 });
    numberValue(program.nextDayIndex, `${path}.nextDayIndex`, { integer: true, min: 0 });
    numberValue(program.roundingLb, `${path}.roundingLb`, { min: Number.MIN_VALUE });
    dateValue(program.reliableHistoryStart, `${path}.reliableHistoryStart`);
    numberValue(program.preferredSessionSpacingDays, `${path}.preferredSessionSpacingDays`, { integer: true, min: 2, max: 14 });
    numberValue(program.maximumAddedSetsPerRotation, `${path}.maximumAddedSetsPerRotation`, { integer: true, min: 0, max: 20 });
    const days = array(program, "days", `${path}.days`);
    each(days, `${path}.days`, (day, dayPath) => {
      textValue(day.name, `${dayPath}.name`, true); numberValue(day.order, `${dayPath}.order`, { required: true, integer: true, min: 0 });
      enumValue(day.trainingIntent, BACKUP_ENUMS.dayTrainingIntents, `${dayPath}.trainingIntent`, schemaVersion >= 9);
      each(array(day, "lifts", `${dayPath}.lifts`), `${dayPath}.lifts`, (lift, liftPath) => {
        if (lift.id != null) portableID(lift.id, `${liftPath}.id`);
        textValue(lift.exerciseName, `${liftPath}.exerciseName`, true); enumValue(lift.role, BACKUP_ENUMS.liftRoles, `${liftPath}.role`, schemaVersion >= 1);
        numberValue(lift.order, `${liftPath}.order`, { integer: true, min: 0 });
        enumValue(lift.prescription, BACKUP_ENUMS.prescriptions, `${liftPath}.prescription`);
        enumValue(lift.warmupPolicy, BACKUP_ENUMS.warmupPolicies, `${liftPath}.warmupPolicy`);
        for (const key of ["loadOffsetLb", "peakOffsetLb", "lastPeakSingleLb", "peakSingleIncrementLb", "dropIncrementLb"]) numberValue(lift[key], `${liftPath}.${key}`, { min: 0 });
        numberValue(lift.deloadMultiplier, `${liftPath}.deloadMultiplier`, { min: 0.25, max: 1 });
        // The 1…100 envelope is RELEASED acceptance — this validator has let
        // set counts up to 100 into real stores, and a bound tightened after
        // the fact would reject those users' own next backup at restore time.
        // Native ImportService accepts the same envelope (it widened 20→100;
        // widening revokes nothing).
        for (const key of ["doubleProgressionSets", "minimumReps", "maximumReps", "currentReps", "maximumSets"]) numberValue(lift[key], `${liftPath}.${key}`, { integer: true, min: 1, max: 100 });
        for (const key of ["baseWeightLb", "estimatedMaxLb", "lastIncrementLb"]) numberValue(lift[key], `${liftPath}.${key}`, { min: 0 });
        numberValue(lift.stallCount, `${liftPath}.stallCount`, { integer: true, min: 0 });
        if (lift.pending != null) object(lift.pending, `${liftPath}.pending`);
      });
      each(array(day, "accessories", `${dayPath}.accessories`), `${dayPath}.accessories`, (accessory, accessoryPath) => {
        if (accessory.id != null) portableID(accessory.id, `${accessoryPath}.id`);
        textValue(accessory.exerciseName, `${accessoryPath}.exerciseName`, true);
        for (const key of ["sets", "minReps", "maxReps", "currentReps", "stallCount"]) numberValue(accessory[key], `${accessoryPath}.${key}`, { integer: true, min: 0 });
        for (const key of ["order", "targetSeconds", "durationStepSeconds"]) numberValue(accessory[key], `${accessoryPath}.${key}`, { integer: true, min: 0 });
        numberValue(accessory.maximumSets, `${accessoryPath}.maximumSets`, { integer: true, min: 1, max: 20 });
        enumValue(accessory.conditioningEffort, BACKUP_ENUMS.conditioningEfforts, `${accessoryPath}.conditioningEffort`);
        numberValue(accessory.targetRPE, `${accessoryPath}.targetRPE`, { integer: true, min: 0, max: 10 });
        for (const key of ["weightLb", "incrementLb"]) numberValue(accessory[key], `${accessoryPath}.${key}`, { min: 0 });
      });
    });
    // nextDayIndex names a day's ORDER, not its position, and orders are
    // validated as unique but never as contiguous. Range-checking it against
    // the day COUNT rejected legitimate bundles — orders [0, 1, 5] pointing at
    // day 5 is the exact sparse case the schedule now handles. Check
    // membership instead.
    if (days?.length && program.nextDayIndex != null
      && !days.some((day) => day.order === program.nextDayIndex)) {
      invalid(`${path}.nextDayIndex`, "outside the program's day list");
    }
    if (days) unique(days, (day) => day.order, `${path}.days`);
    const slots = (days || []).flatMap((day) => [...(day.lifts || []), ...(day.accessories || [])]).filter((slot) => slot.id != null);
    unique(slots, (slot) => slot.id, `${path}.slotIds`);
  });
  if (programs) unique(programs, (program) => program.name.trim(), "programs");
  if (schemaVersion >= 2 && programs) unique(programs, (program) => program.id, "programs.id");

  const tracks = array(bundle, "tracks");
  each(tracks, "tracks", (track, path) => {
    textValue(track.exerciseName, `${path}.exerciseName`, true); enumValue(track.mode, BACKUP_ENUMS.modes, `${path}.mode`, schemaVersion >= 1);
    numberValue(track.cycleNumber, `${path}.cycleNumber`, { integer: true, min: 1 });
    numberValue(track.nextPhase, `${path}.nextPhase`, { integer: true, min: 1, max: 4 });
    numberValue(track.baseWeightLb, `${path}.baseWeightLb`, { min: 0 });
    numberValue(track.incrementLb, `${path}.incrementLb`, { min: Number.MIN_VALUE });
    numberValue(track.roundingLb, `${path}.roundingLb`, { min: Number.MIN_VALUE });
    dateValue(track.lastCompletedAt, `${path}.lastCompletedAt`);
  });
  if (tracks) unique(tracks, (track) => track.exerciseName.trim(), "tracks");

  const gyms = array(bundle, "gyms");
  each(gyms, "gyms", (gym, path) => {
    if (schemaVersion >= 2) portableID(gym.id, `${path}.id`);
    textValue(gym.name, `${path}.name`, true);
    numberValue(gym.collarWeightLb, `${path}.collarWeightLb`, { min: 0, max: 20 });
    enumValue(gym.loadingPolicy, BACKUP_ENUMS.loadingPolicies, `${path}.loadingPolicy`);
    enumValue(gym.plateTheme, BACKUP_ENUMS.plateThemes, `${path}.plateTheme`, schemaVersion >= 15);
    each(array(gym, "plateToggles", `${path}.plateToggles`), `${path}.plateToggles`, (plate, platePath) => {
      numberValue(plate.value, `${platePath}.value`, { required: true, min: Number.MIN_VALUE });
      enumValue(plate.unit, BACKUP_ENUMS.units, `${platePath}.unit`, schemaVersion >= 1);
    });
  });
  if (gyms) unique(gyms, (gym) => gym.name.trim(), "gyms");
  if (schemaVersion >= 2 && gyms) unique(gyms, (gym) => gym.id, "gyms.id");

  const exercises = array(bundle, "exercises");
  each(exercises, "exercises", (exercise, path) => {
    if ((schemaVersion >= 16 || exercise.isFavorite != null) && typeof exercise.isFavorite !== "boolean") {
      invalid(`${path}.isFavorite`, "expected a Boolean");
    }
    textValue(exercise.name, `${path}.name`, true); enumValue(exercise.category, BACKUP_ENUMS.categories, `${path}.category`, schemaVersion >= 1);
    enumValue(exercise.type, BACKUP_ENUMS.exerciseTypes, `${path}.type`, schemaVersion >= 1); bodySiteValue(exercise.watchSite, `${path}.watchSite`);
    enumValue(exercise.movementPattern, BACKUP_ENUMS.movementPatterns, `${path}.movementPattern`, schemaVersion >= 3);
    enumValue(exercise.secondaryMovementPattern, BACKUP_ENUMS.movementPatterns, `${path}.secondaryMovementPattern`);
    enumValue(exercise.gateStatus, BACKUP_ENUMS.gateStatuses, `${path}.gateStatus`, schemaVersion >= 3);
    bodySiteValue(exercise.gateSite, `${path}.gateSite`);
    numberValue(exercise.reEntryTestWeightLb, `${path}.reEntryTestWeightLb`, { min: 0 });
    numberValue(exercise.reEntryTestSets, `${path}.reEntryTestSets`, { integer: true, min: 1, max: 20 });
    numberValue(exercise.reEntryTestReps, `${path}.reEntryTestReps`, { integer: true, min: 1, max: 100 });
    enumValue(exercise.loadBasis, BACKUP_ENUMS.loadBases, `${path}.loadBasis`);
    numberValue(exercise.implementCount, `${path}.implementCount`, { integer: true, min: 1, max: 4 });
    numberValue(exercise.defaultRestSeconds, `${path}.defaultRestSeconds`, { integer: true, min: 0, max: 3600 });
    enumValue(exercise.stationDenomination, BACKUP_ENUMS.units, `${path}.stationDenomination`);
    dateValue(exercise.createdAt, `${path}.createdAt`);
  });
  if (exercises) unique(exercises, (exercise) => exercise.name.trim(), "exercises");

  const coachingDecisions = array(bundle, "coachingDecisions");
  each(coachingDecisions, "coachingDecisions", (decision, path) => {
    portableID(decision.id, `${path}.id`); dateValue(decision.date, `${path}.date`, true);
    portableID(decision.programId, `${path}.programId`);
    textValue(decision.ruleId, `${path}.ruleId`, true);
    textValue(decision.recommendationId, `${path}.recommendationId`, true);
    enumValue(decision.action, BACKUP_ENUMS.coachingActions, `${path}.action`, true);
  });
  if (coachingDecisions) unique(coachingDecisions, (decision) => decision.id, "coachingDecisions.id");

  if ("settings" in bundle) {
    const settings = object(bundle.settings, "settings");
    enumValue(settings.unitDisplay, BACKUP_ENUMS.unitDisplay, "settings.unitDisplay", schemaVersion >= 1);
    enumValue(settings.theme, BACKUP_ENUMS.themes, "settings.theme", schemaVersion >= 1);
    if (settings.theme === "titanium" && schemaVersion < 13) {
      invalid("settings.theme", "titanium requires backup schemaVersion 13");
    }
    // 0 is the "not set" sentinel and always valid. Any other year has to
    // produce a plausible age, so a corrupted field cannot silently move the
    // lifter across the older-adult protein threshold.
    if (settings.birthYear !== undefined && settings.birthYear !== null && settings.birthYear !== 0) {
      numberValue(settings.birthYear, "settings.birthYear", { integer: true });
      if (C.ageFromBirthYear(settings.birthYear, new Date().getFullYear()) === null) {
        throw new Error(`settings.birthYear: ${settings.birthYear} is not a plausible year of birth`);
      }
    }
    dateValue(settings.seededAt, "settings.seededAt");
    for (const key of ["accessoryRestSeconds", "mainCompoundRestSeconds", "olympicRestSeconds", "mainUpperRestSeconds", "secondaryRestSeconds"]) {
      numberValue(settings[key], `settings.${key}`, { integer: true, min: 0, max: 3600 });
    }
    if (settings.rest != null) {
      object(settings.rest, "settings.rest");
      for (const key of ["mainCompoundSeconds", "olympicSeconds", "mainUpperSeconds", "secondarySeconds", "accessorySeconds"]) {
        numberValue(settings.rest[key], `settings.rest.${key}`, { integer: true, min: 0, max: 3600 });
      }
    }
  }

  if (![sessions, bodyweight, checkIns, milestones, programs, tracks, gyms, exercises, coachingDecisions, intervals].some((v) => v !== null) && !("settings" in bundle)) {
    throw new Error("Not a Cadence backup");
  }
}

// ---- Restore preview: per-item named diff ----
// Mirrors CadenceCore's BackupContract.NamedEntity family. `id` is the store
// identity (a gym/session/program's own id; an exercise/track's own name,
// since neither has a separate id), `name` is what the user reads, and
// `signature` is a caller-built fingerprint of the remaining fields —
// callers own how that's derived per collection so this stays a generic
// id/name/signature diff.
const strOrEmpty = (v) => (v === undefined || v === null ? "" : String(v));
const numOrZero = (v) => String(Number.isFinite(v) ? v : 0);
const boolFlag = (v) => (v ? "1" : "0");

const exerciseSignature = (e) => [
  strOrEmpty(e.category), strOrEmpty(e.type), strOrEmpty(e.movementGroup),
  strOrEmpty(e.movementPattern), strOrEmpty(e.secondaryMovementPattern), strOrEmpty(e.loadBasis),
  numOrZero(e.implementCount), boolFlag(e.isUnilateral), numOrZero(e.defaultRestSeconds),
  strOrEmpty(e.notes), boolFlag(e.isShelved), boolFlag(e.isFavorite), strOrEmpty(e.stationDenomination),
].join("");

const trackSignature = (t) => [
  strOrEmpty(t.mode), numOrZero(t.cycleNumber), numOrZero(t.baseWeightLb),
  numOrZero(t.nextPhase), numOrZero(t.incrementLb), numOrZero(t.roundingLb),
].join("");

const gymSignature = (g) => [
  boolFlag(g.isDefault), strOrEmpty(g.defaultBarId), numOrZero(g.collarWeightLb),
  // A missing/unknown theme restores as custom, so it compares as custom.
  strOrEmpty(g.loadingPolicy), isPlateThemeID(g.plateTheme) ? g.plateTheme : "custom", strOrEmpty(g.barcodeLabel),
].join("");

// Sessions and programs have no shallow signature covering every field (a
// session's sets and a program's slot contents are themselves nested
// structures) — the shared BackupContract explicitly asks for a
// collection-appropriate shallow comparison here, not a deep recursive diff.
// A session's performed set facts are the exception: they are what the
// lifter edits, so they join the signature as a compact digest.
// The v12 activity object is the first user-entered session-level fact
// outside `exercises`, so it joins the shallow signature: an edit to RPE or
// cords on one device must not preview as "unchanged" on the other
// (INV-WOOD-WORK-ROUND-TRIPS). Mirrors native ImportService.
const stableTFH = value => {
  if (Array.isArray(value)) return value.map(stableTFH);
  if(value && typeof value === "object") return Object.fromEntries(Object.keys(value).sort().map(k=>[k,stableTFH(value[k])]));
  return value;
};
const tfhSignature = s => s.tfhPolicyId == null ? "" : JSON.stringify(stableTFH({
  id:s.tfhPolicyId,context:s.tfhContext ?? null,excluded:s.tfhExcludedFromProgression ?? null,
  anchors:(s.exercises || []).map(e=>e.tfhAnchor ?? null),
  benchmarks:(s.exercises || []).map(e=>(e.sets || []).map(x=>x.tfhBenchmark ?? null)),
}));
// Performed set facts, in order. Without them a same-id session whose reps
// changed previewed as "unchanged" while restore overwrote the set. Missing
// values take the defaults restore itself applies, so an untouched session
// still previews as unchanged. Mirrors native ImportService.setDigest.
const setDigest = (s) => (s.exercises || []).map((e) => (e.sets || []).map((x) => [
  numOrZero(x.weightLb), numOrZero(x.reps), x.status || (s.isCompleted !== false ? "completed" : "planned"),
  x.isWarmup ? 1 : 0, x.durationSeconds ?? "", x.distanceMiles ?? "",
].join(",")).join(";")).join("|");
const sessionSignature = (s) => [
  strOrEmpty(s.date), strOrEmpty(s.programTag?.programId), numOrZero((s.exercises || []).length),
  s.activity ? JSON.stringify(portableActivity(s.activity)) : "",
  tfhSignature(s), setDigest(s),
].join("");

const programSignature = (p) => [
  p.tfhPolicy == null ? "" : JSON.stringify(stableTFH(p.tfhPolicy)),
  numOrZero((p.days || []).length),
  numOrZero((p.days || []).reduce((sum, day) => sum + (day.lifts || []).length + (day.accessories || []).length, 0)),
].join("");

const namedEntity = (id, name, signature) => ({ id, name, signature });
const trimmedName = (v) => (typeof v === "string" ? v.trim() : "");

// Only a validated, complete payload comparison may suppress confirmation.
export async function backupMatchesCurrent(bundle) {
  validateBackup(bundle);
  return C.backupDataMatches(bundle, await exportBundle());
}

// Named-entity restore preview: per-collection new/changed/unchanged/removed
// entries for a parsed bundle's exercises, tracks, gyms, sessions, and
// programs against the current store. Pure read — no write, no checkpoint.
// Mirrors ImportService.namedRestorePreview: entities key on a gym/session/
// program's own id, or on an exercise/track's own name (neither of which has
// a separate id).
//
// A collection the bundle omits entirely is left out of both sides (`[]`,
// `[]`) rather than defaulted with `bundle.x || []` on the incoming side
// alone — importBundle only touches a store when the bundle carries that
// key at all (even an empty array), so fetching the current records for an
// OMITTED collection would wrongly preview every current record as
// `removed` for a restore that will not touch it.
export async function namedRestorePreview(bundle) {
  const currentExercises = bundle.exercises
    ? (await Exercises.all()).map((e) => namedEntity(e.name, e.name, exerciseSignature(e))) : [];
  const incomingExercises = bundle.exercises
    ? bundle.exercises
      .map((e) => ({ ...e, name: trimmedName(e.name) }))
      // Exercises are keyed by name; an unnamed def can't own a preview
      // identity either — importBundle's own upsert skips it the same way.
      .filter((e) => e.name)
      .map((e) => namedEntity(e.name, e.name, exerciseSignature(e)))
    : [];

  const currentTracks = bundle.tracks
    ? (await Tracks.all()).map((t) => namedEntity(t.exerciseName, t.exerciseName, trackSignature(t))) : [];
  const incomingTracks = bundle.tracks
    ? bundle.tracks
      .map((t) => ({ ...t, exerciseName: trimmedName(t.exerciseName) }))
      .filter((t) => t.exerciseName)
      .map((t) => namedEntity(t.exerciseName, t.exerciseName, trackSignature(t)))
    : [];

  const currentGyms = bundle.gyms
    ? (await Gyms.all()).map((g) => namedEntity(g.id, g.name, gymSignature(g))) : [];
  // A gym missing an id resolves the SAME way normalizeGym does on import —
  // a deterministic id derived from its name — so the preview classifies it
  // exactly as the eventual restore will treat it.
  const incomingGyms = bundle.gyms
    ? bundle.gyms.map((g) => namedEntity(
      isPortableUUID(g.id) ? g.id : stableID(`gym:${g.name}`), trimmedName(g.name), gymSignature(g),
    ))
    : [];

  // A session's real IndexedDB key is a local autoincrement integer, never
  // portable across installs — the same reason exportBundle derives a
  // stable id from it instead of exporting it raw. Reusing that recipe here
  // (rather than the full export fingerprint) keeps the id derivation
  // shallow, matching the signature above, and still round-trips: the same
  // still-resident session's current raw id hashes to the same value the
  // bundle carried when this install exported it.
  const sessionFallbackID = (s) => `${s.date}|${s.programTag?.programId ?? ""}|${(s.exercises || []).length}`;
  const sessionIdentity = (s) => (isPortableUUID(s.id) ? s.id : stableID(`session:${s.id ?? sessionFallbackID(s)}`));
  const currentSessions = bundle.sessions
    ? (await Sessions.all()).map((s) => namedEntity(sessionIdentity(s), s.date || "Untitled session", sessionSignature(s)))
    : [];
  const incomingSessions = bundle.sessions
    ? bundle.sessions.map((s) => namedEntity(sessionIdentity(s), s.date || "Untitled session", sessionSignature(s)))
    : [];

  const currentPrograms = bundle.programs
    ? (await Programs.all()).map((p) => namedEntity(p.uuid, p.name, programSignature(p))) : [];
  // Mirrors importBundle's own id derivation for an imported program exactly
  // (a string id rides along verbatim; anything else falls back to a name
  // hash), so the preview classifies a program the same way the restore
  // will actually key it.
  const incomingPrograms = bundle.programs
    ? bundle.programs.map((p) => namedEntity(
      typeof p.id === "string" ? p.id : stableID(`program:${p.name}`),
      trimmedName(p.name) || "Untitled program", programSignature(p),
    ))
    : [];

  return C.namedRestorePreview({
    currentExercises, incomingExercises, currentTracks, incomingTracks, currentGyms, incomingGyms,
    currentSessions, incomingSessions, currentPrograms, incomingPrograms,
  });
}

// Restore a backup in ONE transaction: only stores present in the bundle are
// touched (an old backup without e.g. `gyms` leaves current gyms alone), and a
// malformed bundle aborts wholesale instead of leaving stores cleared.
export async function importBundle(bundle, { createCheckpoint = true } = {}) {
  validateBackup(bundle);
  const schemaVersion = bundle.schemaVersion ?? 0;
  if (createCheckpoint) await Checkpoints.create("before-import");

  const writes = new Map(); // store name -> records to clear+put
  // v11 ids ride verbatim when portable; anything else derives the
  // deterministic legacy id from the recorded name (repair-not-reject,
  // like slot ids). Mirrors native ImportService.importedExerciseID.
  const importedID = (dtoId, name) =>
    (schemaVersion >= 11 && isPortableUUID(dtoId) ? dtoId : (name ? C.exerciseLegacyID(name) : null));
  const importedPrograms = bundle.programs?.map(({ id, ...program }) => normalizeProgram({
    ...program,
    // Template origin is data, not an enum: carried verbatim from v11
    // bundles, never guessed for older ones.
    templateId: schemaVersion >= 11 ? program.templateId || null : null,
    uuid: typeof id === "string" ? id : stableID(`program:${program.name}`),
  }));

  // Slot ids are validated for uniqueness WITHIN a program, so a hand-edited
  // bundle can carry the same id on two of them. programSlotId is what banked
  // sessions point at, and the launch-time repair scopes its duplicate
  // detection to a single program, so a cross-program duplicate would never be
  // cleaned up.
  //
  // Repaired rather than refused, unlike the program-file importer: a backup is
  // the recovery path of last resort and the app itself may have written the
  // duplicate. The first occurrence keeps its id so the most history stays
  // bound; later ones are re-derived deterministically, the same way
  // normalizeProgram mints a missing id.
  let repairedSlotIDs = 0;
  if (importedPrograms) {
    const seen = new Set();
    for (const program of importedPrograms) {
      for (const day of program.days || []) {
        for (const [kind, slots] of [["lift", day.lifts || []], ["accessory", day.accessories || []]]) {
          // Slot-order ties were already resolved to the authored array
          // sequence by normalizeProgram above (normalizeDaySlotOrders).
          slots.forEach((slot, index) => {
            if (slot.id && !seen.has(slot.id)) { seen.add(slot.id); return; }
            if (slot.id) repairedSlotIDs += 1;
            let candidate = stableID(`slot:${program.uuid}:day:${day.order ?? 0}:${kind}:${index}:repair`);
            let salt = 0;
            while (seen.has(candidate)) {
              salt += 1;
              candidate = stableID(`slot:${program.uuid}:day:${day.order ?? 0}:${kind}:${index}:repair:${salt}`);
            }
            slot.id = candidate;
            seen.add(candidate);
          });
        }
      }
    }
  }
  const knownPrograms = importedPrograms || await Programs.all();
  const programsById = new Map(knownPrograms.flatMap((p) => [[p.id, p], [p.uuid, p]]));
  const programsByName = new Map(knownPrograms.map((p) => [p.name, p]));
  const importProgramTag = (tag) => {
    if (!tag) return null;
    const program = programsById.get(tag.programId) || programsByName.get(tag.programName);
    return {
      programId: program?.uuid ?? tag.programId ?? null,
      programName: tag.programName || program?.name || null,
      cycleNumber: tag.cycleNumber ?? null,
      week: tag.week ?? null,
      dayIndex: tag.dayIndex ?? null,
      planNames: tag.planNames || [],
    };
  };
  const knownExercises = bundle.exercises || await Exercises.all();
  const exerciseByName = new Map(knownExercises.map((exercise) => [exercise.name, exercise]));

  if (bundle.sessions) {
    writes.set("sessions", bundle.sessions.map((s) => ({
      ...(s.id ? { id: s.id } : {}),
      // Version-0 bundles only exported completed sessions, so absence means
      // completed. Version 1 preserves open sessions explicitly.
      date: s.date, notes: s.notes || "", isCompleted: s.isCompleted !== false,
      completedAt: s.completedAt || null,
      programTemplateId: schemaVersion >= 11 ? s.programTemplateId || null : null,
      gymId: s.gymId || null, gymName: s.gym || null,
      programTag: importProgramTag(s.programTag),
      ...(s.tfhPolicyId != null ? {tfhPolicyId:s.tfhPolicyId,tfhContext:s.tfhContext ?? null,
        tfhExcludedFromProgression:s.tfhExcludedFromProgression ?? null} : {}),
      // v12 typed ad-hoc activity facts. Values — the kind included —
      // restore verbatim; absence stays absent
      // (INV-WOOD-WORK-DOES-NOT-GUESS). Not gated on the declared version:
      // validateBackup has already proven any object present, and a bundle
      // that carries the facts never drops them (INV-WOOD-WORK-ROUND-TRIPS).
      // Mirrors native ImportService.
      ...(s.activity ? { activity: portableActivity(s.activity) } : {}),
      exercises: (s.exercises || []).map((e, oi) => ({
        ...(e.tfhAnchor != null ? {tfhAnchor:e.tfhAnchor} : {}),
        order: oi, exerciseName: e.name, exerciseId: importedID(e.exerciseId, e.name), notes: e.notes || "", phase: recoverPhase(e.phase),
        programRole: e.role || null, programSlotId: e.programSlotId || null, barId: e.barId || null,
        barIdManual: e.barIdManual === true,
        plannedWeightLb: e.plannedWeightLb ?? null, targetWeightLb: e.targetWeightLb ?? null,
        plannedSets: e.plannedSets ?? null, plannedReps: e.plannedReps ?? null,
        plannedDurationSeconds: e.plannedDurationSeconds ?? null,
        fallbackWeightLb: e.fallbackWeightLb ?? null,
        prescriptionStyle: e.prescriptionStyle || null,
        sets: (e.sets || []).map((x, si) => ({
          ...(x.tfhBenchmark != null ? {tfhBenchmark:x.tfhBenchmark} : {}),
          order: si, weightLb: x.weightLb, reps: x.reps,
          targetWeightLb: x.targetWeightLb ?? null, plannedWeightLb: x.plannedWeightLb ?? null,
          plannedReps: x.plannedReps ?? null, plannedDurationSeconds: x.plannedDurationSeconds ?? null,
          prescriptionBlock: C.resolvedPrescriptionBlock(x),
          isWarmup: !!x.isWarmup, isPerSide: !!x.isPerSide,
          status: x.status || (s.isCompleted !== false ? "completed" : "planned"),
          loadBasis: C.LOAD_BASES.includes(x.loadBasis) ? x.loadBasis : C.resolvedLoadBasis(exerciseByName.get(e.name)),
          implementCount: x.implementCount || C.resolvedImplementCount(exerciseByName.get(e.name)),
          enteredUnit: x.enteredUnit || "lb", flags: x.flags || [], bodyFlagSite: normalizeBodySite(x.bodyFlagSite), bodyFlagNote: x.bodyFlagNote || null,
          durationSeconds: x.durationSeconds ?? null, distanceMiles: x.distanceMiles ?? null,
          ...(x.flights != null ? { flights: x.flights } : {}),
          ...(x.inclinePercent != null ? { inclinePercent: x.inclinePercent } : {}),
          autoregReason: x.autoregReason || null,
        })),
      })),
    })));
  }
  if (bundle.bodyweight) writes.set("bodyweight", bundle.bodyweight.map((b) => ({ date: b.date, weightLb: b.weightLb, bodyFatPercent: b.bodyFatPercent ?? null, milestoneLabel: b.milestoneLabel || null })));
  // A v<=5 bundle's `protein` array is ignored: schema 6 removed the store,
  // so there is nowhere to put it and nothing that would read it back.
  if (bundle.checkIns) writes.set("checkins", bundle.checkIns.map((c) => ({ date: c.date, site: normalizeBodySite(c.site), response: c.response, note: c.note || "" })));
  if (bundle.milestones) writes.set("milestones", bundle.milestones.map((m) => ({ date: m.date, exerciseName: m.exercise || null, exerciseId: importedID(m.exerciseId, m.exercise), kind: m.kind, label: m.label })));
  if (importedPrograms) {
    importedPrograms.forEach(p=>C.tfhValidateProgram(p));
    writes.set("programs", importedPrograms);
  }
  if (bundle.tracks) writes.set("tracks", bundle.tracks.map((t) => ({
    ...t, exerciseId: importedID(t.exerciseId, t.exerciseName),
  })));
  // V10 spans; a v<=9 bundle has none and leaves current intervals alone.
  if (bundle.intervals) writes.set("intervals", bundle.intervals.map((interval) => normalizeInterval(interval)));
  // Gyms are kept as-is except barcodeImage, which must be an inline base64
  // data:image/* URL — exactly what the gym editor's FileReader produces. A
  // remote URL smuggled into a backup would otherwise beacon the user's IP to
  // an attacker-chosen host every time the gym card renders. (SVG-as-img can't
  // load external resources, so no per-MIME allowlist is needed.)
  const isInlineImage = (v) => typeof v === "string" && /^data:image\/[\w.+-]+;base64,/i.test(v);
  if (bundle.gyms) writes.set("gyms", bundle.gyms.map((g) => ({
    ...g,
    barcodeImage: isInlineImage(g.barcodeImage) ? g.barcodeImage : null,
    // Pre-v15 bundles carry no theme: restore as custom, never re-infer.
    plateTheme: isPlateThemeID(g.plateTheme) ? g.plateTheme : "custom",
  })));
  if (bundle.exercises) writes.set("exercises", bundle.exercises.map((exercise) => normalizeExercise({
    ...exercise, watchSite: normalizeBodySite(exercise.watchSite), gateSite: normalizeBodySite(exercise.gateSite),
  })));
  if (bundle.coachingDecisions) writes.set("coachingDecisions", bundle.coachingDecisions.map((decision) => ({
    ...decision,
    programId: decision.programId,
    ruleId: decision.ruleId,
    recommendationId: decision.recommendationId,
  })));
  // restSeedStampsCleared describes the EXERCISE LIBRARY's migration state, so
  // it follows the bundle only when the library itself was restored from it:
  // a settings-only restore keeps the store's current marker (else the next
  // syncLibrary would re-clear over an untouched library — and could eat a
  // user-set rest that happens to equal a retired stamp), and a library
  // restored with no settings riding along is of unknown vintage, so the
  // marker resets and the next launch re-checks the stamps.
  if (bundle.settings) {
    const s = { ...normalizeSettings(bundle.settings), id: "app" };
    if (!bundle.exercises) {
      const cur = await get("settings", "app");
      if (cur && cur.restSeedStampsCleared !== undefined) s.restSeedStampsCleared = cur.restSeedStampsCleared;
      else delete s.restSeedStampsCleared;
      if (cur && cur.loadSemanticsMigrated !== undefined) s.loadSemanticsMigrated = cur.loadSemanticsMigrated;
      else delete s.loadSemanticsMigrated;
      if (cur && cur.verticalPullMainsPromoted !== undefined) s.verticalPullMainsPromoted = cur.verticalPullMainsPromoted;
      else delete s.verticalPullMainsPromoted;
    }
    writes.set("settings", [s]);
  } else if (bundle.exercises) {
    const cur = await get("settings", "app");
    if (cur) writes.set("settings", [{ ...cur, restSeedStampsCleared: false, loadSemanticsMigrated: false,
      verticalPullMainsPromoted: false }]);
  }

  const stores = [...writes.keys()];
  if (!stores.length) throw new Error("Not a Cadence backup");
  // runAll aborts wholesale on a synchronous put() throw (bad record), so the
  // queued clears can't auto-commit around a failed import.
  await runAll(stores, "readwrite", (os) => {
    for (const [store, records] of writes) {
      const s = os(store);
      s.clear();
      for (const r of records) s.put(r);
    }
  });
  // The sessions store was just replaced wholesale: any stopwatch record
  // belongs to the pre-import world, and web session ids are small
  // autoincrement integers that collide across installs — left alive, the
  // record would graft the old stopwatch onto an unrelated imported session.
  if (writes.has("sessions")) clearAnyClockRecord();
  // The gym-tag day stamp describes the pre-import install's day; a restored
  // phone must get its prominent tag (and first-launch auto-show) back.
  clearGymTagDay();
  return { repairedSlotIDs };
}

export async function wipeAll({ preserveCheckpoints = false } = {}) {
  const stores = Object.keys(STORES).filter((name) => !preserveCheckpoints || name !== "checkpoints");
  await runAll(stores, "readwrite", (os) => { for (const name of stores) os(name).clear(); });
  // A wiped stopwatch must not outlive the wipe: a restored backup could
  // reuse the session id and resurrect it.
  clearAnyClockRecord();
  clearGymTagDay();
  const db = _db;
  _db = null;
  _opening = null;
  db?.close();
}
