// Dashboard tab: Yuroray-style native LuCI layout with per-subscription groups and working latency ping.
import { YURORAY_UCI_PACKAGE } from '../../../constants';
import { callUbus } from '../../../helpers/callUbus';
import { E } from '../../../helpers/element';
import { copyToClipboard } from '../../../helpers/copyToClipboard';
import { isDocumentVisible } from '../../../helpers/isDocumentVisible';
import { onMount } from '../../../helpers/onMount';
import { prettyBytes } from '../../../helpers/prettyBytes';
import { showToast } from '../../../helpers/showToast';
import { isActiveLuciTab } from '../../helpers/isActiveLuciTab';
import { latencyClassName } from '../../helpers/latencyClassName';
import { TabServiceInstance } from '../../services/tab.service';

interface DashboardNode {
  tag: string;
  name: string;
  protocol: string;
  link: string;
  selected: boolean;
  delay: number | null;
  alive: boolean | null;
}

interface DashboardGroup {
  id: string;
  kind: 'subscription' | 'manual';
  name: string;
  url?: string;
  updated_at?: number;
  userinfo?: {
    upload?: number;
    download?: number;
    total?: number;
    expire?: number;
  };
  nodes: DashboardNode[];
}

interface DashboardSection {
  id: string;
  name: string;
  tag: string;
  action: string;
  selected_tag: string;
  groups: DashboardGroup[];
}

interface DashboardPayload {
  sections: DashboardSection[];
  traffic: { up: number; down: number };
}

const DASHBOARD_POLL_MS = 10000;
let pollTimer: ReturnType<typeof setInterval> | null = null;
let lastData: DashboardPayload | null = null;
let busyAction = false;

async function fetchDashboard(): Promise<DashboardPayload> {
  const ubusRes = await callUbus<DashboardPayload>({
    object: 'yuroray',
    method: 'dashboard',
    timeoutMs: 4000,
  });
  if (ubusRes.success && ubusRes.data) {
    return ubusRes.data;
  }
  const res = await fs.exec('/usr/bin/yuroray', ['dashboard']);
  if (res.code !== 0 || !res.stdout) {
    throw new Error(res.stderr || _('Failed to load dashboard'));
  }
  return JSON.parse(res.stdout) as DashboardPayload;
}

function formatExpire(sec?: number): string {
  if (!sec || sec <= 0) return '';
  const d = new Date(sec * 1000);
  if (Number.isNaN(d.getTime())) return '';
  return d.toLocaleDateString();
}

function renderGroupMeta(group: DashboardGroup): HTMLElement | null {
  const parts: string[] = [];
  const ui = group.userinfo;
  if (ui && typeof ui.total === 'number' && ui.total > 0) {
    const used = (ui.upload || 0) + (ui.download || 0);
    parts.push(`${prettyBytes(used)} / ${prettyBytes(ui.total)}`);
  }
  const exp = formatExpire(ui?.expire);
  if (exp) {
    parts.push(`${_('Expires')}: ${exp}`);
  }
  if (parts.length === 0) return null;
  return E('span', { class: 'fkp_dash__sub-meta' }, parts.join(' · '));
}

