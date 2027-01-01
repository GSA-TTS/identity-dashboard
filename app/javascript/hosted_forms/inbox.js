// The inbox for one form. Everything people sent is sealed. Staff choose their team's key file, and
// it opens what they pick, here in the browser. The key stays in this page's memory and is gone when
// the page is.

import { canUseKeys, readKeyFile } from './key_file';
import {
  download,
  element,
  fillIn,
  formatTime,
  hide,
  request,
  RequestError,
  show,
} from './page';
import { drawSubmission } from './reader';
import { openMessages, openSubmission, sealMessage, SubmissionError } from './submission';

const SAVED_COPY_VERSION = 1;

const dayOf = (time) => new Date(time).toISOString().slice(0, 10);

// The same message can be in a saved copy and at Login.gov, which knows what became of it since.
const joinMessages = (older, newer) => {
  const isNew = new Set(newer.map(({ id }) => id));
  return [
    ...older.filter(({ id }) => !isNew.has(id)),
    ...newer.map((message) => ({
      ...older.find(({ id }) => id === message.id),
      ...message,
    })),
  ];
};

export const setUpInbox = (root) => {
  const inbox = JSON.parse(root.dataset.inbox);
  const { issuer, form, url, keys: teamKeys, text } = inbox;
  const find = (selector) => root.querySelector(selector);
  const reader = find('.js-reader');
  const status = find('.js-status');
  const keyStatus = find('.js-key-status');
  const confirm = find('.js-confirm');

  const keyFiles = new Map();
  // What was saved from this page: each submission's ID, with the IDs of the messages saved with it.
  const saved = new Map();
  let { jwks } = inbox;
  let toDelete = [];

  const say = (message) => {
    status.textContent = message;
  };

  const explain = (error) => {
    if (error instanceof SubmissionError) {
      return text.problems[error.reason];
    }
    return (error instanceof RequestError && text.problems[error.code]) || text.problems.failed;
  };

  const pathOf = (id) => `${url}/${id}`;

  const fetchParcel = async (id) => {
    const { jwks: published, ...parcel } = await request(pathOf(id));
    jwks = published;
    return parcel;
  };

  const chosenIds = () =>
    Array.from(root.querySelectorAll('.js-select:checked')).map((input) => input.value);

  const saveCopies = (parcels) => {
    const name = `${dayOf(Date.now())}-${parcels.length === 1 ? parcels[0].submission.id : form.id}`;
    download(`${name}-sealed.json`, {
      v: SAVED_COPY_VERSION,
      about: text.about_copy,
      saved_at: new Date().toISOString(),
      issuer,
      form,
      submissions: parcels,
    });
    parcels.forEach(({ submission, messages }) => {
      saved.set(
        submission.id,
        [...messages.messages, ...messages.sent].map(({ id }) => id),
      );
    });
    say(fillIn(text.saved, { count: parcels.length }));
  };

  // Deleting can't be undone, so it is only for what was saved from this page.
  const askToDelete = (ids) => {
    toDelete = ids.filter((id) => saved.has(id));
    if (ids.length === 0) {
      say(text.choose_first);
    } else if (toDelete.length < ids.length) {
      say(text.save_first);
    } else {
      show(confirm);
      find('.js-confirm-delete').focus();
    }
  };

  const markDeleted = (id) => {
    const row = Array.from(root.querySelectorAll('.js-row')).find(({ dataset }) => dataset.id === id);
    if (row) {
      row.querySelector('.js-row-action').textContent = text.deleted_row;
      const box = row.querySelector('.js-select');
      box.checked = false;
      hide(box.parentElement);
    }
  };

  const deleteSaved = async () => {
    hide(confirm);
    let count = 0;
    try {
      for (const id of toDelete) {
        say(fillIn(text.deleting, { count: count + 1, total: toDelete.length }));
        // One at a time, so a failure leaves no doubt about which ones are gone.
        await request(`${pathOf(id)}/acknowledgement`, {
          method: 'PUT',
          body: { messages: saved.get(id) },
        });
        markDeleted(id);
        count += 1;
      }
      say(fillIn(text.deleted, { count }));
    } catch (error) {
      say(`${fillIn(text.deleted, { count })} ${explain(error)}`);
    }
  };

  const open = async (parcel, { isSavedCopy = false } = {}) => {
    const { submission, definition } = parcel;
    const opened = await openSubmission({
      submission,
      issuer,
      definition,
      jwks,
      keyFiles,
      isSavedCopy,
    });
    let unsent = null;

    const draw = async () => {
      const { messages } = parcel;
      const thread = await openMessages({ submission, issuer, messages, keyFiles });
      drawSubmission(reader, {
        submission,
        definition,
        opened,
        thread,
        text,
        actions: {
          send,
          save: () => saveCopies([parcel]),
          saveAnswers: () =>
            download(`${dayOf(submission.submitted_at)}-${submission.id}-opened.json`, {
              about: text.about_answers,
              form,
              statement: opened.statement,
              from_login_gov: opened.identity,
              answers: opened.answers,
              messages: thread,
            }),
          remove: isSavedCopy ? null : () => askToDelete([submission.id]),
          close: () => hide(reader),
        },
      });
    };

    const refreshMessages = async () => {
      const current = await request(`${pathOf(submission.id)}/messages`);
      parcel.messages = {
        messages: joinMessages(parcel.messages.messages, current.messages),
        sent: joinMessages(parcel.messages.sent, current.sent),
      };
    };

    async function send(body) {
      say(text.sending);
      try {
        // If this is the same message again, it goes with the same ID, so it can't arrive twice.
        if (unsent?.written !== JSON.stringify(body)) {
          const id = crypto.randomUUID();
          unsent = {
            id,
            written: JSON.stringify(body),
            sealed: await sealMessage(body, {
              id,
              submission,
              issuer,
              answers: opened.answers,
              teamKeys,
              keyFiles,
            }),
          };
        }
        await request(`${pathOf(submission.id)}/messages/${unsent.id}`, {
          method: 'PUT',
          body: unsent.sealed,
        });
        unsent = null;
        await refreshMessages();
        await draw();
        say(text.sent);
        return true;
      } catch (error) {
        say(explain(error));
        return false;
      }
    }

    if (isSavedCopy) {
      await refreshMessages();
    }
    await draw();
    say('');
    reader.focus();
  };

  const openFromList = async (id) => {
    say(text.opening);
    try {
      await open(await fetchParcel(id));
    } catch (error) {
      hide(reader);
      say(explain(error));
    }
  };

  const saveChosen = async () => {
    const ids = chosenIds();
    if (ids.length === 0) {
      say(text.choose_first);
      return;
    }
    const parcels = [];
    try {
      for (const id of ids) {
        say(fillIn(text.saving, { count: parcels.length + 1, total: ids.length }));
        parcels.push(await fetchParcel(id));
      }
      saveCopies(parcels);
    } catch (error) {
      say(explain(error));
    }
  };

  const readKeys = async (input) => {
    if (!canUseKeys()) {
      keyStatus.textContent = text.problems.unsupported;
      return;
    }
    try {
      const files = await Promise.all(
        Array.from(input.files).map(async (file) => readKeyFile(await file.text())),
      );
      files.forEach((file) => keyFiles.set(file.kid, file));
      const names = Array.from(keyFiles.keys()).map((kid) => kid.slice(0, 8));
      keyStatus.textContent = fillIn(text.key_ready, { keys: names.join(', ') });
    } catch {
      keyStatus.textContent = text.not_a_key;
    }
  };

  const readSavedCopy = async (input) => {
    const [file] = input.files;
    const rows = find('.js-saved-list');
    rows.replaceChildren();
    if (!file) {
      return;
    }
    try {
      const copy = JSON.parse(await file.text());
      if (copy.v !== SAVED_COPY_VERSION || copy.issuer !== issuer || copy.form.id !== form.id) {
        throw new Error('A copy of something else');
      }
      copy.submissions.forEach((parcel) => {
        const button = element('button', {
          type: 'button',
          className: 'usa-button usa-button--unstyled padding-y-1',
          text: fillIn(text.open_saved, { time: formatTime(parcel.submission.submitted_at) }),
        });
        button.addEventListener('click', async () => {
          say(text.opening);
          try {
            await open(parcel, { isSavedCopy: true });
          } catch (error) {
            hide(reader);
            say(explain(error));
          }
        });
        rows.appendChild(element('li', {}, [button]));
      });
    } catch {
      rows.appendChild(element('li', { text: text.not_a_copy }));
    }
  };

  const onClick = (selector, run) => {
    root.querySelectorAll(selector).forEach((node) => node.addEventListener('click', run));
  };
  onClick('.js-open', ({ currentTarget }) => openFromList(currentTarget.value));
  onClick('.js-save-selected', saveChosen);
  onClick('.js-delete-selected', () => askToDelete(chosenIds()));
  onClick('.js-confirm-delete', deleteSaved);
  onClick('.js-confirm-cancel', () => hide(confirm));
  find('.js-key-file').addEventListener('change', ({ currentTarget }) => readKeys(currentTarget));
  find('.js-saved-copy').addEventListener('change', ({ currentTarget }) =>
    readSavedCopy(currentTarget));
};
