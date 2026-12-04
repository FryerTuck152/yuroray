// Monitoring tab: native LuCI table of Active & Closed connections with resolved device names.
import { YURORAY_UCI_PACKAGE } from '../../../constants';
import { callUbus } from '../../../helpers/callUbus';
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
  device_name?: string;
  mac?: string;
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
.fkp_mon { display: flex; flex-direction: column; gap: 10px; width: 100%; }
.fkp_mon__bar { display: flex; flex-wrap: wrap; gap: 6px; align-items: center; }
.fkp_mon__search { flex: 1 1 200px; min-width: 160px; }
.fkp_mon__table-wrap { width: 100%; overflow-x: auto; }
.fkp_mon__table { width: 100%; margin: 0 !important; }
.fkp_mon__dev-name { font-weight: 600; }
.fkp_mon__dev-sub { font-size: 0.85em; opacity: 0.75; }
.fkp_mon__route-proxy { color: var(--primary-color-high, #0969da); font-weight: 600; }
.fkp_mon__route-direct { opacity: 0.75; }
.fkp_mon__empty { padding: 14px; text-align: center; opacity: 0.7; }
`;

function renderDeviceCell(c: ConnItem): HTMLElement {
  const name = c.device_name || (c.device && c.device !== c.source_ip ? c.device : '');
  const addr = `${c.source_ip}:${c.source_port}`;
  if (!name) {
    return E('td', { class: 'td' }, [
      E('div', { class: 'fkp_mon__dev-name' }, addr),
      ...(c.mac ? [E('div', { class: 'fkp_mon__dev-sub' }, c.mac)] : []),
    ]);
  }
  return E('td', { class: 'td' }, [
    E('div', { class: 'fkp_mon__dev-name' }, name),
    E('div', { class: 'fkp_mon__dev-sub' }, c.mac ? `${addr} · ${c.mac}` : addr),
  ]);
}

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
      (c.device_name || '').toLowerCase().includes(q) ||
      (c.mac || '').toLowerCase().includes(q) ||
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
      E('tr', { class: 'tr' }, [
        E('td', { colSpan: 6, class: 'td fkp_mon__empty' }, _('No matching connections')),
      ]),
    );
    return;
  }

  const rows = filtered.map((c) =>
    E('tr', { class: 'tr' }, [
      E('td', { class: 'td' }, c.protocol.toUpperCase()),
      renderDeviceCell(c),
      E('td', { class: 'td' }, `${c.destination_ip}:${c.destination_port}`),
      E(
        'td',
        { class: `td ${c.route === 'proxy' ? 'fkp_mon__route-proxy' : 'fkp_mon__route-direct'}` },
        c.route.toUpperCase(),
      ),
      E('td', { class: 'td' }, prettyBytes(c.upload || 0)),
      E('td', { class: 'td' }, prettyBytes(c.download || 0)),
    ]),
  );

  tbody.replaceChildren(...rows);
}

async function fetchConnections(): Promise<ConnPayload | null> {
  const ubusRes = await callUbus<ConnPayload>({
    object: 'yuroray',
    method: 'connections',
    timeoutMs: 3000,
  });
  if (ubusRes.success && ubusRes.data) {
    return ubusRes.data;
  }
  const res = await fs.exec('/usr/bin/yuroray', ['connections']);
  if (res.code === 0 && res.stdout) {
    return JSON.parse(res.stdout) as ConnPayload;
  }
  return null;
}

export function render(): HTMLElement {
  return E('div', { id: 'yr-monitoring-root', class: 'fkp_mon' }, [
    E('div', { class: 'fkp_mon__bar' }, [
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
        class: 'cbi-input-text fkp_mon__search',
        placeholder: _('Search device, IP, MAC, port...'),
      }),
      E('button', { id: 'yr-mon-pause', type: 'button', class: 'btn cbi-button cbi-button-neutral' }, _('Pause')),
      E('span', { id: 'yr-mon-count', style: 'opacity:0.75;font-size:0.9em;' }, '0'),
    ]),
    E('div', { class: 'fkp_mon__table-wrap' }, [
      E('table', { class: 'table fkp_mon__table' }, [
        E('thead', {}, [
          E('tr', { class: 'tr table-titles' }, [
            E('th', { class: 'th' }, _('Proto')),
            E('th', { class: 'th' }, _('Device')),
            E('th', { class: 'th' }, _('Destination')),
            E('th', { class: 'th' }, _('Route')),
            E('th', { class: 'th' }, _('Upload')),
            E('th', { class: 'th' }, _('Download')),
          ]),
        ]),
        E('tbody', { id: 'yr-mon-tbody' }, [
          E('tr', { class: 'tr' }, [E('td', { colSpan: 6, class: 'td fkp_mon__empty' }, _('Loading connections...'))]),
        ]),
      ]),
    ]),
  ]);
}

export function initController() {
  onMount('yr-monitoring-root').then((root) => {
    if (!root) return;
    if (root.dataset.bound === '1') return;
    root.dataset.bound = '1';

    const refresh = async () => {
      if (paused) return;
      try {
        const data = await fetchConnections();
        if (data) {
          latest = data;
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
