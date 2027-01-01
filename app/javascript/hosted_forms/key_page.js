// Makes a team's key. The private halves go into a file for the team to keep, and only the public
// halves go into the form that is sent.

import { canUseKeys, makeKeyFile, publicHalves, readPublicHalves } from './key_file';
import { offerDownload, show } from './page';

export const setUpKeyPage = (form) => {
  const text = JSON.parse(form.dataset.text);
  const status = form.querySelector('.js-status');
  const saveLink = form.querySelector('.js-download');
  const publicKeyInput = form.querySelector('.js-public-key');
  const fields = {
    seal: form.querySelector('#hosted_form_key_seal'),
    sign: form.querySelector('#hosted_form_key_sign'),
  };
  let isSaved = false;

  const say = (message) => {
    status.textContent = message;
  };
  const use = (halves) => {
    fields.seal.value = halves ? JSON.stringify(halves.seal) : '';
    fields.sign.value = halves ? JSON.stringify(halves.sign) : '';
  };

  form.querySelector('.js-make').addEventListener('click', async () => {
    if (!canUseKeys()) {
      say(text.unsupported);
      return;
    }
    const file = await makeKeyFile();
    isSaved = false;
    use(publicHalves(file));
    offerDownload(saveLink, `${form.dataset.fileName}-${file.kid.slice(0, 8)}.json`, {
      about: text.about_file,
      ...file,
    });
    show(saveLink);
    say(text.made);
  });

  saveLink.addEventListener('click', () => {
    isSaved = true;
    say(text.saved);
  });

  publicKeyInput.addEventListener('change', async () => {
    const [chosen] = publicKeyInput.files;
    if (!chosen) {
      return;
    }
    try {
      use(await readPublicHalves(await chosen.text()));
      isSaved = true;
      say(text.chosen);
    } catch {
      use(null);
      say(text.not_a_key);
    }
  });

  form.addEventListener('submit', (event) => {
    if (fields.seal.value && isSaved) {
      return;
    }
    event.preventDefault();
    say(fields.seal.value ? text.save_first : text.make_first);
  });
};
