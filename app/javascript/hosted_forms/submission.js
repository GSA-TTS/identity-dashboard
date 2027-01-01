// Checks and opens what one person sent to an agency, and seals what the agency writes back.
// docs/hosted-forms.md in GSA-TTS/identity-idp says what each part is and what has to be checked.

import {
  digestOfEnvelope,
  digestOfText,
  fromBase64url,
  noticeContext,
  open,
  replyContext,
  seal,
  thumbprint,
} from './envelope';

const STATEMENT_TYPE = 'form-statement+jwt';

// What the app has people agree to when a form has no words of its own.
export const PLAIN_SIGNING_WORDS = 'I checked these answers and I’m sending them.';

/** `reason` says which check failed: 'key', 'statement', 'form' or 'contents'. */
export class SubmissionError extends Error {
  constructor(reason) {
    super(`This submission could not be opened: ${reason}`);
    this.reason = reason;
  }
}

const insist = (condition, reason) => {
  if (!condition) {
    throw new SubmissionError(reason);
  }
};

const readPart = (part) => JSON.parse(new TextDecoder().decode(fromBase64url(part)));

// Login.gov signs its statement with the keys it signs sign-ins with (RS256). It stops publishing a
// key some time after it stops using it. By then a copy that the team saved can't be checked again,
// so that is said and doesn't stop anyone from reading it. What came from Login.gov just now has to
// be good.
const verifyStatement = async (statement, jwks, isSavedCopy) => {
  const [header, claims, signature] = statement.split('.');
  const { alg, kid, typ } = readPart(header);
  insist(alg === 'RS256' && typ === STATEMENT_TYPE, 'statement');
  const jwk = jwks.find((candidate) => candidate.kid === kid);
  if (!jwk && isSavedCopy) {
    return { statement: readPart(claims), isVerified: false };
  }
  insist(jwk, 'statement');

  const algorithm = { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' };
  const { kty, n, e } = jwk;
  const key = await crypto.subtle.importKey('jwk', { kty, n, e }, algorithm, false, ['verify']);
  const isSigned = await crypto.subtle.verify(
    algorithm.name,
    key,
    fromBase64url(signature),
    new TextEncoder().encode(`${header}.${claims}`),
  );
  insist(isSigned, 'statement');
  return { statement: readPart(claims), isVerified: true };
};

const readStatement = async (statement, jwks, isSavedCopy) => {
  try {
    return await verifyStatement(statement, jwks, isSavedCopy);
  } catch {
    throw new SubmissionError('statement');
  }
};

const openOrFail = async (envelope, options) => {
  try {
    return await open(envelope, options);
  } catch {
    throw new SubmissionError('contents');
  }
};

/** The key file that opens this, out of the ones staff have chosen. */
export const keyFor = (submission, keyFiles) =>
  submission.sealed_to.map((kid) => keyFiles.get(kid)).find((file) => file);

/**
 * @param {Object} options
 * @param {Object} options.submission As the IdP gives it
 * @param {string} options.issuer The configuration that people sent it to
 * @param {string} options.definition The version of the form that it answers
 * @param {Array<Object>} options.jwks Login.gov's public keys
 * @param {Map<string, Object>} options.keyFiles By ID
 * @param {boolean} [options.isSavedCopy] Whether it comes from a file and not from Login.gov
 * @returns {Promise<{statement: Object, isVerified: boolean, answers: Object, identity: ?Object}>}
 */
export const openSubmission = async ({
  submission,
  issuer,
  definition,
  jwks,
  keyFiles,
  isSavedCopy = false,
}) => {
  const file = keyFor(submission, keyFiles);
  insist(file, 'key');

  const { statement, isVerified } = await readStatement(submission.statement, jwks, isSavedCopy);
  const envelope = submission.envelopes[file.kid];
  const device = await thumbprint(submission.device_jwk);
  insist(
    statement.aud === issuer &&
      statement.sub === submission.subject &&
      statement.submission === submission.id &&
      statement.device === device &&
      statement.envelopes[file.kid] === (await digestOfEnvelope(envelope)),
    'statement',
  );
  insist(statement.form.digest === (await digestOfText(definition)), 'form');

  const { id: form, version } = statement.form;
  const answers = await openOrFail(envelope, {
    from: submission.device_jwk,
    key: file.seal,
    context: replyContext({
      issuer,
      subject: submission.subject,
      about: `form/${form}/${version}/${submission.id}`,
      device,
    }),
  });
  insist(answers.types === statement.form.digest, 'form');

  let identity = null;
  const sealedIdentity = (submission.identity_envelopes || {})[file.kid];
  if (sealedIdentity || (statement.identity || {})[file.kid]) {
    insist(sealedIdentity, 'statement');
    insist(
      statement.identity[file.kid] === (await digestOfEnvelope(sealedIdentity)),
      'statement',
    );
    identity = await openOrFail(sealedIdentity, {
      from: submission.identity_signing_jwk,
      key: file.seal,
      context: noticeContext({
        issuer,
        subject: submission.subject,
        about: `form/${submission.id}/identity`,
        recipient: file.kid,
      }),
    });
  }
  return { statement, isVerified, answers, identity };
};

const openEach = (messages, openOne) =>
  Promise.all(
    messages.map(async (message) => {
      try {
        return { ...message, body: await openOne(message) };
      } catch {
        // One that can't be opened is still shown to have been sent.
        return { ...message, body: null };
      }
    }),
  );

/**
 * What has been written about a submission since, from both ends, oldest first. `body` is null for
 * one that none of these keys open.
 *
 * @param {Object} options
 * @param {Object} options.submission
 * @param {string} options.issuer
 * @param {{messages: Array<Object>, sent: Array<Object>}} options.messages As the IdP gives them
 * @param {Map<string, Object>} options.keyFiles By ID
 */
export const openMessages = async ({ submission, issuer, messages, keyFiles }) => {
  const device = await thumbprint(submission.device_jwk);
  const { subject } = submission;
  const fileFor = (envelopes) =>
    keyFiles.get(Object.keys(envelopes || {}).find((kid) => keyFiles.has(kid)));
  const signers = new Map(submission.keys.map(({ kid, sign }) => [kid, sign]));

  const received = await openEach(messages.messages, (message) => {
    const file = fileFor(message.envelopes);
    return open(message.envelopes[file.kid], {
      from: submission.device_jwk,
      key: file.seal,
      context: replyContext({
        issuer,
        subject,
        about: `form/${submission.id}/${message.id}`,
        device,
      }),
    });
  });
  const sent = await openEach(messages.sent, (message) => {
    const file = fileFor(message.copies);
    return open(message.copies[file.kid], {
      from: signers.get(message.signed_by),
      key: file.seal,
      context: noticeContext({
        issuer,
        subject,
        about: `form/${submission.id}/${message.id}`,
        recipient: device,
      }),
    });
  });

  // Times are to the second. In a tie the team's message comes first, because people answer those.
  return [
    ...sent.map((message) => ({ ...message, isOurs: true })),
    ...received.map((message) => ({ ...message, isOurs: false })),
  ].sort((a, b) => Date.parse(a.sent_at) - Date.parse(b.sent_at));
};

/**
 * Seals a message to the phone that sent the answers, with copies for the team's own keys so that
 * staff can read it later.
 *
 * @param {Object} body
 * @param {Object} options
 * @param {string} options.id A UUID for the message
 * @param {Object} options.submission
 * @param {string} options.issuer
 * @param {Object} options.answers What openSubmission gave. They have the key to write back to
 * @param {Array<Object>} options.teamKeys The team's public keys now: `kid` and `seal`
 * @param {Map<string, Object>} options.keyFiles By ID
 */
export const sealMessage = async (
  body,
  { id, submission, issuer, answers, teamKeys, keyFiles },
) => {
  // The person's phone only trusts a key that the agency had when they started the form.
  const file = keyFor(submission, keyFiles);
  insist(file, 'key');

  const device = await thumbprint(submission.device_jwk);
  const context = noticeContext({
    issuer,
    subject: submission.subject,
    about: `form/${submission.id}/${id}`,
    recipient: device,
  });
  const sealTo = (to) => seal(body, { to, signer: file.sign, context });
  const copies = await Promise.all(
    teamKeys.map(async (key) => [key.kid, await sealTo(key.seal)]),
  );
  return {
    signed_by: file.kid,
    envelopes: { [device]: await sealTo(answers.back) },
    copies: Object.fromEntries(copies),
  };
};
