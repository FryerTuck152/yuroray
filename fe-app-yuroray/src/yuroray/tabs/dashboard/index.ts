// Dashboard tab: strictly separated per-subscription groups + single-column vertical server list.
import { YURORAY_UCI_PACKAGE } from '../../../constants';
import { E } from '../../../helpers/element';
import { copyToClipboard } from '../../../helpers/copyToClipboard';
import { isDocumentVisible } from '../../../helpers/isDocumentVisible';
import { onMount } from '../../../helpers/onMount';
import { prettyBytes } from '../../../helpers/prettyBytes';
import { showToast } from '../../../helpers/showToast';
import { isActiveLuciTab } from '../../helpers/isActiveLuciTab';
import { latencyClassName } from '../../helpers/latencyClassName';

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
  return E('span', { class: 'yr_dash__sub-meta' }, parts.join(' • '));
}

function renderNodeRow(
  sectionId: string,
  node: DashboardNode,
  onSelect: (sectionId: string, tag: string) => void,
): HTMLElement {
  const delayText =
    node.delay === null
      ? '—'
      : node.delay < 0
        ? _('Timeout')
        : `${node.delay} ms`;
  const delayClass =
    node.delay === null
      ? 'yr_dash__latency'
      : `yr_dash__latency ${latencyClassName(node.delay < 0 ? 0 : node.delay)}`;

  const copyBtn = node.link
    ? E(
        'button',
        {
          type: 'button',
          class: 'btn cbi-button cbi-button-neutral yr_dash__copy-btn',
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
    'div',
    {
      class: `yr_dash__node-row${node.selected ? ' yr_dash__node-row--selected' : ''}`,
      role: 'button',
      tabindex: '0',
    },
    [
      E('div', { class: 'yr_dash__node-main' }, [
        E('span', { class: 'yr_dash__node-dot' }, node.selected ? '●' : '○'),
        E('span', { class: 'yr_dash__node-name' }, node.name),
        E('span', { class: 'yr_dash__node-proto' }, node.protocol.toUpperCase()),
      ]),
      E('div', { class: 'yr_dash__node-actions' }, [
        E('span', { class: delayClass }, delayText),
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
      E('div', { class: 'yr_dash__empty' }, _('No active sections configured yet')),
    );
    return;
  }

  const sectionEls = data.sections.map((sec) => {
    const groupEls = (sec.groups || []).map((grp) => {
      const metaEl = renderGroupMeta(grp);
      const header = E('div', { class: 'yr_dash__sub-header' }, [
        E('div', { class: 'yr_dash__sub-title-wrap' }, [
          E(
            'span',
            { class: 'yr_dash__sub-badge' },
            grp.kind === 'subscription' ? _('Subscription') : _('Manual'),
          ),
          E('strong', { class: 'yr_dash__sub-title' }, grp.name),
          E('span', { class: 'yr_dash__sub-count' }, `(${grp.nodes.length})`),
        ]),
        ...(metaEl ? [metaEl] : []),
      ]);

      // Single-column vertical stack of servers (в столбик)
      const list = E(
        'div',
        { class: 'yr_dash__node-column' },
        grp.nodes.length > 0
          ? grp.nodes.map((n) => renderNodeRow(sec.id, n, onSelect))
          : [E('div', { class: 'yr_dash__empty-sub' }, _('No servers in this subscription'))],
      );

      return E('div', { class: 'yr_dash__sub-group' }, [header, list]);
    });

    return E('div', { class: 'yr_dash__section' }, [
      E('div', { class: 'yr_dash__section-header' }, [
        E('span', { class: 'yr_dash__section-title' }, sec.name),
        E('span', { class: 'yr_dash__section-action' }, sec.action.toUpperCase()),
      ]),
      E(
        'div',
        { class: 'yr_dash__section-body' },
        groupEls.length > 0
          ? groupEls
          : [E('div', { class: 'yr_dash__empty-sub' }, _('No connection sources'))],
      ),
    ]);
  });

  container.replaceChildren(...sectionEls);
}

export const styles = `
#cbi-${YURORAY_UCI_PACKAGE}-dashboard-_mount_node { display: block !important; width: 100% !important; }
#cbi-${YURORAY_UCI_PACKAGE}-dashboard > h3 { display: none; }
.yr_dash { width: 100%; box-sizing: border-box; }
.yr_dash__widgets { display: grid; grid-template-columns: repeat(auto-fit, minmax(160px, 1fr)); gap: 10px; margin-bottom: 12px; }
.yr_dash__widget { border: 1px solid var(--border-color-medium, #d0d7de); border-radius: 6px; padding: 10px 12px; background: var(--background-color-high, transparent); }
.yr_dash__widget-label { font-size: 0.85em; opacity: 0.75; margin-bottom: 4px; }
.yr_dash__widget-value { font-size: 1.2em; font-weight: 700; }
.yr_dash__toolbar { display: flex; flex-wrap: wrap; gap: 8px; margin-bottom: 12px; }
.yr_dash__section { border: 1px solid var(--border-color-medium, #d0d7de); border-radius: 6px; margin-bottom: 14px; overflow: hidden; }
.yr_dash__section-header { display: flex; justify-content: space-between; align-items: center; padding: 8px 12px; background: var(--background-color-low, #f0f0f0); font-weight: 700; }
.yr_dash__section-title { font-size: 1.05em; }
.yr_dash__section-action { font-size: 0.78em; opacity: 0.75; }
.yr_dash__section-body { padding: 10px 12px; display: flex; flex-direction: column; gap: 12px; }
.yr_dash__sub-group { border: 1px solid var(--border-color-low, #e0e0e0); border-radius: 5px; padding: 8px 10px; }
.yr_dash__sub-header { display: flex; flex-wrap: wrap; justify-content: space-between; align-items: center; gap: 6px; margin-bottom: 8px; padding-bottom: 6px; border-bottom: 1px solid var(--border-color-low, #e5e5e5); }
.yr_dash__sub-title-wrap { display: flex; align-items: center; gap: 6px; }
.yr_dash__sub-badge { font-size: 0.75em; padding: 2px 6px; border-radius: 4px; background: var(--background-color-low, #e8e8e8); font-weight: 600; }
.yr_dash__sub-count { opacity: 0.7; font-size: 0.9em; }
.yr_dash__sub-meta { font-size: 0.85em; opacity: 0.8; }
/* Single-column vertical layout (в столбик) */
.yr_dash__node-column { display: flex; flex-direction: column; gap: 6px; width: 100%; }
.yr_dash__node-row { display: flex; justify-content: space-between; align-items: center; gap: 10px; width: 100%; box-sizing: border-box; padding: 8px 10px; border: 1px solid var(--border-color-medium, #d0d7de); border-radius: 5px; cursor: pointer; transition: border-color 0.15s, background-color 0.15s; }
.yr_dash__node-row:hover { border-color: var(--primary-color-high, #0969da); }
.yr_dash__node-row--selected { border-color: var(--primary-color-high, #0969da); background: rgba(9, 105, 218, 0.08); font-weight: 600; }
.yr_dash__node-main { display: flex; align-items: center; gap: 8px; min-width: 0; flex: 1; }
.yr_dash__node-dot { color: var(--primary-color-high, #0969da); flex-shrink: 0; }
.yr_dash__node-name { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.yr_dash__node-proto { font-size: 0.72em; padding: 1px 5px; border-radius: 3px; background: var(--background-color-low, #eee); opacity: 0.85; flex-shrink: 0; }
.yr_dash__node-actions { display: flex; align-items: center; gap: 8px; flex-shrink: 0; }
.yr_dash__latency { font-size: 0.85em; font-weight: 600; min-width: 54px; text-align: right; }
.yr_dash__copy-btn { padding: 2px 8px !important; font-size: 0.8em !important; }
.yr_dash__empty, .yr_dash__empty-sub { padding: 14px; text-align: center; opacity: 0.7; }
`;

export function render(): HTMLElement {
  return E('div', { id: 'yr-dashboard-root', class: 'yr_dash' }, [
    E('div', { class: 'yr_dash__widgets' }, [
      E('div', { class: 'yr_dash__widget' }, [
        E('div', { class: 'yr_dash__widget-label' }, _('Upload Traffic')),
        E('div', { id: 'yr-dash-up', class: 'yr_dash__widget-value' }, '0 B'),
      ]),
      E('div', { class: 'yr_dash__widget' }, [
        E('div', { class: 'yr_dash__widget-label' }, _('Download Traffic')),
        E('div', { id: 'yr-dash-down', class: 'yr_dash__widget-value' }, '0 B'),
      ]),
      E('div', { class: 'yr_dash__widget' }, [
        E('div', { class: 'yr_dash__widget-label' }, _('Active Sections')),
        E('div', { id: 'yr-dash-sections-count', class: 'yr_dash__widget-value' }, '0'),
      ]),
    ]),
    E('div', { class: 'yr_dash__toolbar' }, [
      E('button', { id: 'yr-dash-ping', type: 'button', class: 'btn cbi-button cbi-button-action' }, _('Test Latency')),
      E('button', { id: 'yr-dash-upd-subs', type: 'button', class: 'btn cbi-button cbi-button-neutral' }, _('Update Subscriptions')),
      E('button', { id: 'yr-dash-upd-lists', type: 'button', class: 'btn cbi-button cbi-button-neutral' }, _('Update Lists')),
      E('button', { id: 'yr-dash-refresh', type: 'button', class: 'btn cbi-button cbi-button-neutral' }, _('Refresh')),
    ]),
    E('div', { id: 'yr-dash-sections' }, [
      E('div', { class: 'yr_dash__empty' }, _('Loading dashboard...')),
    ]),
  ]);
}

export function initController() {
  onMount('yr-dashboard-root').then((root) => {
    if (!root) return;

    const refresh = async () => {
      try {
        lastData = await fetchDashboard();
        renderDashboardContent(root, lastData, handleSelect);
      } catch {
        const container = root.querySelector('#yr-dash-sections');
        if (container && !lastData) {
          container.replaceChildren(
            E('div', { class: 'yr_dash__empty' }, _('Dashboard currently unavailable')),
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
      runAction('test_latency', _('Latency updated from Xray Observatory'), 'yr-dash-ping'),
    );
    root.querySelector('#yr-dash-upd-subs')?.addEventListener('click', () =>
      runAction('update_subscriptions', _('Subscriptions updated'), 'yr-dash-upd-subs'),
    );
    root.querySelector('#yr-dash-upd-lists')?.addEventListener('click', () =>
      runAction('update_rulesets', _('Rule lists updated'), 'yr-dash-upd-lists'),
    );
    root.querySelector('#yr-dash-refresh')?.addEventListener('click', () => refresh());

    refresh();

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
