import { randomUUID } from 'node:crypto';
import assert from 'node:assert/strict';
import test from 'node:test';
import { capturePayload, posthogSender } from './transport.ts';

test('only allowlisted offer fields leave the server and delivery retries reuse the event identity', async () => {
  const fixture = {
    id: randomUUID(), analytics_id: randomUUID(), event: 'offer_accepted' as const, occurred_at: new Date(),
    category: 'PRIVATE_CATEGORY', participant_id: 'PRIVATE_ID', reward_cents: 'PRIVATE_AMOUNT',
  };
  const bodies: string[] = [];
  const send = posthogSender('phc_fixture', async (url, request) => {
    assert.equal(String(url), 'https://us.i.posthog.com/i/v0/e/');
    assert.equal(request?.redirect, 'error');
    bodies.push(String(request?.body));
    return new Response(null, { status: 200 });
  });
  await send(fixture);
  await send(fixture);
  assert.equal(bodies[0], bodies[1]);
  assert.doesNotMatch(bodies[0], /PRIVATE/);
  assert.deepEqual(JSON.parse(bodies[0]), {
    api_key: 'phc_fixture', uuid: fixture.id, event: 'offer_accepted', timestamp: fixture.occurred_at.toISOString(),
    properties: { distinct_id: fixture.analytics_id, $process_person_profile: false, $geoip_disable: true, $ip: '0.0.0.0', schema_version: 1 },
  });
  assert.throws(() => capturePayload({ ...fixture, event: 'PRIVATE_CATEGORY' as never }));
  assert.throws(() => capturePayload({ ...fixture, analytics_id: 'private@example.com' }));
});
