import { createCipheriv, createDecipheriv, randomBytes } from 'node:crypto';
import { sourceReference, squareSubjectRef, type SquareConfig } from './square.ts';

const scope = Buffer.from('molterra/square/checkout/v1');
const lifetime = 5 * 60_000;

export function pairingKey(value: string | undefined): Buffer | undefined {
  if (!value) return undefined;
  if (!/^[a-f0-9]{64}$/i.test(value)) throw new Error('SQUARE_PAIRING_KEY must encode 32 bytes as hex.');
  return Buffer.from(value, 'hex');
}

/** Call only at a trusted pilot checkout after verifying the shopper. Display the
 * result privately as a QR or a copyable pass. Never expose a customer-ID lookup. */
export function issueSquarePass(config: Pick<SquareConfig, 'referenceKey' | 'merchantId'>,
                                customerId: string, key: Buffer, now = Date.now()): string {
  if (!/^[A-Za-z0-9_:.\-]{1,192}$/.test(customerId) || !config.merchantId || config.referenceKey.length < 32) {
    throw new Error('Invalid enrollment configuration');
  }
  const iv = randomBytes(12);
  const seal = createCipheriv('aes-256-gcm', key, iv);
  seal.setAAD(scope);
  const payload = Buffer.alloc(24);
  payload.writeBigInt64BE(BigInt(now));
  Buffer.from(squareSubjectRef(config, customerId).replaceAll('-', ''), 'hex').copy(payload, 8);
  return 'sq1_' + Buffer.concat([iv, seal.update(payload), seal.final(), seal.getAuthTag()]).toString('base64url');
}

export function openSquarePass(pass: string, key: Buffer, now = Date.now()) {
  if (!/^sq1_[a-zA-Z0-9_-]{70}$/.test(pass)) return null;
  const wire = Buffer.from(pass.slice(4), 'base64url');
  if (wire.toString('base64url') !== pass.slice(4)) return null;
  try {
    const open = createDecipheriv('aes-256-gcm', key, wire.subarray(0, 12));
    open.setAAD(scope);
    open.setAuthTag(wire.subarray(36));
    const payload = Buffer.concat([open.update(wire.subarray(12, 36)), open.final()]);
    const issuedAt = Number(payload.readBigInt64BE());
    if (now < issuedAt || now >= issuedAt + lifetime) return null;
    const hex = payload.subarray(8).toString('hex');
    return {
      subjectRef: [hex.slice(0,8),hex.slice(8,12),hex.slice(12,16),hex.slice(16,20),hex.slice(20)].join('-'),
      deliveryRef: sourceReference(key.toString('hex'), 'square', 'enrollment', pass),
      issuedAt: new Date(issuedAt), expiresAt: new Date(issuedAt + lifetime),
    };
  } catch { return null; }
}
