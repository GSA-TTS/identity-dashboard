const prodRequestInputs = document.querySelectorAll('.prod-request-input');
const zendeskSubmitButton = document.getElementById('submit-prod-request');

function toggleZendeskSubmitButton() {
  let zendeskSubmitDisabled = false;
  prodRequestInputs.forEach((input) => {
    if (input.value === '' || input.value === input.defaultValue) {
      zendeskSubmitDisabled = true;
    }
  });
  zendeskSubmitButton.disabled = zendeskSubmitDisabled;
}

function productionRequestModal() {
  prodRequestInputs.forEach((input) => {
    // `input` also fires for a menu choice, a date picked with the mouse and a pasted value
    input.addEventListener('input', toggleZendeskSubmitButton);
  });
}

window.addEventListener('DOMContentLoaded', productionRequestModal);
