// A team's private key for forms. It is one file with two halves: `seal` opens what people send, and
// `sign` signs what staff write back. It is made here and read here, and nothing sends it anywhere.

import { publicHalf, thumbprint } from './envelope';

const VERSION = 1;

/** Web Crypto is missing in an old browser and on a page that wasn't loaded over HTTPS. */
export const canUseKeys = () =>
  typeof crypto !== 'undefined' && !!crypto.subtle && typeof TextEncoder === 'function';

const privateHalf = (jwk) => {
  if (!jwk || typeof jwk.d !== 'string') {
    throw new Error('No private key in this file');
  }
  return { ...publicHalf(jwk), d: jwk.d };
};

const makePair = async (name, usages) => {
  const pair = await crypto.subtle.generateKey({ name, namedCurve: 'P-256' }, true, usages);
  return privateHalf(await crypto.subtle.exportKey('jwk', pair.privateKey));
};

const keyFile = async (seal, sign) => ({ v: VERSION, kid: await thumbprint(seal), seal, sign });

export const makeKeyFile = async () =>
  keyFile(await makePair('ECDH', ['deriveBits']), await makePair('ECDSA', ['sign', 'verify']));

/** What the portal and Login.gov get. */
export const publicHalves = ({ seal, sign }) => ({
  seal: publicHalf(seal),
  sign: publicHalf(sign),
});

const readFile = (text) => {
  const file = JSON.parse(text);
  if (!file || file.v !== VERSION) {
    throw new Error('Not a key file');
  }
  return file;
};

/**
 * Reads a private key file. Its ID is worked out again and not taken from the file.
 *
 * @param {string} text
 * @returns {Promise<{v: number, kid: string, seal: Object, sign: Object}>}
 */
export const readKeyFile = async (text) => {
  const { seal, sign } = readFile(text);
  const file = await keyFile(privateHalf(seal), privateHalf(sign));
  return file;
};

/**
 * Reads the public halves of a key that was made somewhere else. If the file has the private halves
 * in it too, they are left behind.
 */
export const readPublicHalves = async (text) => {
  const halves = publicHalves(readFile(text));
  return { ...halves, kid: await thumbprint(halves.seal) };
};
