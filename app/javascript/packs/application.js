import Rails from '@rails/ujs';
import "chartkick/highcharts";
import "highcharts/modules/accessibility";

Rails.start();

// Small page-level behaviors shared by every screen.

// Move focus to the first error summary so keyboard and screen reader users land on the problems.
const focusOnLoad = () => {
  const target = document.querySelector('[data-focus-on-load]');
  if (target) {
    target.focus({ preventScroll: false });
    target.scrollIntoView({ block: 'center' });
  }
};

// The navigation is a disclosure on narrow screens and always open on wide ones.
const syncNavigation = () => {
  const disclosure = document.querySelector('.portal-nav-disclosure');
  if (!disclosure) { return; }
  const wide = window.matchMedia('(min-width: 64em)');
  const apply = () => { disclosure.open = wide.matches; };
  apply();
  wide.addEventListener('change', apply);
};

window.addEventListener('DOMContentLoaded', () => {
  focusOnLoad();
  syncNavigation();
});
