// Validates the production request form on submit. The submit button is never disabled: each
// missing field gets an inline error, and focus moves to the first one.
function productionRequestModal() {
  const form = document.getElementById('prod-request-form');
  if (!form) { return; }

  const inputs = form.querySelectorAll('.prod-request-input');

  const errorFor = (input) => document.getElementById(`${input.id}_error`);

  const clearError = (input) => {
    const error = errorFor(input);
    input.removeAttribute('aria-invalid');
    input.classList.remove('usa-input--error');
    if (error) {
      error.textContent = '';
      error.classList.add('display-none');
    }
  };

  const showError = (input) => {
    const error = errorFor(input);
    const label = form.querySelector(`label[for="${input.id}"]`);
    const name = label ? label.textContent.replace('*', '').trim() : 'This field';
    input.setAttribute('aria-invalid', 'true');
    input.classList.add('usa-input--error');
    if (error) {
      error.textContent = `${name} is required`;
      error.classList.remove('display-none');
    }
  };

  form.addEventListener('submit', (event) => {
    let firstInvalid = null;

    inputs.forEach((input) => {
      clearError(input);
      if (input.value.trim() === '') {
        showError(input);
        firstInvalid = firstInvalid || input;
      }
    });

    if (firstInvalid) {
      event.preventDefault();
      firstInvalid.focus();
    }
  });

  inputs.forEach((input) => {
    const revalidate = () => {
      if (input.getAttribute('aria-invalid') === 'true' && input.value.trim() !== '') {
        clearError(input);
      }
    };
    input.addEventListener('input', revalidate);
    input.addEventListener('change', revalidate);
  });
}

window.addEventListener('DOMContentLoaded', productionRequestModal);