function renderNodeRow(
  sectionId: string,
  node: DashboardNode,
  onSelect: (sectionId: string, tag: string) => void,
  onPingNode: (tag: string, btn: HTMLElement) => void,
): HTMLElement {
  const delayText =
    node.delay === null
      ? '—'
      : node.delay < 0
        ? _('Timeout')
        : `${node.delay} ms`;
  const delayClass =
    node.delay === null
      ? 'fkp_dash__latency fkp_dashboard-page__outbound-grid__item__latency--empty'
      : `fkp_dash__latency ${latencyClassName(node.delay < 0 ? 0 : node.delay)}`;

  const pingBtn = E(
    'button',
    {
      type: 'button',
      class: 'btn cbi-button cbi-button-neutral fkp_dash__btn',
      title: _('Ping server'),
    },
    _('Ping'),
  );
  pingBtn.addEventListener('click', (ev) => {
    ev.stopPropagation();
    onPingNode(node.tag, pingBtn);
  });

  const copyBtn = node.link
    ? E(
        'button',
        {
          type: 'button',
          class: 'btn cbi-button cbi-button-neutral fkp_dash__btn',
          title: _('Copy link'),
        },
        _('Copy'),
      )
    : null;

  if (copyBtn) {
    copyBtn.addEventListener('click', (ev) => {
      ev.stopPropagation();
      copyToClipboard(node.link);
      showToast(_('Link copied'), 'success');
    });
  }

  const row = E(
    'tr',
    {
      class: `tr fkp_dash__row${node.selected ? ' fkp_dash__row--selected' : ''}`,
    },
    [
      E('td', { class: 'td fkp_dash__cell-name' }, [
        E('span', { class: 'fkp_dash__radio' }, node.selected ? '●' : '○'),
        E('span', { class: 'fkp_dash__name' }, node.name),
        E('span', { class: 'fkp_dash__proto' }, node.protocol.toUpperCase()),
      ]),
      E('td', { class: `td fkp_dash__cell-lat ${delayClass}` }, delayText),
      E('td', { class: 'td fkp_dash__cell-act' }, [
        pingBtn,
        ...(copyBtn ? [copyBtn] : []),
      ]),
    ],
  );

  row.addEventListener('click', () => {
    if (!node.selected) {
      onSelect(sectionId, node.tag);
    }
  });

  return row;
}

function renderDashboardContent(
  root: HTMLElement,
  data: DashboardPayload,
  onSelect: (sectionId: string, tag: string) => void,
  onPingNode: (tag: string, btn: HTMLElement) => void,
) {
  const upEl = root.querySelector('#yr-dash-up');
  const downEl = root.querySelector('#yr-dash-down');
  const secCountEl = root.querySelector('#yr-dash-sections-count');
  if (upEl) upEl.textContent = prettyBytes(data.traffic?.up || 0);
  if (downEl) downEl.textContent = prettyBytes(data.traffic?.down || 0);
  if (secCountEl) secCountEl.textContent = `${data.sections?.length || 0}`;

  const container = root.querySelector('#yr-dash-sections');
  if (!container) return;

  if (!data.sections || data.sections.length === 0) {
    container.replaceChildren(
      E('div', { class: 'cbi-section-descr fkp_dash__empty' }, _('No active sections configured yet')),
    );
    return;
  }

  const sectionEls = data.sections.map((sec) => {
    const groupEls = (sec.groups || []).map((grp) => {
      const metaEl = renderGroupMeta(grp);
      const header = E('div', { class: 'fkp_dash__sub-header' }, [
        E('div', { class: 'fkp_dash__sub-title-wrap' }, [
          E('strong', {}, grp.name),
          E('span', { class: 'fkp_dash__sub-kind' }, `[${grp.kind === 'subscription' ? _('Subscription') : _('Manual')}]`),
          E('span', { class: 'fkp_dash__sub-count' }, `(${grp.nodes.length})`),
        ]),
        ...(metaEl ? [metaEl] : []),
      ]);

      const table =
        grp.nodes.length > 0
          ? E('table', { class: 'table fkp_dash__table' }, [
              E(
                'tbody',
                {},
                grp.nodes.map((n) => renderNodeRow(sec.id, n, onSelect, onPingNode)),
              ),
            ])
          : E('div', { class: 'fkp_dash__empty-sub' }, _('No servers in this subscription'));

      return E('div', { class: 'fkp_dash__sub-group' }, [header, table]);
    });

    return E('div', { class: 'cbi-section fkp_dash__section' }, [
      E('h3', { class: 'fkp_dash__section-title' }, `${sec.name} (${sec.action.toUpperCase()})`),
      E(
        'div',
        { class: 'cbi-section-node' },
        groupEls.length > 0
          ? groupEls
          : [E('div', { class: 'fkp_dash__empty-sub' }, _('No connection sources'))],
      ),
    ]);
  });

  container.replaceChildren(...sectionEls);
}

