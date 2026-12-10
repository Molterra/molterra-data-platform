import { readFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';

// GitHub lists submitted reviews in chronological order. A comment leaves the
// prior decision in force. A dismissal invalidates it without reviving an older approval.
export function evaluateSignoffs(pr, reviews, writers) {
  const decisions = new Map();
  const eligible = new Set(writers);
  for (const review of reviews) {
    if (review.user?.type !== 'User' || review.user.id === pr.user.id || !eligible.has(review.user.id)) continue;
    if (['APPROVED', 'CHANGES_REQUESTED', 'DISMISSED'].includes(review.state)) {
      decisions.set(review.user.id, review);
    }
  }
  let approvals = 0;
  let changesRequested = 0;
  for (const review of decisions.values()) {
    if (review.state === 'CHANGES_REQUESTED') changesRequested++;
    if (review.state !== 'APPROVED' || review.commit_id !== pr.head.sha) continue;
    const lines = (review.body_text ?? '').split(/\r?\n/).map(line => line.trim());
    const described = verb => lines.some(line => {
      if (!line.startsWith(verb + ' ')) return false;
      const detail = line.slice(verb.length + 1).trim();
      return /[\p{L}\p{N}]/u.test(detail) && !/^<[^>]*>$/.test(detail);
    });
    if (described('Reviewed') && described('Verified')) approvals++;
  }
  return { approvals, changesRequested, passed: approvals >= 2 && changesRequested === 0 };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const directory = process.argv[2];
  const read = file => JSON.parse(readFileSync(directory + '/' + file, 'utf8'));
  const pr = read('pr.json');
  if (pr.head.sha !== process.env.REVIEW_HEAD) {
    throw new Error('The PR head moved. Check the review run on the new commit.');
  }
  const result = evaluateSignoffs(pr, read('reviews.json'), read('writers.json'));
  console.log(`Human sign-offs for ${pr.head.sha}: ${result.approvals}/2. Outstanding requests for changes: ${result.changesRequested}.`);
  if (!result.passed) {
    console.log('Two different human collaborators must submit Approve reviews with Reviewed and Verified lines. See CONTRIBUTING.md.');
    process.exitCode = 1;
  }
}
