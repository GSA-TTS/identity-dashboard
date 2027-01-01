// The sealed envelope that people's answers and an agency's words travel in. It is the one that the
// app and the IdP use: docs/hosted-forms.md and SealedEnvelope in GSA-TTS/identity-idp.
//
// An envelope is sealed to one P-256 key. A key pair made for that envelope and ECDH give a shared
// secret, HKDF-SHA256 turns it into an AES-256-GCM key, and the sender signs the result with ECDSA.
// Each envelope is bound to a few lines of text, its context, that both ends work out and nobody
// sends, so something sealed as one thing doesn't open as another.
//
// babel.config.js adds no polyfills to the files in this directory. They need Web Crypto, and a
// browser that has it has everything else here.

const VERSION = 1;
const CURVE = 'P-256';
const COORDINATE_BYTES = 32;
const CHUNK = 0x8000;

const encodeText = (text) => new TextEncoder().encode(text);

export const toBase64url = (bytes) => {
  const all = new Uint8Array(bytes);
  let binary = '';
  for (let start = 0; start < all.length; start += CHUNK) {
    binary += String.fromCharCode.apply(null, all.subarray(start, start + CHUNK));
  }
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
};

export const fromBase64url = (text) => {
  const binary = atob(text.replace(/-/g, '+').replace(/_/g, '/'));
  return Uint8Array.from(binary, (character) => character.charCodeAt(0));
};

const sha256 = async (text) => toBase64url(await crypto.subtle.digest('SHA-256', encodeText(text)));

// The digest that names a version of a form.
export const digestOfText = sha256;

// The digest that Login.gov's statement names an envelope by.
export const digestOfEnvelope = ({ epk, salt, iv, ct, sig }) =>
  sha256([epk, salt, iv, ct, sig].join('\n'));

const isCoordinate = (value) =>
  typeof value === 'string' && fromBase64url(value).length === COORDINATE_BYTES;

/**
 * The public half of a key, with anything else left behind.
 *
 * @param {Object} jwk
 * @returns {{kty: string, crv: string, x: string, y: string}}
 */
export const publicHalf = (jwk) => {
  const { kty, crv, x, y } = jwk || {};
  if (kty !== 'EC' || crv !== CURVE || !isCoordinate(x) || !isCoordinate(y)) {
    throw new Error('Not a P-256 key');
  }
  return { kty, crv, x, y };
};

// RFC 7638
export const thumbprint = (jwk) => {
  const { kty, crv, x, y } = publicHalf(jwk);
  return sha256(JSON.stringify({ crv, kty, x, y }));
};

/** What an envelope to one person, or from Login.gov to the agency, is bound to. */
export const noticeContext = ({ issuer, subject, about, recipient }) =>
  ['login-notify/1', issuer, subject, 'status', about, recipient].join('\n');

/** What an envelope from a person's phone is bound to. */
export const replyContext = ({ issuer, subject, about, device }) =>
  ['login-notify/reply/1', issuer, subject, about, device].join('\n');

const signedText = (context, { epk, salt, iv, ct }) =>
  encodeText([context, epk, salt, iv, ct].join('\n'));

const contentKey = async (secret, salt, context, usage) => {
  const material = await crypto.subtle.importKey('raw', secret, 'HKDF', false, ['deriveKey']);
  return crypto.subtle.deriveKey(
    { name: 'HKDF', hash: 'SHA-256', salt, info: encodeText(context) },
    material,
    { name: 'AES-GCM', length: 256 },
    false,
    [usage],
  );
};

const ECDH = { name: 'ECDH', namedCurve: CURVE };
const ECDSA = { name: 'ECDSA', namedCurve: CURVE };
const SIGNATURE = { name: 'ECDSA', hash: 'SHA-256' };

/**
 * @param {Object} body Anything JSON can write
 * @param {Object} options
 * @param {Object} options.to The public JWK to seal to
 * @param {Object} options.signer The sender's private JWK
 * @param {string} options.context
 */
export const seal = async (body, { to, signer, context }) => {
  const recipient = await crypto.subtle.importKey('jwk', publicHalf(to), ECDH, false, []);
  const once = await crypto.subtle.generateKey(ECDH, true, ['deriveBits']);
  const secret = await crypto.subtle.deriveBits(
    { name: 'ECDH', public: recipient },
    once.privateKey,
    256,
  );
  const salt = crypto.getRandomValues(new Uint8Array(16));
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const key = await contentKey(secret, salt, context, 'encrypt');
  const sealed = await crypto.subtle.encrypt(
    { name: 'AES-GCM', iv, additionalData: encodeText(context) },
    key,
    encodeText(JSON.stringify(body)),
  );
  const envelope = {
    v: VERSION,
    epk: toBase64url(await crypto.subtle.exportKey('raw', once.publicKey)),
    salt: toBase64url(salt),
    iv: toBase64url(iv),
    ct: toBase64url(sealed),
  };
  const signingKey = await crypto.subtle.importKey('jwk', signer, ECDSA, false, ['sign']);
  const signature = await crypto.subtle.sign(SIGNATURE, signingKey, signedText(context, envelope));
  return { ...envelope, sig: toBase64url(signature) };
};

/**
 * Checks who sealed an envelope, then opens it. Throws when it isn't from them, isn't for this
 * context, isn't for this key or was changed.
 *
 * @param {Object} envelope
 * @param {Object} options
 * @param {Object} options.from The sender's public JWK
 * @param {Object} options.key The recipient's private JWK
 * @param {string} options.context
 */
export const open = async (envelope, { from, key, context }) => {
  if (!envelope || envelope.v !== VERSION) {
    throw new Error('Not an envelope this page can open');
  }
  const sender = await crypto.subtle.importKey('jwk', publicHalf(from), ECDSA, false, ['verify']);
  const isFromSender = await crypto.subtle.verify(
    SIGNATURE,
    sender,
    fromBase64url(envelope.sig),
    signedText(context, envelope),
  );
  if (!isFromSender) {
    throw new Error('The signature does not match');
  }
  const privateKey = await crypto.subtle.importKey('jwk', key, ECDH, false, ['deriveBits']);
  const once = await crypto.subtle.importKey('raw', fromBase64url(envelope.epk), ECDH, false, []);
  const secret = await crypto.subtle.deriveBits({ name: 'ECDH', public: once }, privateKey, 256);
  const contents = await crypto.subtle.decrypt(
    { name: 'AES-GCM', iv: fromBase64url(envelope.iv), additionalData: encodeText(context) },
    await contentKey(secret, fromBase64url(envelope.salt), context, 'decrypt'),
    fromBase64url(envelope.ct),
  );
  return JSON.parse(new TextDecoder().decode(contents));
};
