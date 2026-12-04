// Monitoring tab: Active & Closed connections via /proc/net/nf_conntrack (zero Clash API, auto-pauses when hidden).
import { YURORAY_UCI_PACKAGE } from '../../../constants';
import { E } from '../../../helpers/element';
import { isDocumentVisible } from '../../../helpers/isDocumentVisible';
import { onMount } from '../../../helpers/onMount';
import { prettyBytes } from '../../../helpers/prettyBytes';
import { isActiveLuciTab } from '../../helpers/isActiveLuciTab';

interface ConnItem {
  id: string;
  protocol: string;
  source_ip: string;
  source_port: number;
  device: string;
  destination_ip: string;
  destination_port: number;
  upload: number;
  download: number;
  route: string;
}

interface ConnPayload {
  active: ConnItem[];
  closed: ConnItem[];
}

const POLL_INTERVAL_MS = 3000;
let pollTimer: ReturnType<typeof setInterval> | null = null;
let paused = false;
let currentMode: 'active' | 'closed' = 'active';
let routeFilter = '';
let searchQuery = '';
let latest: ConnPayload = { active: [], closed: [] };

export const styles = `
#cbi-${YURORAY_UCI_PACKAGE}-monitoring-_mount_node { display: block !important; width: 100% !important; }
#cbi-${YURORAY_UCI_PACKAGE}-monitoring > h3 { display: none; }
.yr_mon { display: flex; flex-direction: column; gap: 10px; width: 100%; }
.yr_mon__bar { display: flex; flex-wrap: wrap; gap: 8px; align-items: center; }
.yr_mon__search { flex: 1 1 200px; min-width: 160px; }
.yr_mon__table-wrap { width: 100%; overflow-x: auto; border: 1px solid var(--border-color-medium, #d0d7de); border-radius: 6px; }
.yr_mon__table { width: 100%; border-collapse: collapse; font-size: 0.88em; }
.yr_mon__table th, .yr_mon__table td { padding: 6px 8px; border-bottom: 1px solid var(--border-color-low, #e5e5e5); text-align: left; white-space: nowrap; }
.yr_mon__table th { background: var(--background-color-low, #f4f4f4); font-weight: 600; }
.yr_mon__route-proxy { color: #0969da; font-weight: 600; }
.yr_mon__route-direct { opacity: 0.75; }
.yr_mon__empty { padding: 14px; text-align: center; opacity: 0.7; }
`;

function renderRows(root: HTMLElement) {
  const tbody = root.querySelector('#yr-mon-tbody');
  const countEl = root.querySelector('#yr-mon-count');
  if (!tbody) return;

  const list = currentMode === 'active' ? latest.active : latest.closed;
  const q = searchQuery.trim().toLowerCase();
  const filtered = list.filter((c) => {
    if (routeFilter && c.route !== routeFilter) return false;
    if (!q) return true;
    return (
      c.device.toLowerCase().includes(q) ||
      c.source_ip.includes(q) ||
      c.destination_ip.includes(q) ||
      `${c.destination_port}`.includes(q) ||
      c.protocol.includes(q)
    );
  });

  if (countEl) {
    countEl.textContent = `${filtered.length} / ${list.length}`;
  }

  if (filtered.length === 0) {
    tbody.replaceChildren(
      E('tr', {}, [
        E('td', { colSpan: 6, class: 'yr_mon__empty' }, _('No matching connections')),
      ]),
    );
    return;
  }

  const rows = filtered.map((c) =>
    E('tr', {}, [
      E('td', {}, c.protocol.toUpperCase()),
      E('td', {}, `${c.device} (${c.source_ip}:${c.source_port})`),
      E('td', {}, `${c.destination_ip}:${c.destination_port}`),
      E(
        'td',
        { class: c.route === 'proxy' ? 'yr_mon__route-proxy' : 'yr_mon__route-direct' },
        c.route.toUpperCase(),
      ),
      E('td', {}, prettyBytes(c.upload || 0)),
      E('td', {}, prettyBytes(c.download || 0)),
    ]),
  );

  tbody.replaceChildren(...rows);
}

