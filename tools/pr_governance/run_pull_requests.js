'use strict';

// Open pull requests whose current head is exactly the commit a workflow_run ran on, from the same head repository. Every source is gathered: `run.pull_requests` is empty for fork runs and may name closed or retargeted pull requests, and the commit association also lists stacked siblings that merely contain the commit.
async function openPullRequestsForRun({ github, owner, repo, run }) {
  const candidates = [];

  for (const entry of run.pull_requests || []) {
    if (!entry?.number) continue;
    const { data } = await github.rest.pulls.get({ owner, repo, pull_number: entry.number });
    candidates.push(data);
  }

  if (run.head_sha) {
    const associated = await github.paginate(github.rest.repos.listPullRequestsAssociatedWithCommit, { owner, repo, commit_sha: run.head_sha, per_page: 100 });
    candidates.push(...associated);
  }

  const headOwner = run.head_repository?.owner?.login;
  if (headOwner && run.head_branch) {
    const listed = await github.paginate(github.rest.pulls.list, { owner, repo, state: 'open', head: `${headOwner}:${run.head_branch}`, per_page: 100 });
    candidates.push(...listed);
  }

  const numbers = new Set();
  for (const pr of candidates) {
    if (!pr?.number) continue;
    if (pr.state !== 'open') continue;
    if (!run.head_sha || pr.head?.sha !== run.head_sha) continue;
    if (!run.head_repository?.full_name || pr.head?.repo?.full_name !== run.head_repository.full_name) continue;
    numbers.add(pr.number);
  }
  return [...numbers].sort((a, b) => a - b);
}

module.exports = { openPullRequestsForRun };
