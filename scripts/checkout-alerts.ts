import { createPrivateKey, sign } from 'node:crypto';
import { connect, sensitiveHeaders } from 'node:http2';
import { setTimeout as sleep } from 'node:timers/promises';
import { openDatabase } from '../packages/db/index.ts';
import { dispatchCheckout, message, type CheckoutAlert, type Delivery } from '../packages/db/checkout-alerts.ts';

async function worker() {
  const { DATABASE_URL, APNS_ENV, APNS_TEAM_ID, APNS_KEY_ID, APNS_PRIVATE_KEY } = process.env;
  if (!DATABASE_URL || !APNS_TEAM_ID || !APNS_KEY_ID || !APNS_PRIVATE_KEY ||
      (APNS_ENV !== 'production' && APNS_ENV !== 'sandbox')) throw new Error('Configuration required');
  const key = createPrivateKey(APNS_PRIVATE_KEY.replaceAll('\\n', '\n'));
  if (key.asymmetricKeyDetails?.namedCurve !== 'prime256v1') throw new Error('Invalid key');
  const host = APNS_ENV === 'production' ? 'https://api.push.apple.com' : 'https://api.sandbox.push.apple.com';
  let issued = 0, authorization = '';
  function bearer() {
    const now = Math.floor(Date.now() / 1000);
    if (now - issued >= 2400) {
      const encode = (v: object) => Buffer.from(JSON.stringify(v)).toString('base64url');
      const body = encode({ alg: 'ES256', kid: APNS_KEY_ID }) + '.' + encode({ iss: APNS_TEAM_ID, iat: now });
      authorization = 'bearer ' + body + '.' + sign('sha256', Buffer.from(body), {
        key, dsaEncoding: 'ieee-p1363',
      }).toString('base64url');
      issued = now;
    }
    return authorization;
  }

  function deliver(alert: CheckoutAlert): Promise<Delivery> {
    return new Promise(resolve => {
      const client = connect(host);
      const done = (result: Delivery) => {
        clearTimeout(timer);
        client.destroy();
        resolve(result);
      };
      const timer = setTimeout(() => done('retry'), 4000);
      client.on('error', () => done('retry'));
      const request = client.request({
        ':method': 'POST', ':path': '/3/device/' + alert.device,
        [sensitiveHeaders]: ['authorization', ':path'],
        authorization: bearer(), 'apns-topic': 'co.molterra.consumer', 'apns-push-type': 'alert',
        'apns-priority': '10', 'apns-id': alert.offer, 'apns-collapse-id': alert.offer,
        'apns-expiration': String(Math.floor(alert.expires.getTime() / 1000)),
      });
      request.on('error', () => done('retry'));
      request.on('response', headers => {
        const status = headers[':status'];
        done(status === 200 ? 'accepted' : status === 410 ? 'invalid' : 'retry');
      });
      request.end(JSON.stringify(message(alert)));
    });
  }

  const db = openDatabase(DATABASE_URL);
  let running = true;
  process.once('SIGTERM', () => { running = false; });
  process.once('SIGINT', () => { running = false; });
  try {
    while (running) {
      const status = await dispatchCheckout(db, deliver);
      if (status === 'idle') await sleep(3000);
      else console.log('Checkout alert: ' + status);
    }
  } finally { await db.destroy(); }
}

worker().catch(() => {
  console.error('Alert worker stopped. Check the APNs configuration and database.');
  process.exitCode = 1;
});
