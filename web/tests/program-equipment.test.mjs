import assert from "node:assert/strict";
import "fake-indexeddb/auto";
import { JSDOM } from "jsdom";
const dom = new JSDOM('<body><div id="overlays"></div><div id="toast"></div></body>', { url: "https://cadence.invalid/app/" });
Object.assign(globalThis, { window: dom.window, document: dom.window.document,
  Node: dom.window.Node, localStorage: dom.window.localStorage });
const db = await import("../app/js/db.js");
const { programEditor } = await import("../app/js/views/settings.js");
const { applyProgramEquipmentPolicy, restrictProgramEquipment, assertProgramEquipmentAllowed } = await import("../app/js/program-equipment.js");
const { PROGRAM_TEMPLATES, createProgramFromTemplate } = await import("../app/js/templates.js");
await db.ensureSeeded();
const id = await db.Programs.save({ name: "Synthetic equipment boundary", equipmentPolicy: "any", isActive: true,
  cycleNumber: 4, currentWeek: 2, nextDayIndex: 0, focus: "strength", roundingLb: 5,
  days: [{ name: "Upper", order: 0,
    lifts: [{ exerciseName: "Single-arm DB Row", role: "main", baseWeightLb: 35, estimatedMaxLb: 45,
      revertToExerciseName: "Chest-supported Row", stallCount: 1 }],
    accessories: [{ exerciseName: "Face Pulls", sets: 3, minReps: 8, maxReps: 12, weightLb: 25, incrementLb: 5 },
      { exerciseName: "Push-ups", sets: 3, minReps: 8, maxReps: 12, weightLb: 0, incrementLb: 0 }] }] });
const program = await db.Programs.get(id);
const rowID = program.days[0].lifts[0].id;
const historyID = await db.Sessions.save({ isCompleted: true, date: "2026-01-02T12:00:00Z", programId: program.uuid,
  programName: program.name, exercises: [{ exerciseName: "Face Pulls", sets: [{ order: 0, weightLb: 25, reps: 8, status: "completed", flags: [] }] }] });
const history = await db.Sessions.get(historyID);
await programEditor(program);
const picker = [...document.querySelectorAll("select")].find((select) => [...select.options].some((option) => option.value === "freeWeightsOnly"));
assert.ok(picker, "equipment choice is available in the real program editor");
picker.value = "freeWeightsOnly";
picker.dispatchEvent(new window.Event("change"));
await new Promise((resolve) => setTimeout(resolve, 60));
const revised = await db.Programs.get(id);
assert.deepEqual(revised.days[0].accessories.map((slot) => slot.exerciseName), ["Push-ups"], "selecting the restriction removes the existing machine slot");
assert.equal(revised.days[0].lifts[0].revertToExerciseName, undefined, "rollover cannot reintroduce a machine");
assert.equal(revised.days[0].lifts[0].id, rowID);
assert.equal(revised.days[0].lifts[0].baseWeightLb, 35, "no replacement load is invented");
assert.deepEqual([revised.cycleNumber, revised.currentWeek, revised.nextDayIndex], [4, 2, 0]);
assert.deepEqual(await db.Sessions.get(historyID), history, "performed history is immutable under a preference edit");
const library = await db.Exercises.all();
assert.doesNotThrow(() => assertProgramEquipmentAllowed(revised, library));
assert.throws(() => assertProgramEquipmentAllowed({ ...program, equipmentPolicy: "freeWeightsOnly",
  days: [{ lifts: [], accessories: [{ exerciseName: "Face Pulls" }] }] }, library), /Face Pulls/);
assert.throws(() => restrictProgramEquipment({ ...program, days: [{ lifts: [{ exerciseName: "Missing definition" }] }] },
  "freeWeightsOnly", library), /library is missing/, "an unresolved identity must not be deleted as though it were a machine");

// New template blocks inherit the active restriction, including templates
// whose authored accessories contain cable work.
const template = PROGRAM_TEMPLATES.find((item) => item.days.some((day) => day.accessories.some((slot) => slot.exerciseName === "Face Pulls")));
assert.ok(template);
const newID = await createProgramFromTemplate(template);
const newProgram = await db.Programs.get(newID);
assert.equal(newProgram.equipmentPolicy, "freeWeightsOnly");
assert.doesNotThrow(() => assertProgramEquipmentAllowed(newProgram, library));

