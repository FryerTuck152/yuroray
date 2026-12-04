// Logs tab: live Yuroray + Xray-core syslog viewer with level filtering, search, copy and download.
import { MONOSPACE_FONT, YURORAY_UCI_PACKAGE } from '../../../constants';
import { callUbus } from '../../../helpers/callUbus';
import { E } from '../../../helpers/element';
import { copyToClipboard } from '../../../helpers/copyToClipboard';
import { isDocumentVisible } from '../../../helpers/isDocumentVisible';
import { onMount } from '../../../helpers/onMount';
import { showToast } from '../../../helpers/showToast';
import { isActiveLuciTab } from '../../helpers/isActiveLuciTab';

const LOGS_POLL_MS = 4000;
let pollTimer: ReturnType<typeof setInterval> | null = null;
let rawText = '';
let levelFilter = '';
let searchQuery = '';
let autoRefresh = true;

export const styles = `
#cbi-${YURORAY_UCI_PACKAGE}-logs-_mount_node { display: block !important; width: 100% !important; }
#cbi-${YURORAY_UCI_PACKAGE}-logs > h3 { display: none; }
.yr_logs { display: flex; flex-direction: column; gap: 10px; width: 100%; }
.yr_logs__bar { display: flex; flex-wrap: wrap; gap: 8px; align-items: center; }
.yr_logs__search { flex: 1 1 200px; min-width: 160px; }
.yr_logs__pre { margin: 0; padding: 10px; min-height: 320px; max-height: 60vh; overflow: auto; border: 1px solid var(--border-color-medium, #d0d7de); border-radius: 6px; font-family: ${MONOSPACE_FONT}; font-size: 12px; line-height: 1.45; white-space: pre-wrap; word-break: break-word; background: var(--background-color-low, #f6f8fa); }
`;

function filteredText(): string {
  const lines = rawText.split('\n');
  const q = searchQuery.trim().toLowerCase();
  return lines
    .filter((line) => {
      if (!line) return false;
      const lower = line.toLowerCase();
      if (levelFilter && !lower.includes(levelFilter)) return false;
      if (q && !lower.includes(q)) return false;
      return true;
    })
    .join('\n');
}

function updateView(root: HTMLElement) {
  const pre = root.querySelector('#yr-logs-pre');
  if (!pre) return;
  const text = filteredText();
  pre.textContent = text || _('No logs available');
  pre.scrollTop = pre.scrollHeight;
}

export function render(): HTMLElement {
  return E('div', { id: 'yr-logs-root', class: 'yr_logs' }, [
    E('div', { class: 'yr_logs__bar' }, [
      E('select', { id: 'yr-logs-level', class: 'cbi-input-select' }, [
        E('option', { value: '' }, _('All levels')),
        E('option', { value: 'error' }, _('Error')),
        E('option', { value: 'warn' }, _('Warning')),
        E('option', { value: 'info' }, _('Info')),
      ]),
      E('input', {
        id: 'yr-logs-search',
        type: 'text',
        class: 'cbi-input-text yr_logs__search',
        placeholder: _('Filter logs...'),
      }),
      E('button', { id: 'yr-logs-auto', type: 'button', class: 'btn cbi-button cbi-button-action' }, _('Auto-refresh: ON')),
      E('button', { id: 'yr-logs-refresh', type: 'button', class: 'btn cbi-button cbi-button-neutral' }, _('Refresh')),
      E('button', { id: 'yr-logs-copy', type: 'button', class: 'btn cbi-button cbi-button-neutral' }, _('Copy')),
      E('button', { id: 'yr-logs-download', type: 'button', class: 'btn cbi-button cbi-button-neutral' }, _('Download')),
    ]),
    E('pre', { id: 'yr-logs-pre', class: 'yr_logs__pre' }, _('Loading logs...')),
  ]);
}

export function initController() {
  onMount('yr-logs-root').then((root) => {
    if (!root) return;
    if (root.dataset.bound === '1') return;
    root.dataset.bound = '1';

    const refresh = async () => {
      try {
        const ubusRes = await callUbus<{ text?: string }>({
          object: 'yuroray',
          method: 'log_text',
          timeoutMs: 3000,
        });
        if (ubusRes.success && typeof ubusRes.data?.text === 'string') {
          rawText = ubusRes.data.text;
          updateView(root);
          return;
        }
        const res = await fs.exec('/usr/bin/yuroray', ['logs']);
        if (res.code === 0) {
          rawText = res.stdout || '';
          updateView(root);
        }
      } catch {
        // Ignore transient read error
      }
    };

    root.querySelector('#yr-logs-level')?.addEventListener('change', (ev) => {
      levelFilter = (ev.target as HTMLSelectElement).value;
      updateView(root);
    });
    root.querySelector('#yr-logs-search')?.addEventListener('input', (ev) => {
      searchQuery = (ev.target as HTMLInputElement).value;
      updateView(root);
    });
    root.querySelector('#yr-logs-auto')?.addEventListener('click', (ev) => {
      autoRefresh = !autoRefresh;
      const btn = ev.target as HTMLElement;
      btn.textContent = autoRefresh ? _('Auto-refresh: ON') : _('Auto-refresh: OFF');
      btn.className = `btn cbi-button ${autoRefresh ? 'cbi-button-action' : 'cbi-button-neutral'}`;
    });
    root.querySelector('#yr-logs-refresh')?.addEventListener('click', () => refresh());
    root.querySelector('#yr-logs-copy')?.addEventListener('click', () => {
      copyToClipboard(filteredText());
      showToast(_('Logs copied'), 'success');
    });
    root.querySelector('#yr-logs-download')?.addEventListener('click', () => {
      const blob = new Blob([filteredText()], { type: 'text/plain;charset=utf-8' });
      const url = URL.createObjectURL(blob);
      const a = document.createElement('a');
      a.href = url;
      a.download = 'yuroray.log';
      a.click();
      URL.revokeObjectURL(url);
    });

    refresh();

    if (pollTimer) clearInterval(pollTimer);
    pollTimer = setInterval(() => {
      if (!document.body.contains(root)) {
        if (pollTimer) clearInterval(pollTimer);
        pollTimer = null;
        return;
      }
      if (autoRefresh && isDocumentVisible() && isActiveLuciTab('logs')) {
        refresh();
      }
    }, LOGS_POLL_MS);
  });
}

export const LogsTab = {
  render,
  initController,
  styles,
};
