import {appendFileSync} from 'node:fs';
import {pathToFileURL} from 'node:url';

// These display names are also branch protection contexts.
export const FAST_SUITES = ['CadenceCore tests (Linux)', 'Web tests (parity + smoke)'];

// The latest pull_request attempt for the exact head is the only usable run.
export function latestRun(runs, sha) {
  return runs.filter(r => r.head_sha === sha && r.event === 'pull_request')
    .sort((a,b) => b.id-a.id)[0] || null;
}

// 'success' once every fast suite has passed; 'failed' as soon as one of them
// fails, or when the run has already ended without producing them (cancelled,
// preflight failure); otherwise 'pending'.
export function fastSuiteState(run, jobs) {
  if (!run) return 'pending';
  const byName = new Map((jobs || []).map(j => [j.name, j]));
  const suites = FAST_SUITES.map(name => byName.get(name));
  if (suites.some(j => j && j.status === 'completed' && j.conclusion !== 'success')) return 'failed';
  if (suites.every(j => j && j.status === 'completed' && j.conclusion === 'success')) return 'success';
  if (run.status === 'completed') return 'failed';
  return 'pending';
}

// A label attached after the CI event can use its exact validation result.
// Otherwise the CI workflow reads the live label after validation.
export function captureState(run, jobs) {
  if (run?.status === 'completed' && run.conclusion !== 'success') return 'failed';
  const fast = fastSuiteState(run, jobs);
  if (fast !== 'success') return fast;
  const gates = jobs.filter(job => job.name === 'App build (macOS)');
  if (gates.length === 1 && gates[0].status === 'completed') {
    return gates[0].conclusion === 'success' ? 'success' : 'failed';
  }
  return gates.length > 1 || run.status === 'completed' ? 'failed' : 'pending';
}

async function main() {
  const {GH_REPO, HEAD_SHA, GH_TOKEN} = process.env;
  if (!/^[a-zA-Z0-9_.-]+\/[a-zA-Z0-9_.-]+$/.test(GH_REPO || '') || !/^[a-f0-9]{40}$/.test(HEAD_SHA || '') || !GH_TOKEN) {
    throw new Error('Repository, exact head SHA and read-only Actions token are required');
  }
  const headers = {Authorization:`Bearer ${GH_TOKEN}`, Accept:'application/vnd.github+json'};
  const read = async (url) => {
    const response = await fetch(url, {headers, signal:AbortSignal.timeout(20000)});
    if (!response.ok) throw new Error(`Reading CI failed: HTTP ${response.status}`);
    return response.json();
  };
  const runs = await read(`https://api.github.com/repos/${GH_REPO}/actions/workflows/ci.yml/runs?event=pull_request&head_sha=${HEAD_SHA}&per_page=30`);
  const run = latestRun(runs.workflow_runs, HEAD_SHA);
  const jobs = run ? (await read(`https://api.github.com/repos/${GH_REPO}/actions/runs/${run.id}/jobs?filter=latest&per_page=100`)).jobs : [];
  const state = captureState(run, jobs);
  if (state === 'failed') throw new Error('The latest CI attempt did not pass the required checks');
  if (state === 'pending') {
    console.log('Validation is pending. CI will check this label after the required jobs pass.');
    return;
  }
  appendFileSync(process.env.GITHUB_OUTPUT, `sha=${HEAD_SHA}\n`);
}
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) await main();
