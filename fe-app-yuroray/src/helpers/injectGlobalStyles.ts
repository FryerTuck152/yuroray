import { GlobalStyles } from '../styles';

const YURORAY_GLOBAL_STYLES_ID = 'yuroray-global-styles';

export function injectGlobalStyles() {
  if (document.getElementById(YURORAY_GLOBAL_STYLES_ID)) {
    return;
  }

  document.head.insertAdjacentHTML(
    'beforeend',
    `
        <style id="${YURORAY_GLOBAL_STYLES_ID}">
          ${GlobalStyles}
        </style>
    `,
  );
}
