'use strict';

const test = require('node:test');
const assert = require('node:assert');
const { openPullRequestsForRun } = require('./run_pull_requests');

const SHA = 'a'.repeat(40);
const pr = (number, over = {}) => ({ number, state: 'open', head: { sha: SHA, repo: { full_name: 'fork/bull' } }, ...over });

function make({ get = [], associated = [], listed = [] }) {
  const byNumber = new Map(get.map((p) => [p.number, p]));
  const github = {
    rest: {
      pulls: { get: async ({ pull_number }) => ({ data: byNumber.get(pull_number) }), list: () => {} },
      repos: { listPullRequestsAssociatedWithCommit: () => {} },
    },
  };
  github.paginate = async (fn) => {
    if (fn === github.rest.repos.listPullRequestsAssociatedWithCommit) return associated;
    if (fn === github.rest.pulls.list) return listed;
    return assert.fail('unexpected paginate');
  };
  return github;
}
const run = (over = {}) => ({ head_sha: SHA, head_branch: 'feat', head_repository: { full_name: 'fork/bull', owner: { login: 'fork' } }, pull_requests: [], ...over });
const resolve = (sources, r) => openPullRequestsForRun({ github: make(sources), owner: 'o', repo: 'r', run: r });

test('payload PR that is closed is excluded', async () => {
  const result = await resolve({ get: [pr(1, { state: 'closed' })] }, run({ pull_requests: [{ number: 1 }] }));
  assert.deepStrictEqual(result, []);
});

test('associated PR with a different head sha is excluded', async () => {
  const sibling = pr(2, { head: { sha: 'b'.repeat(40), repo: { full_name: 'fork/bull' } } });
  assert.deepStrictEqual(await resolve({ associated: [sibling, pr(3)] }, run()), [3]);
});

test('fork PR with empty run.pull_requests is found via the head list', async () => {
  assert.deepStrictEqual(await resolve({ listed: [pr(4)] }, run()), [4]);
});

test('same PR from several sources is returned once', async () => {
  const p = pr(5);
  assert.deepStrictEqual(await resolve({ get: [p], associated: [p], listed: [p] }, run({ pull_requests: [{ number: 5 }] })), [5]);
});

test('multiple matching PRs are all returned, sorted', async () => {
  assert.deepStrictEqual(await resolve({ get: [pr(9)], associated: [pr(7)], listed: [pr(8)] }, run({ pull_requests: [{ number: 9 }] })), [7, 8, 9]);
});

test('different head repository is excluded', async () => {
  const other = pr(6, { head: { sha: SHA, repo: { full_name: 'other/bull' } } });
  const noRepo = pr(10, { head: { sha: SHA, repo: null } });
  assert.deepStrictEqual(await resolve({ associated: [other, noRepo], listed: [other] }, run()), []);
});
