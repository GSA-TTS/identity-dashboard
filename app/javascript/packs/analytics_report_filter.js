document.addEventListener('DOMContentLoaded', () => {
  const form = document.querySelector('#filter form');
  if (!form) { return; }

  const allSelects = document.getElementById('reports_form').querySelectorAll('select');
  const teamSelect = document.getElementById('analytic_team');
  const appSelect = document.getElementById('analytic_uuid');
  const dateSelect = document.getElementById('analytic_date');
  const allAppOptions = new Array(...appSelect.getElementsByTagName('option'));
  const allDateOptions = new Array(...dateSelect.getElementsByTagName('option'));

  const onSelectChange = (ev) => {
    // Parent select element and the child options that go with its value
    const select = ev.currentTarget;
    const optIds = select.selectedOptions[0].dataset.controls.split(',');
    // Child select element and children
    const nextSelect = allSelects[[...allSelects].indexOf(select) + 1];
    const nextOptions = nextSelect === appSelect ? allAppOptions : allDateOptions;
    // Keep the child's value (ie from the URL) if it's still an option, or go back to the prompt
    const nextValue = optIds.includes(nextSelect.value) ? nextSelect.value : '';
    // Filter the child options
    nextSelect.replaceChildren(
      ...nextOptions.filter(({ value }) => !value || optIds.includes(value)),
    );
    // Set the value last. In Firefox, adding the options back can select a different one.
    nextSelect.value = nextValue;
    // if the next Select element is Application, also update Dates
    if (nextSelect === appSelect) {
      nextSelect.dispatchEvent(new Event('change'));
    }
  };
  // Listen for changes to Team and Application Selects
  teamSelect.addEventListener('change', onSelectChange);
  appSelect.addEventListener('change', onSelectChange);
  // Filter URL-defined report on page load
  onSelectChange({ currentTarget: teamSelect });
});