export function render(): HTMLElement {
  return E('div', { id: 'yr-monitoring-root', class: 'yr_mon' }, [
    E('div', { class: 'yr_mon__bar' }, [
      E('button', { id: 'yr-mon-tab-active', type: 'button', class: 'btn cbi-button cbi-button-action' }, _('Active')),
      E('button', { id: 'yr-mon-tab-closed', type: 'button', class: 'btn cbi-button cbi-button-neutral' }, _('Closed')),
      E('select', { id: 'yr-mon-route', class: 'cbi-input-select' }, [
        E('option', { value: '' }, _('All routes')),
        E('option', { value: 'proxy' }, _('Proxy')),
        E('option', { value: 'direct' }, _('Direct')),
      ]),
      E('input', {
        id: 'yr-mon-search',
        type: 'text',
        class: 'cbi-input-text yr_mon__search',
        placeholder: _('Search IP, device, port...'),
      }),
      E('button', { id: 'yr-mon-pause', type: 'button', class: 'btn cbi-button cbi-button-neutral' }, _('Pause')),
      E('span', { id: 'yr-mon-count', style: 'opacity:0.75;font-size:0.9em;' }, '0'),
    ]),
    E('div', { class: 'yr_mon__table-wrap' }, [
      E('table', { class: 'yr_mon__table' }, [
        E('thead', {}, [
          E('tr', {}, [
            E('th', {}, _('Proto')),
            E('th', {}, _('Device / Source')),
            E('th', {}, _('Destination')),
            E('th', {}, _('Route')),
            E('th', {}, _('Upload')),
            E('th', {}, _('Download')),
          ]),
        ]),
        E('tbody', { id: 'yr-mon-tbody' }, [
          E('tr', {}, [E('td', { colSpan: 6, class: 'yr_mon__empty' }, _('Loading connections...'))]),
        ]),
      ]),
    ]),
  ]);
}

export function initController() {
  onMount('yr-monitoring-root').then((root) => {
    if (!root) return;

    const refresh = async () => {
      if (paused) return;
      try {
        const res = await fs.exec('/usr/bin/yuroray', ['connections']);
        if (res.code === 0 && res.stdout) {
          latest = JSON.parse(res.stdout) as ConnPayload;
          renderRows(root);
        }
      } catch {
        // Ignore transient poll errors
      }
    };

    const setMode = (mode: 'active' | 'closed') => {
      currentMode = mode;
      const a = root.querySelector('#yr-mon-tab-active');
      const c = root.querySelector('#yr-mon-tab-closed');
      if (a && c) {
        a.className = `btn cbi-button ${mode === 'active' ? 'cbi-button-action' : 'cbi-button-neutral'}`;
        c.className = `btn cbi-button ${mode === 'closed' ? 'cbi-button-action' : 'cbi-button-neutral'}`;
      }
      renderRows(root);
    };

    root.querySelector('#yr-mon-tab-active')?.addEventListener('click', () => setMode('active'));
    root.querySelector('#yr-mon-tab-closed')?.addEventListener('click', () => setMode('closed'));
    root.querySelector('#yr-mon-route')?.addEventListener('change', (ev) => {
      routeFilter = (ev.target as HTMLSelectElement).value;
      renderRows(root);
    });
    root.querySelector('#yr-mon-search')?.addEventListener('input', (ev) => {
      searchQuery = (ev.target as HTMLInputElement).value;
      renderRows(root);
    });
    root.querySelector('#yr-mon-pause')?.addEventListener('click', (ev) => {
      paused = !paused;
      (ev.target as HTMLElement).textContent = paused ? _('Resume') : _('Pause');
      if (!paused) refresh();
    });

    refresh();

    if (pollTimer) clearInterval(pollTimer);
    pollTimer = setInterval(() => {
      if (!document.body.contains(root)) {
        if (pollTimer) clearInterval(pollTimer);
        pollTimer = null;
        return;
      }
      if (!paused && isDocumentVisible() && isActiveLuciTab('monitoring')) {
        refresh();
      }
    }, POLL_INTERVAL_MS);
  });
}

export const MonitoringTab = {
  render,
  initController,
  styles,
};
