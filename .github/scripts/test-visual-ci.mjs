import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {FAST_SUITES, latestRun, fastSuiteState, captureState} from './wait-for-visual-ci.mjs';
const sha='a'.repeat(40);
const run={id:1,head_sha:sha,event:'pull_request',status:'in_progress',conclusion:null};
const done=(name,conclusion='success')=>({name,status:'completed',conclusion});
const running=(name)=>({name,status:'in_progress',conclusion:null});
const [core,web]=FAST_SUITES;
// Only the latest pull_request attempt for the exact head counts.
assert.equal(latestRun([],sha),null);
assert.equal(latestRun([run],sha),run);
assert.equal(latestRun([{...run,head_sha:'b'.repeat(40)}],sha),null);
assert.equal(latestRun([{...run,event:'push'}],sha),null);
assert.equal(latestRun([run,{...run,id:2}],sha).id,2);
// The two portable suites can pass before native validation finishes.
assert.equal(fastSuiteState(null,[]),'pending');
assert.equal(fastSuiteState(run,[]),'pending');
assert.equal(fastSuiteState(run,[done(core),running(web)]),'pending');
assert.equal(fastSuiteState(run,[done(core),done(web),running('Unsigned device build')]),'success');
assert.equal(fastSuiteState({...run,status:'completed',conclusion:'failure'},[done(core),done(web),done('Unsigned device build','failure')]),'success');
for (const conclusion of ['failure','cancelled','skipped','timed_out','neutral']) {
  assert.equal(fastSuiteState(run,[done(core),done(web,conclusion)]),'failed');
}
// A run that ended without those suites (preflight failure, superseded) never will.
assert.equal(fastSuiteState({...run,status:'completed',conclusion:'cancelled'},[done('Preflight + classify')]),'failed');
// A late label needs the completed aggregate too. In #423 the portable
// suites went green 24 minutes before native validation finished.
const fast = [done(core), done(web)];
const aggregate = 'App build (macOS)';
assert.equal(captureState(null, []), 'pending');
assert.equal(captureState(run, fast), 'pending');
assert.equal(captureState(run, [...fast, running(aggregate)]), 'pending');
assert.equal(captureState(run, [...fast, done(aggregate)]), 'success');
assert.equal(captureState({...run, status:'completed', conclusion:'cancelled'}, [...fast, done(aggregate)]), 'failed');
assert.equal(captureState({...run, status:'completed', conclusion:'success'}, fast), 'failed');
assert.equal(captureState({...run, status:'completed'}, fast), 'failed');
assert.equal(captureState(run, [...fast, done(aggregate), done(aggregate)]), 'failed');
for (const result of ['failure', 'cancelled', 'skipped', 'timed_out', 'neutral']) {
  assert.equal(captureState(run, [...fast, done(aggregate, result)]), 'failed');
  assert.equal(captureState(run, [done(web, result), done(core), done(aggregate)]), 'failed');
}
const ci=readFileSync('.github/workflows/ci.yml','utf8');
for (const name of FAST_SUITES) assert.ok(ci.includes(`name: ${name}`), `${name} is a CI job name`);
const workflow=readFileSync('.github/workflows/visual-proof.yml','utf8');
assert.ok(workflow.includes("contains(github.event.pull_request.labels.*.name, 'visual-proof')"));
assert.ok(workflow.includes('github.event.pull_request.head.repo.full_name == github.repository'));
assert.ok(workflow.includes('needs: gate'));
assert.ok(workflow.includes('workflow_call:'));
assert.ok(workflow.includes("types: [labeled, synchronize]"));
assert.ok(!workflow.includes('ready_for_review'));
assert.ok(workflow.includes("github.event.label.name != 'visual-proof'"));
assert.ok(workflow.includes('.head.sha == $sha'));
assert.equal(workflow.split("if: needs.gate.outputs.sha != ''").length - 1, 4);
assert.ok(workflow.includes('ref: ${{ needs.gate.outputs.sha }}'));
assert.ok(!workflow.includes('pull_request_target'));
assert.ok(!workflow.includes('write')); // no elevated token on code execution
assert.ok(workflow.includes('persist-credentials: false'));

// An invalid -only-testing filter can build an app and boot a simulator
// before XCTest reports zero tests. Resolve each selection in preflight.
// The result-bundle checks still prove which tests actually ran.
const comparison = readFileSync('.github/workflows/equipment-context-proof.yml', 'utf8');
for (const yaml of [ci, workflow, comparison]) {
  const selectors = yaml.matchAll(/-only-testing:(Cadence(?:Watch|VisualProof)UITests)\/(\w+)(?:\/(\w+))?/g);
  for (const [, target, suite, name] of selectors) {
    const swift = readFileSync(`${target}/${suite}.swift`, 'utf8');
    assert.match(swift, new RegExp(`class ${suite}\\s*:\\s*XCTestCase`));
    if (name) assert.match(swift, new RegExp(`^\\s*func ${name}\\(\\)`, 'm'), name);
  }
}

// Run on the gate before a Mac boots. Keep each original full-size phone
// test exactly once, apart from the deliberate repeats at the edge widths.
const capture = workflow.slice(workflow.indexOf('\n  capture:'), workflow.indexOf('\n  web-replay:'));
const replay = workflow.slice(workflow.indexOf('\n  web-replay:'), workflow.indexOf('\n  edge-widths:'));
const selected = [...capture.matchAll(/-only-testing:CadenceVisualProofUITests\/(\w+\/\w+)/g)].map(m => m[1]);
const original = [1, 2, 3, 4, 5, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23];
const source = readFileSync('CadenceVisualProofUITests/VisualProofUITests.swift', 'utf8');
const expected = original.map(id => {
  const prefix = 'test' + String(id).padStart(2, '0');
  const name = source.match(new RegExp('func (' + prefix + '\\w+)\\('));
  assert.ok(name, 'Missing Swift test ' + prefix);
  return 'VisualProofUITests/' + name[1];
});
expected.push('RenderLabUITests/testRenderLab');
assert.deepEqual(selected.sort(), expected.sort());
assert.ok(capture.includes('node web/tools/check-native-bumper-capture.mjs'));
assert.ok(!capture.includes('capture-design-pass.mjs'));
assert.ok(replay.includes('needs: [gate, capture]'));
assert.ok(replay.includes('node web/tools/capture-design-pass.mjs'));
assert.ok(!replay.includes('xcodebuild'));
console.log('Opt-in visual CI gating tests passed');