// An open workout must not lose its program composition or saved work.
const blocked = structuredClone(revised);
blocked.equipmentPolicy = "any";
blocked.days[0].accessories.push({ ...program.days[0].accessories[0], exerciseName: "Face Pulls" });
await db.Programs.save(blocked);
const openID = await db.Sessions.save({ date: "2026-01-03T12:00:00Z", isCompleted: false,
  programTag: { programId: blocked.uuid, programName: blocked.name, cycleNumber: 4, week: 2, dayIndex: 0 }, exercises: [] });
const before = await db.Programs.get(id);
await assert.rejects(() => applyProgramEquipmentPolicy(blocked, "freeWeightsOnly"), /Finish the current workout/);
assert.deepEqual(await db.Programs.get(id), before);
await db.Sessions.del(openID);

// A deleted program's stable ID must never pick up the restriction of a
// different program that happens to reuse its display name.
await db.Programs.save(revised);
const orphanID = await db.Sessions.save({ date: "2026-01-04T12:00:00Z", isCompleted: false,
  programTag: { programId: "00000000-0000-4000-8000-000000000099", programName: revised.name,
    cycleNumber: 1, week: 1, dayIndex: 0 }, exercises: [] });
const { openSession } = await import("../app/js/views/session.js");
await openSession(orphanID);
const logger = [...document.querySelectorAll(".overlay")].at(-1);
[...logger.querySelectorAll("button")].find((button) => button.textContent === "+ Add exercise").click();
await new Promise((resolve) => setTimeout(resolve, 60));
assert.ok([...document.querySelectorAll(".sheet")].at(-1).textContent.includes("Face Pulls"),
  "an unrelated same-name program cannot restrict an orphan session");
logger.querySelector(".overlay-head button").click();
await db.Sessions.del(orphanID);
// [INV-RUCK-CARRIES-ITS-LOAD] A timed warm-up keeps its programmed pack.
// Exercise type still matters. An ordinary walk must not inherit a load.
const { createSessionFromProgramDay } = await import("../app/js/views/session.js");
for (const [exerciseName, weightLb, expected] of [
  ["Ruck", 30, 30], ["Ruck", 0, 20], ["Walk", 30, 0], ["Sled Pull", 45, 45], ["Sled Push", 0, 0],
]) {
  const plan = await db.Programs.get(id);
  plan.equipmentPolicy = "any";
  plan.days[0].accessories = [{ ...plan.days[0].accessories[0], exerciseName, weightLb,
    sets: 1, targetSeconds: 420, capacityManaged: false }];
  const sessionID = await createSessionFromProgramDay(plan, plan.days[0]);
  const session = await db.Sessions.get(sessionID);
  const entry = session.exercises.find((e) => e.exerciseName === exerciseName);
  const [set] = entry.sets;
  const authored = exerciseName === "Walk" ? 0 : weightLb;
  assert.equal(entry.plannedWeightLb, authored);
  assert.equal(entry.targetWeightLb, authored);
  assert.equal(set.targetWeightLb, 0);
  assert.equal(set.weightLb, expected, exerciseName + " programmed load");
  assert.equal(set.plannedDurationSeconds, 420);
  assert.equal(set.status, "planned");
  await db.Sessions.del(sessionID);
}
// A warm-up remains a timed conditioning entry, but cannot bank a lifting day.
const { completeSession, sessionHasCompletedProgramInstruction } = await import("../app/js/views/session.js");
const { render: renderToday } = await import("../app/js/views/home.js");
const warmPlan = await db.Programs.get(id);
warmPlan.equipmentPolicy = "any";
const strengthDay = warmPlan.days[0];
const fixed = { exerciseName: "Stair Climber", sets: 1, minReps: 1, maxReps: 1, currentReps: 1,
  order: 1, targetSeconds: 420, durationStepSeconds: 0, conditioningEffort: "easy",
  weightLb: 0, incrementLb: 0, capacityManaged: false, maximumSets: 1 };