export const styles = `
#cbi-${YURORAY_UCI_PACKAGE}-dashboard-_mount_node { display: block !important; width: 100% !important; }
#cbi-${YURORAY_UCI_PACKAGE}-dashboard > h3 { display: none; }
.fkp_dash { width: 100%; }
.fkp_dash__summary { display: flex; flex-wrap: wrap; gap: 16px; padding: 8px 12px; margin-bottom: 10px; border: 1px solid var(--border-color-medium, #d4d4d4); background: var(--background-color-low, #f9f9f9); }
.fkp_dash__stat { font-size: 0.92em; }
.fkp_dash__stat strong { margin-left: 4px; }
.fkp_dash__toolbar { display: flex; flex-wrap: wrap; gap: 6px; margin-bottom: 12px; }
.fkp_dash__section { margin-bottom: 14px; }
.fkp_dash__section-title { margin-bottom: 8px !important; }
.fkp_dash__sub-group { margin-bottom: 10px; border: 1px solid var(--border-color-medium, #d4d4d4); }
.fkp_dash__sub-header { display: flex; flex-wrap: wrap; justify-content: space-between; align-items: center; gap: 8px; padding: 6px 10px; background: var(--background-color-low, #f4f4f4); border-bottom: 1px solid var(--border-color-medium, #d4d4d4); }
.fkp_dash__sub-title-wrap { display: flex; align-items: center; gap: 6px; }
.fkp_dash__sub-kind { font-size: 0.85em; opacity: 0.75; }
.fkp_dash__sub-count { font-size: 0.85em; opacity: 0.7; }
.fkp_dash__sub-meta { font-size: 0.85em; opacity: 0.8; }
.fkp_dash__table { width: 100%; margin: 0 !important; }
.fkp_dash__row { cursor: pointer; }
.fkp_dash__row:hover { background: var(--background-color-low, rgba(0,0,0,0.03)); }
.fkp_dash__row--selected { background: rgba(9, 105, 218, 0.08); font-weight: 600; }
.fkp_dash__cell-name { width: 100%; }
.fkp_dash__radio { margin-right: 8px; color: var(--primary-color-high, #0969da); }
.fkp_dash__name { margin-right: 8px; }
.fkp_dash__proto { font-size: 0.78em; opacity: 0.7; }
.fkp_dash__cell-lat { white-space: nowrap; text-align: right; min-width: 72px; font-weight: 600; }
.fkp_dash__cell-act { white-space: nowrap; text-align: right; }
.fkp_dash__btn { padding: 2px 8px !important; font-size: 0.85em !important; margin-left: 4px; }
.fkp_dashboard-page__outbound-grid__item__latency--green { color: var(--success-color-medium, #1a7f37); }
.fkp_dashboard-page__outbound-grid__item__latency--yellow { color: var(--warn-color-medium, #9a6700); }
.fkp_dashboard-page__outbound-grid__item__latency--red { color: var(--error-color-medium, #cf222e); }
.fkp_dashboard-page__outbound-grid__item__latency--empty { opacity: 0.6; }
.fkp_dash__empty, .fkp_dash__empty-sub { padding: 12px; text-align: center; opacity: 0.7; }
`;

export function render(): HTMLElement {
  return E('div', { id: 'yr-dashboard-root', class: 'fkp_dash' }, [
    E('div', { class: 'fkp_dash__summary' }, [
      E('span', { class: 'fkp_dash__stat' }, [
        _('Upload Traffic') + ':',
        E('strong', { id: 'yr-dash-up' }, '0 B'),
      ]),
      E('span', { class: 'fkp_dash__stat' }, [
        _('Download Traffic') + ':',
        E('strong', { id: 'yr-dash-down' }, '0 B'),
      ]),
      E('span', { class: 'fkp_dash__stat' }, [
        _('Active Sections') + ':',
        E('strong', { id: 'yr-dash-sections-count' }, '0'),
      ]),
    ]),
    E('div', { class: 'fkp_dash__toolbar' }, [
      E('button', { id: 'yr-dash-ping', type: 'button', class: 'btn cbi-button cbi-button-action' }, _('Test Latency')),
      E('button', { id: 'yr-dash-upd-subs', type: 'button', class: 'btn cbi-button cbi-button-neutral' }, _('Update Subscriptions')),
      E('button', { id: 'yr-dash-upd-lists', type: 'button', class: 'btn cbi-button cbi-button-neutral' }, _('Update Lists')),
      E('button', { id: 'yr-dash-refresh', type: 'button', class: 'btn cbi-button cbi-button-neutral' }, _('Refresh')),
    ]),
    E('div', { id: 'yr-dash-sections' }, [
      E('div', { class: 'fkp_dash__empty' }, _('Loading dashboard...')),
    ]),
  ]);
}

