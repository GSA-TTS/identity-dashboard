// Shows one submission that has been opened in this browser, and takes what staff write back.

import { element, fillIn, formatDate, formatTime, hide, show } from './page';
import { PLAIN_SIGNING_WORDS } from './submission';

const IDENTITY_FIELDS = [
  'given_name',
  'family_name',
  'birthdate',
  'address',
  'social_security_number',
  'phone',
  'email',
];
const MESSAGE_KINDS = ['question', 'decision', 'note'];

const list = (rows) =>
  element(
    'dl',
    {},
    rows.flatMap(([term, details]) => [
      element('dt', { className: 'text-bold', text: term }),
      element('dd', { className: 'margin-left-0 margin-bottom-1' }, [details]),
    ]),
  );

const words = (text) => element('span', { text });

// A Social Security number stays covered until someone asks to see it.
const coveredNumber = (number, text) => {
  const whole = number.replace(/^(\d{3})(\d{2})(\d{4})$/, '$1-$2-$3');
  const covered = `•••-••-${number.slice(-4)}`;
  const value = element('span', { className: 'margin-right-1', text: covered });
  const button = element('button', {
    type: 'button',
    className: 'usa-button usa-button--unstyled width-auto padding-y-1',
    text: text.show_number,
  });
  button.addEventListener('click', () => {
    const isCovered = value.textContent === covered;
    value.textContent = isCovered ? whole : covered;
    button.textContent = isCovered ? text.hide_number : text.show_number;
  });
  return element('span', {}, [value, button]);
};

const identityRows = (identity, text) =>
  IDENTITY_FIELDS.filter((name) => identity[name]).map((name) => {
    const label = text.identity[name];
    const value = identity[name];
    switch (name) {
      case 'social_security_number':
        return [label, coveredNumber(value, text)];
      case 'address':
        return [label, words(value.formatted.split('\n').join(', '))];
      case 'birthdate':
        return [label, words(formatDate(value))];
      default:
        return [label, words(value)];
    }
  });

const answerText = (value, { type, fact }, text) => {
  if (value === undefined || value === null) {
    return text.no_answer;
  }
  if (typeof value === 'boolean') {
    return value ? text.answer_yes : text.answer_no;
  }
  if (type === 'date' || fact === 'BirthDate') {
    return formatDate(value);
  }
  return typeof value === 'object' ? JSON.stringify(value) : String(value);
};

const answerRows = (definition, record, text) =>
  definition.fields.map((field) => {
    const isNumberWithIdentity = field.fact === 'SocialSecurityNumber';
    const answer = isNumberWithIdentity
      ? text.with_identity
      : answerText(record[field.name], field, text);
    return [field.ask || field.name, words(answer)];
  });

const warning = (text) =>
  element('div', { className: 'usa-alert usa-alert--warning usa-alert--slim' }, [
    element('div', { className: 'usa-alert__body' }, [
      element('p', { className: 'usa-alert__text', text }),
    ]),
  ]);

const messageText = (body, text) => {
  switch (body?.kind) {
    case 'reply':
    case 'note':
      return body.text;
    case 'question':
      return body.ask;
    case 'decision':
      return `${body.allowed ? text.approved : text.denied}${body.why ? ` ${body.why}` : ''}`;
    default:
      return text.cannot_show;
  }
};

const messageItem = (message, text) => {
  const state = message.isOurs && (message.collected_at ? text.delivered : text.not_delivered);
  const label = message.isOurs
    ? text.sent_kinds[message.body?.kind] || text.from_us
    : text.from_them;
  return element('li', { className: 'padding-bottom-2' }, [
    element('p', { className: 'margin-y-0 text-bold', text: label }),
    element('p', { className: 'margin-y-0', text: String(messageText(message.body, text)) }),
    element('p', {
      className: 'margin-y-0 text-base-dark',
      text: [formatTime(message.sent_at), state].filter((part) => part).join('. '),
    }),
  ]);
};

const field = (id, label, control, hint) =>
  element('div', { className: 'usa-form-group' }, [
    element('label', { className: 'usa-label', for: id, text: label }),
    hint && element('p', { className: 'usa-hint margin-top-05', id: `${id}_hint`, text: hint }),
    control,
  ]);

const radio = (name, value, label, isChosen) => {
  const input = element('input', {
    type: 'radio',
    className: 'usa-radio__input',
    id: `${name}_${value}`,
    name,
    value,
  });
  input.checked = isChosen;
  return element('div', { className: 'usa-radio' }, [
    input,
    element('label', { className: 'usa-radio__label', for: `${name}_${value}`, text: label }),
  ]);
};

const radios = (name, legend, options) =>
  element('fieldset', { className: 'usa-fieldset margin-top-3' }, [
    element('legend', { className: 'usa-legend', text: legend }),
    ...options,
  ]);

const linesOf = (value) =>
  value
    .split('\n')
    .map((line) => line.trim())
    .filter((line) => line);