strengthDay.accessories.push(fixed);
await db.Programs.save(warmPlan);
await db.Programs.setActive(id);
const original = await db.Programs.get(id);
const day = original.days[0];
const host = document.createElement("main");
await renderToday(host);
const previewLine = "Warm-up · StairMaster · 7:00";
assert.ok(host.textContent.includes(previewLine));
host.querySelector(".today-hero .row").click();
const preview = [...document.querySelectorAll(".overlay")].at(-1);
assert.match(preview.textContent, /Warm-up · StairMaster · 7:00.*Lifts.*Single-arm DB Row/);
assert.ok(!preview.textContent.includes("Stair Climber"), "no duplicate accessory in preview");
preview.querySelector(".overlay-head button").click();
const warmID = await createSessionFromProgramDay(original, day);
const built = await db.Sessions.get(warmID);
assert.deepEqual(built.exercises.map((e) => e.exerciseName), ["Stair Climber", "Single-arm DB Row", "Push-ups"]);
assert.deepEqual(built.exercises.map((e) => e.order), [0, 1, 2]);
assert.deepEqual(built.programTag.planNames, ["Single-arm DB Row", "Push-ups", "Stair Climber"]);
assert.equal(built.exercises[0].programSlotId, day.accessories[1].id);
assert.equal(built.exercises[0].sets[0].isWarmup, true);
assert.equal(built.exercises[0].sets[0].prescriptionBlock, "conditioning");
built.exercises[0].sets[0].flights = 7;
built.exercises[0].sets[0].durationSeconds = 390;
await db.Sessions.save(built);
const activeLogger = () => [...document.querySelectorAll(".overlay")].at(-1);
const warmupSelect = () => activeLogger().querySelector('select[aria-label="Warm-up activity"]');
async function chooseWarmup(name) {
  const control = warmupSelect();
  control.value = name;
  assert.equal(control.value, name);
  control.dispatchEvent(new window.Event("change"));
  for (let attempt = 0; attempt < 50; attempt++) {
    if (!control.isConnected) return;
    await new Promise((resolve) => setTimeout(resolve, 10));
  }
  assert.fail("Warm-up selection did not redraw the logger");
}
await openSession(warmID);
assert.equal(warmupSelect().value, "Stair Climber");
assert.match(warmupSelect().textContent, /Rucking.*Treadmill walk.*Treadmill run.*StairMaster/);
await chooseWarmup("Ruck");
const ruck = (await db.Sessions.get(warmID)).exercises[0];
assert.equal(ruck.exerciseId, (await db.Exercises.byName("Ruck")).id);
assert.equal(ruck.programSlotId, day.accessories[1].id);
assert.equal(ruck.sets[0].durationSeconds, 390);
assert.equal(ruck.sets[0].plannedDurationSeconds, 420);
assert.equal(ruck.sets[0].flights, null);
assert.equal(ruck.sets[0].weightLb, 20);
assert.equal(ruck.sets[0].plannedWeightLb, built.exercises[0].sets[0].plannedWeightLb);
assert.match(activeLogger().querySelector(".emphasized").textContent, /20 lb/);
assert.doesNotMatch(activeLogger().querySelector(".emphasized").textContent, /Dropping load|\+ Set/);
activeLogger().querySelector(".overlay-head button").click();
assert.equal(await createSessionFromProgramDay(original, day), warmID, "resume the same session after switching");
await openSession(warmID);
assert.equal(warmupSelect().value, "Ruck");
await chooseWarmup("Walk");
const walk = await db.Sessions.get(warmID);
assert.equal(walk.exercises[0].sets[0].weightLb, 0);
assert.deepEqual(walk.exercises.slice(1), built.exercises.slice(1));
assert.deepEqual(await db.Programs.get(id), original);
const stalePicker = warmupSelect();
const tapWarmup = (label) => [...activeLogger().querySelectorAll(".emphasized button")].find((b) => b.textContent === label).click();
tapWarmup("Log warm-up");
assert.equal(warmupSelect(), null, "cannot replace logged work");
stalePicker.value = "Run";
stalePicker.dispatchEvent(new window.Event("change"));
assert.match(activeLogger().querySelector(".emphasized").textContent, /Single-arm DB Row/);
activeLogger().querySelector(".overlay-head button").click();
// The logger serializes writes after outstanding operations.
await new Promise((resolve) => setImmediate(resolve));
const logged = await db.Sessions.get(warmID);
assert.equal(logged.exercises[0].exerciseName, "Walk");
assert.equal(logged.exercises[0].sets[0].status, "completed");
assert.equal(sessionHasCompletedProgramInstruction(logged), false);
await completeSession(logged);
assert.deepEqual(await db.Programs.get(id), original, "a warm-up alone cannot advance the program");
// [INV-TIMED-WARMUP-ACTIVITY] History counts the completed walk, with no lifting credit.
const historyHost = document.createElement("main");
const { render: renderHistory } = await import("../app/js/views/history.js");
await renderHistory(historyHost);
[...historyHost.querySelectorAll("button")].find((b) => b.textContent === "Log").click();
for (let i = 0; i < 50 && !historyHost.querySelector(".card.list .row"); i++) {
  await new Promise((resolve) => setTimeout(resolve, 10));
}
historyHost.querySelector(".card.list .row").click();
assert.match(activeLogger().textContent, /Walk1 completed set/);
assert.match(activeLogger().textContent, /0work sets/);
activeLogger().querySelector(".overlay-head button").click();
const nextID = await createSessionFromProgramDay(original, day);
assert.equal((await db.Sessions.get(nextID)).exercises[0].exerciseName, "Stair Climber");
await db.Sessions.del(nextID);
const intervalDay = structuredClone(day);
intervalDay.accessories[1].conditioningEffort = "interval";
const intervalID = await createSessionFromProgramDay(original, intervalDay);
const interval = await db.Sessions.get(intervalID);
assert.equal(interval.exercises.at(-1).exerciseName, "Stair Climber");
assert.equal(interval.exercises.at(-1).sets[0].isWarmup, false);
await openSession(intervalID);
assert.equal(warmupSelect(), null, "leave regular conditioning alone");
activeLogger().querySelector(".overlay-head button").click();
await db.Sessions.del(intervalID);
await db.Programs.save(revised);
const restrictedID = await createSessionFromProgramDay(revised, revised.days[0]);
await openSession(restrictedID);
await chooseWarmup("Stair Climber");
let restricted = await db.Sessions.get(restrictedID);
assert.equal(restricted.exercises[0].exerciseName, "Stair Climber");
assert.equal(restricted.exercises[0].sets[0].durationSeconds, 600);
assert.equal(restricted.exercises[0].programSlotId ?? null, null);
assert.equal(await createSessionFromProgramDay(revised, revised.days[0]), restrictedID);
assert.deepEqual(await db.Programs.get(id), revised, "warm-ups do not relax the plan's equipment filter");
// A delayed choice must preserve a still-planned edit from another window.
restricted.exercises[0].sets[0].durationSeconds = 515;
restricted.exercises[1].sets[0].weightLb = 40;
await db.Sessions.save(restricted);
await chooseWarmup("Run");
assert.deepEqual(await db.Sessions.get(restrictedID), restricted);
assert.equal(warmupSelect().value, "Stair Climber");
await chooseWarmup("Run");
restricted = await db.Sessions.get(restrictedID);
assert.equal(restricted.exercises[0].exerciseName, "Run");
assert.equal(restricted.exercises[0].sets[0].durationSeconds, 515);
assert.equal(restricted.exercises[1].sets[0].weightLb, 40);
// A delayed selection must not overwrite a verdict from another open logger.
restricted.exercises[0].sets[0].status = "completed";
await db.Sessions.save(restricted);
await chooseWarmup("Walk");
assert.equal(warmupSelect(), null);
assert.deepEqual(await db.Sessions.get(restrictedID), restricted);
activeLogger().querySelector(".overlay-head button").click();
await db.Sessions.del(restrictedID);
const optional = { ...revised, equipmentPolicy: "any" };
await db.Programs.save(optional);
const optionalID = await createSessionFromProgramDay(optional, optional.days[0]);
await db.Exercises.save({ ...await db.Exercises.byName("Bike"), gateStatus: "shelved" });
await openSession(optionalID);
assert.ok(![...warmupSelect().options].some((o) => o.value === "Bike"));
await chooseWarmup("Walk");
await chooseWarmup("Run");
const after = await db.Sessions.get(optionalID);
assert.equal(after.exercises.length, 3);
assert.equal(after.exercises[0].exerciseName, "Run");
assert.equal(after.exercises[0].sets[0].durationSeconds, 600);
assert.equal(after.exercises[0].sets[0].isWarmup, true);
assert.equal(after.exercises[0].programSlotId ?? null, null);
assert.equal(await createSessionFromProgramDay(optional, optional.days[0]), optionalID);
tapWarmup("Skip");
assert.equal(warmupSelect(), null);
assert.match(activeLogger().querySelector(".emphasized").textContent, /Single-arm DB Row/);
await new Promise((resolve) => setImmediate(resolve));
assert.equal((await db.Sessions.get(optionalID)).exercises[0].sets[0].status, "skipped");
activeLogger().querySelector(".overlay-head button").click();
console.log("Equipment policy, recorded work and conditioning loads passed.");
dom.window.close();
