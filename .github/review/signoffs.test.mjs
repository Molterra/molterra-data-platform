import assert from 'node:assert/strict';
import test from 'node:test';
import { evaluateSignoffs } from './signoffs.mjs';

const pr = { user: { id: 1 }, head: { sha: 'current' } };
const writers = [1, 2, 3, 4, 5];
const evidence = 'Reviewed the handling of duplicate events.\nVerified the replay test passes.';
const approval = (id, extra) => ({
  state: 'APPROVED', user: { id, type: 'User' }, commit_id: 'current', body_text: evidence, ...extra,
});
const evaluate = reviews => evaluateSignoffs(pr, reviews, writers);

test('requires two different human writers, excluding the author, apps and read-only accounts', () => {
  assert.deepEqual(evaluate([approval(1), approval(2), approval(2), approval(3, { user: { id: 3, type: 'Bot' } }), approval(6)]),
    { approvals: 1, changesRequested: 0, passed: false });
  assert.equal(evaluate([approval(2), approval(3)]).passed, true);
});

test('requires a current approval plus written scope and verification', () => {
  for (const extra of [
    { commit_id: 'old' }, { body_text: '' }, { body_text: 'LGTM' }, { body_text: 'Reviewed parser' },
    { body_text: 'Reviewed <area>\nVerified <evidence>' }, { state: 'COMMENTED' }, { state: 'PENDING' },
  ]) {
    assert.equal(evaluate([approval(2), approval(3, extra)]).passed, false);
  }
  assert.equal(evaluate([approval(2), approval(3), approval(3, { state: 'COMMENTED' })]).passed, true);
});

test('a dismissal or edited empty approval cannot revive an earlier sign-off', () => {
  assert.equal(evaluate([approval(2), approval(3), approval(3, { state: 'DISMISSED' })]).passed, false);
  assert.equal(evaluate([approval(2), approval(3), approval(3, { body_text: '' })]).passed, false);
});

test('a trusted request for changes must be withdrawn, dismissed, or followed by approval', () => {
  const blocked = [approval(2), approval(3), approval(4, { state: 'CHANGES_REQUESTED', commit_id: 'old' })];
  assert.deepEqual(evaluate(blocked), { approvals: 2, changesRequested: 1, passed: false });
  assert.equal(evaluate([...blocked, approval(4, { state: 'DISMISSED' })]).passed, true);
  assert.equal(evaluate([...blocked, approval(4)]).passed, true);
});