export function initController() {
  onMount('yr-dashboard-root').then((root) => {
    if (!root) return;
    if (root.dataset.bound === '1') return;
    root.dataset.bound = '1';

    const refresh = async () => {
      try {
        lastData = await fetchDashboard();
        renderDashboardContent(root, lastData, handleSelect, handlePingNode);
      } catch {
        const container = root.querySelector('#yr-dash-sections');
        if (container && !lastData) {
          container.replaceChildren(
            E('div', { class: 'fkp_dash__empty' }, _('Dashboard currently unavailable')),
          );
        }
      }
    };

    const handleSelect = async (sectionId: string, tag: string) => {
      if (busyAction) return;
      busyAction = true;
      try {
        const res = await fs.exec('/usr/bin/yuroray', ['select_node', sectionId, tag]);
        if (res.code !== 0) throw new Error(res.stderr || _('Failed to switch server'));
        showToast(_('Active server updated'), 'success');
        await refresh();
      } catch (err) {
        showToast(err instanceof Error ? err.message : _('Failed to switch server'), 'error');
      } finally {
        busyAction = false;
      }
    };

    const handlePingNode = async (tag: string, btn: HTMLElement) => {
      btn.setAttribute('disabled', 'disabled');
      try {
        const res = await fs.exec('/usr/bin/yuroray', ['test_latency', tag]);
        if (res.code !== 0) throw new Error(res.stderr || _('Ping failed'));
        await refresh();
      } catch (err) {
        showToast(err instanceof Error ? err.message : _('Ping failed'), 'error');
      } finally {
        btn.removeAttribute('disabled');
      }
    };

    const runAction = async (cmd: string, okMsg: string, btnId: string) => {
      if (busyAction) return;
      busyAction = true;
      const btn = root.querySelector(`#${btnId}`);
      btn?.setAttribute('disabled', 'disabled');
      try {
        const res = await fs.exec('/usr/bin/yuroray', [cmd]);
        if (res.code !== 0) throw new Error(res.stderr || _('Action failed'));
        showToast(okMsg, 'success');
        await refresh();
      } catch (err) {
        showToast(err instanceof Error ? err.message : _('Action failed'), 'error');
      } finally {
        btn?.removeAttribute('disabled');
        busyAction = false;
      }
    };

    root.querySelector('#yr-dash-ping')?.addEventListener('click', () =>
      runAction('test_latency', _('Server latency updated'), 'yr-dash-ping'),
    );
    root.querySelector('#yr-dash-upd-subs')?.addEventListener('click', () =>
      runAction('update_subscriptions', _('Subscriptions updated'), 'yr-dash-upd-subs'),
    );
    root.querySelector('#yr-dash-upd-lists')?.addEventListener('click', () =>
      runAction('update_rulesets', _('Rule lists updated'), 'yr-dash-upd-lists'),
    );
    root.querySelector('#yr-dash-refresh')?.addEventListener('click', () => refresh());

    refresh();

    TabServiceInstance.onChange((activeId) => {
      if (activeId === 'dashboard' && document.body.contains(root)) {
        void refresh();
      }
    });

    if (pollTimer) clearInterval(pollTimer);
    pollTimer = setInterval(() => {
      if (!document.body.contains(root)) {
        if (pollTimer) clearInterval(pollTimer);
        pollTimer = null;
        return;
      }
      if (isDocumentVisible() && isActiveLuciTab('dashboard')) {
        refresh();
      }
    }, DASHBOARD_POLL_MS);
  });
}

export const DashboardTab = {
  render,
  initController,
  styles,
};
