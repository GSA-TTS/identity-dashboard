// The "add users" form: rows can be added and removed, and nothing is ever disabled. The form is
// validated on submit; each problem gets an inline error and focus moves to the first one.
document.addEventListener('DOMContentLoaded', function () {
  const container = document.getElementById('user-rows');
  const addButton = document.getElementById('add-user-row');

  if (!container || !addButton) { return; }

  const form = container.closest('form');

  form.setAttribute('novalidate', 'true');

  function showError(input, errorEl, message) {
    input.classList.add('usa-input--error');
    input.setAttribute('aria-invalid', 'true');
    errorEl.textContent = message;
    errorEl.classList.remove('display-none');
  }

  function clearError(input, errorEl) {
    input.classList.remove('usa-input--error');
    input.removeAttribute('aria-invalid');
    errorEl.textContent = '';
    errorEl.classList.add('display-none');
  }

  function fieldParts(input) {
    return { input, errorEl: input.closest('.portal-field').querySelector('.usa-error-message') };
  }

  form.addEventListener('submit', function (event) {
    let firstInvalid = null;

    container.querySelectorAll('.user-row').forEach(function (row) {
      const email = fieldParts(row.querySelector('input[type="email"]'));
      const role = fieldParts(row.querySelector('select'));

      clearError(email.input, email.errorEl);
      clearError(role.input, role.errorEl);

      if (!email.input.value.trim()) {
        showError(email.input, email.errorEl, 'Email is required');
        firstInvalid = firstInvalid || email.input;
      } else if (!email.input.value.match(/^[^@\s]+@[^@\s]+$/)) {
        showError(email.input, email.errorEl, 'Enter a valid email address');
        firstInvalid = firstInvalid || email.input;
      }

      if (!role.input.value) {
        showError(role.input, role.errorEl, 'Access level is required');
        firstInvalid = firstInvalid || role.input;
      }
    });

    if (firstInvalid) {
      event.preventDefault();
      event.stopPropagation();
      firstInvalid.focus();
    }
  });

  let nextIndex = container.querySelectorAll('.user-row').length;

  addButton.addEventListener('click', function () {
    const rows = container.querySelectorAll('.user-row');
    const lastRow = rows[rows.length - 1];
    const newRow = lastRow.cloneNode(true);
    const newIndex = nextIndex++;

    const emailInput = newRow.querySelector('input[type="email"]');
    emailInput.value = '';
    emailInput.id = `users_${newIndex}_email`;
    emailInput.setAttribute('aria-describedby', `${emailInput.id}_error`);
    newRow.querySelector('label[for*="_email"]').setAttribute('for', emailInput.id);

    const select = newRow.querySelector('select');
    select.selectedIndex = 0;
    select.id = `users_${newIndex}_role_name`;
    select.setAttribute('aria-describedby', `${select.id}_error`);
    newRow.querySelector('label[for*="_role_name"]').setAttribute('for', select.id);

    newRow.setAttribute('data-row-index', newIndex);

    const errors = newRow.querySelectorAll('.usa-error-message');
    errors[0].id = `${emailInput.id}_error`;
    errors[1].id = `${select.id}_error`;
    errors.forEach(function (el) {
      el.textContent = '';
      el.classList.add('display-none');
    });
    newRow.querySelectorAll('.usa-input--error').forEach(function (el) {
      el.classList.remove('usa-input--error');
      el.removeAttribute('aria-invalid');
    });

    container.appendChild(newRow);
    emailInput.focus();
  });

  // Removing the only row clears it instead, so the button never needs to be disabled.
  container.addEventListener('click', function (event) {
    const removeButton = event.target.closest('.remove-row');
    if (!removeButton) { return; }

    const rows = container.querySelectorAll('.user-row');
    const row = removeButton.closest('.user-row');

    if (rows.length <= 1) {
      const email = fieldParts(row.querySelector('input[type="email"]'));
      const role = fieldParts(row.querySelector('select'));
      email.input.value = '';
      role.input.selectedIndex = 0;
      clearError(email.input, email.errorEl);
      clearError(role.input, role.errorEl);
      email.input.focus();
      return;
    }

    const rowIndex = Array.from(rows).indexOf(row);
    row.remove();
    const remaining = container.querySelectorAll('.user-row');
    remaining[Math.min(rowIndex, remaining.length - 1)].querySelector('input[type="email"]').focus();
  });
});