// The part of the page where staff write. `send` gets the body of the message.
const composer = (text, send) => {
  const words_ = element('textarea', { className: 'usa-textarea height-10', id: 'hosted_form_words' });
  const replies = element('textarea', {
    className: 'usa-textarea height-10',
    id: 'hosted_form_replies',
    'aria-describedby': 'hosted_form_replies_hint',
  });
  const repliesField = field('hosted_form_replies', text.replies, replies, text.replies_hint);
  const decision = radios('hosted_form_decision', text.decision, [
    radio('hosted_form_decision', 'approved', text.approve, false),
    radio('hosted_form_decision', 'denied', text.deny, false),
  ]);
  const problem = element('p', { className: 'usa-error-message display-none', role: 'alert' });
  const form = element('form', { className: 'usa-form usa-form--large maxw-tablet' }, [
    radios(
      'hosted_form_kind',
      text.write,
      MESSAGE_KINDS.map((kind) => radio('hosted_form_kind', kind, text.kinds[kind], kind === 'question')),
    ),
    decision,
    field('hosted_form_words', text.words, words_),
    repliesField,
    problem,
    element('button', { type: 'submit', className: 'usa-button', text: text.send }),
  ]);

  const chosen = (name) => form.querySelector(`input[name="${name}"]:checked`)?.value;
  const arrange = () => {
    const kind = chosen('hosted_form_kind');
    (kind === 'decision' ? show : hide)(decision);
    (kind === 'question' ? show : hide)(repliesField);
  };
  form.addEventListener('change', arrange);
  arrange();

  const bodyOf = () => {
    const written = words_.value.trim();
    switch (chosen('hosted_form_kind')) {
      case 'question': {
        const choices = linesOf(replies.value);
        return written && { kind: 'question', ask: written, ...(choices.length && { replies: choices }) };
      }
      case 'decision': {
        const outcome = chosen('hosted_form_decision');
        return outcome && { kind: 'decision', allowed: outcome === 'approved', why: written || null };
      }
      default:
        return written && { kind: 'note', text: written };
    }
  };

  form.addEventListener('submit', async (event) => {
    event.preventDefault();
    const body = bodyOf();
    problem.textContent = body ? '' : text.nothing_written;
    (body ? hide : show)(problem);
    if (body && (await send(body))) {
      words_.value = '';
      replies.value = '';
    }
  });
  return form;
};

const action = (text, className, run) => {
  const button = element('button', { type: 'button', className: `usa-button ${className}`, text });
  button.addEventListener('click', run);
  return button;
};

/**
 * @param {HTMLElement} section
 * @param {Object} options
 * @param {Object} options.submission
 * @param {string} options.definition
 * @param {{statement: Object, answers: Object, identity: Object, isVerified: boolean}} options.opened
 * @param {Array<Object>} options.thread What openMessages gave
 * @param {Object} options.text
 * @param {Object} options.actions `send`, `save`, `saveAnswers`, `remove` (only when Login.gov still
 *   has a copy) and `close`
 */
export const drawSubmission = (
  section,
  { submission, definition, opened, thread, text, actions },
) => {
  const { statement, answers, identity, isVerified } = opened;
  const form = JSON.parse(definition);
  const expectedWords = form.sign || PLAIN_SIGNING_WORDS;
  const verifiedOn = statement.verified_at
    ? fillIn(text.verified, { date: formatTime(statement.verified_at * 1000) })
    : text.not_verified;

  section.replaceChildren(
    ...[
      element('h2', { text: fillIn(text.received, { time: formatTime(submission.submitted_at) }) }),
      !isVerified && warning(text.statement_unchecked),
      element('p', { text: verifiedOn }),
      element('p', { className: 'usa-hint', text: fillIn(text.subject, { id: submission.subject }) }),
      identity && element('h3', { text: text.identity_heading }),
      identity && list(identityRows(identity, text)),
      element('h3', { text: text.answers_heading }),
      list(answerRows(form, answers.record, text)),
      answers.documents?.length > 0 && element('p', { text: text.documents }),
      element('h3', { text: text.signed_heading }),
      answers.signed?.words !== expectedWords && warning(text.other_words),
      element('p', {
        text: fillIn(text.signed, {
          words: String(answers.signed?.words),
          time: formatTime(answers.signed?.at),
        }),
      }),
      element('h3', { text: text.messages_heading }),
      thread.length > 0
        ? element(
            'ol',
            { className: 'usa-list usa-list--unstyled' },
            thread.map((message) => messageItem(message, text)),
          )
        : element('p', { text: text.no_messages }),
      composer(text, actions.send),
      element('div', { className: 'margin-y-3' }, [
        action(text.save, 'usa-button--outline margin-bottom-1', actions.save),
        action(text.save_answers, 'usa-button--outline margin-bottom-1', actions.saveAnswers),
        actions.remove && action(text.remove, 'usa-button--outline margin-bottom-1', actions.remove),
        action(text.close, 'usa-button--unstyled padding-y-1', actions.close),
      ]),
    ].filter((part) => part),
  );
  show(section);
};
