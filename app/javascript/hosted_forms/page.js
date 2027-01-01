// Small things that the pages about forms share.

const MAX_PAUSES = 6;
const PAUSE_IN_MS = 20000;

/**
 * Fills in `%{name}` the way the locale files write it. Some values are words that a person sent, so
 * nothing in a value means anything here.
 */
export const fillIn = (text, values) =>
  text.replace(/%\{(\w+)\}/g, (placeholder, name) => (name in values ? values[name] : placeholder));

/** A time the way the rest of the page has it, which the server wrote (`hosted_form_time`). */
export const formatTime = (time) => {
  const formatted = new Date(time).toLocaleString('en-US', {
    dateStyle: 'long',
    timeStyle: 'short',
    timeZone: 'UTC',
  });
  return `${formatted} UTC`;
};

/** A day with no time, such as a birthday. Anything that isn't one is left as it came. */
export const formatDate = (date) => {
  const day = new Date(`${date}T00:00:00Z`);
  // February 31 would turn into a day in March.
  const isDay = !Number.isNaN(day.getTime()) && day.toISOString().startsWith(date);
  return isDay
    ? day.toLocaleDateString('en-US', { dateStyle: 'long', timeZone: 'UTC' })
    : String(date);
};

/**
 * Makes an element. Text only ever goes in as text, because most of it was written by someone
 * outside the agency.
 */
export const element = (name, { className, text, ...attributes } = {}, children = []) => {
  const node = document.createElement(name);
  if (className) {
    node.className = className;
  }
  if (text !== undefined) {
    node.textContent = text;
  }
  Object.entries(attributes).forEach(([attribute, value]) => node.setAttribute(attribute, value));
  children.filter((child) => child).forEach((child) => node.appendChild(child));
  return node;
};

export const show = (node) => node.classList.remove('display-none');
export const hide = (node) => node.classList.add('display-none');

const toFile = (contents) =>
  URL.createObjectURL(
    new Blob([`${JSON.stringify(contents, null, 2)}\n`], { type: 'application/json' }),
  );

/** Points a link at a file made here. Nothing is sent anywhere. */
export const offerDownload = (link, name, contents) => {
  if (link.href.startsWith('blob:')) {
    URL.revokeObjectURL(link.href);
  }
  link.href = toFile(contents);
  link.download = name;
};

export const download = (name, contents) => {
  const link = element('a', { className: 'display-none' });
  offerDownload(link, name, contents);
  document.body.appendChild(link);
  link.click();
  document.body.removeChild(link);
  // The browser may not have started reading it yet.
  setTimeout(() => URL.revokeObjectURL(link.href), 60000);
};

/** `code` is the IdP's word for what went wrong, 'signed_out' or 'failed'. */
export class RequestError extends Error {
  constructor(code) {
    super(`The request failed: ${code}`);
    this.code = code;
  }
}

const pause = () => new Promise((resolve) => setTimeout(resolve, PAUSE_IN_MS));

/**
 * Asks the portal for something, or to do something. Saving many submissions can go over its limit
 * for one minute, so this waits and tries again when it is told to slow down.
 */
export const request = async (path, { method = 'GET', body, pauses = MAX_PAUSES } = {}) => {
  const response = await fetch(path, {
    method,
    credentials: 'same-origin',
    headers: {
      Accept: 'application/json',
      'Content-Type': 'application/json',
      'X-CSRF-Token': document.querySelector('meta[name="csrf-token"]')?.content || '',
    },
    body: body && JSON.stringify(body),
  });
  if (response.status === 429 && pauses > 0) {
    await pause();
    return request(path, { method, body, pauses: pauses - 1 });
  }
  // Someone whose session ended is sent to a page to sign in, which isn't JSON.
  if (!(response.headers.get('Content-Type') || '').includes('json')) {
    throw new RequestError(response.ok || response.status === 401 ? 'signed_out' : 'failed');
  }
  const answer = await response.json();
  if (!response.ok) {
    throw new RequestError(answer.error || 'failed');
  }
  return answer;
};
