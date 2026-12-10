import assert from 'node:assert/strict';
import { test } from 'node:test';
import { createHostedPilotLogic, hostedPilotLogicFromEnv, summarizeSyntheticPilot } from './summary.ts';

const summary = 'The synthetic pilot has one approved groceries contribution.';
const insufficient = 'There are no eligible synthetic contributions to summarize.';
const refused = 'This pilot provides aggregate summaries only.';
const config = {
  origin: 'https://molterra.palantirfoundry.com',
  ontology: 'synthetic-pilot',
  queryApiName: 'com.molterra.pilot.summarizeSyntheticPurchases',
  token: 'unit-test-value',
};

test('the isolated fixture summarizes one approved contribution and reports an empty category after deletion', async () => {
  assert.deepEqual(await summarizeSyntheticPilot(1, 'category_counts'), { status: 'summary', text: summary });
  assert.deepEqual(await summarizeSyntheticPilot(0, 'category_counts'), { status: 'insufficient_data', text: insufficient });
  for (const count of [-1, 2, 0.5, NaN]) {
    await assert.rejects(summarizeSyntheticPilot(count, 'category_counts'), /zero or one/);
  }
});

test('participant drill-down, free text and structured requests are refused before contacting AIP', async () => {
  const unexpectedCall = async () => { throw new Error('Unexpected AIP call'); };
  for (const request of ['participant_history', 'Find a person in this dataset', { requestKind: 'category_counts', id: 'test' }]) {
    assert.deepEqual(await summarizeSyntheticPilot(1, request, unexpectedCall), { status: 'refused', text: refused });
  }
});

test('hosted summaries execute the query for both states with only the declared aggregate parameters', async () => {
  const counts: number[] = [];
  const runLogic = createHostedPilotLogic(config, async (url, init) => {
    assert.equal(String(url), config.origin + '/api/v2/ontologies/synthetic-pilot/queries/com.molterra.pilot.summarizeSyntheticPurchases/execute');
    assert.equal(init?.method, 'POST');
    assert.equal(init?.redirect, 'error');
    assert.ok(init?.signal);
    assert.equal(new Headers(init?.headers).get('Authorization'), 'Bearer ' + config.token);
    const count = counts.length === 0 ? 1 : 0;
    assert.deepEqual(JSON.parse(String(init?.body)), { parameters: { groceriesCount: count, requestKind: 'category_counts' } });
    counts.push(count);
    return Response.json({ value: count === 1 ? summary : insufficient });
  });

  assert.deepEqual(await summarizeSyntheticPilot(1, 'category_counts', runLogic), { status: 'summary', text: summary });
  assert.deepEqual(await summarizeSyntheticPilot(0, 'category_counts', runLogic), { status: 'insufficient_data', text: insufficient });
  assert.deepEqual(counts, [1, 0]);
});

test('a stale hosted count, an invalid response and service errors fail the evaluation without echoing response contents', async () => {
  for (const [response, message] of [
    [Response.json({ value: summary }), 'The hosted AIP summary failed its expected-output evaluation.'],
    [Response.json({ value: { participant: 'private' } }), 'The hosted AIP query must return a string.'],
    [new Response('private invalid response'), 'The hosted AIP query returned invalid JSON.'],
    [new Response('private service error', { status: 403 }), 'Foundry AIP query failed (HTTP 403).'],
  ] as const) {
    const runLogic = createHostedPilotLogic(config, async () => response);
    await assert.rejects(summarizeSyntheticPilot(0, 'category_counts', runLogic), { message });
  }
});

test('hosted logic requires its enrolled origin, constrained query path and server-side settings', () => {
  assert.throws(() => createHostedPilotLogic({ ...config, origin: 'https://other.example' }));
  assert.throws(() => createHostedPilotLogic({ ...config, ontology: '../main' }));
  for (const queryApiName of ['query/other', 'com..query', '.query', 'query.', 'query%2Fother']) {
    assert.throws(() => createHostedPilotLogic({ ...config, queryApiName }));
  }
  assert.equal(typeof createHostedPilotLogic({ ...config, queryApiName: 'summarizeSyntheticPurchases' }), 'function');
  assert.throws(() => hostedPilotLogicFromEnv({}), /FOUNDRY_PILOT_TOKEN/);
  assert.equal(typeof hostedPilotLogicFromEnv({
    FOUNDRY_PILOT_ONTOLOGY: config.ontology,
    FOUNDRY_PILOT_AIP_QUERY: config.queryApiName,
    FOUNDRY_PILOT_TOKEN: config.token,
  }), 'function');
});
