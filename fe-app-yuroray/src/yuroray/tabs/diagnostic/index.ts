// Status (Diagnostic) tab:
// - Xray-core & service status + Start/Stop/Restart
// - NEW: WAN IP & ISP Internet connectivity test (direct via WAN, bypassing VPN)
// - DNS & Exit IP checks
// - Migrated from Components: Yuroray & Xray-core version check and updates
import { YURORAY_UCI_PACKAGE } from '../../../constants';
import { E } from '../../../helpers/element';
import { onMount } from '../../../helpers/onMount';
import { showToast } from '../../../helpers/showToast';

interface DiagResult {
  core: {
    installed: boolean;
    name: string;
    version: string;
    outdated: boolean;
    required: string;
    problem: string;
  };
  service: {
    running: boolean;
    pid: number;
    rss_kb: number;
    uptime: number;
    mem: { total_kb: number; available_kb: number };
  };
  dns: {
    ok: boolean;
    resolved: string[];
  };
  wan_isp: {
    wan_interface: string;
    wan_ips: string[];
    has_wan_ip: boolean;
    wan_public: boolean;
    behind_cgnat: boolean;
    isp_internet_ok: boolean;
    latency_ms: number;
    error: string;
  };
  traffic: {
    exit_ip: string;
    answered: boolean;
  };
}

interface UpdatesInfo {
  app: {
    repo: string;
    current: string;
    latest: string;
    update_available: boolean;
  };
  xray: {
    repo: string;
    arch: string;
    current: string;
    latest: string;
    update_available: boolean;
  };
}

function badge(ok: boolean, text: string): HTMLElement {
  return E(
    'span',
    { class: `yr_status__badge ${ok ? 'yr_status__badge--ok' : 'yr_status__badge--err'}` },
    text,
  );
}

function kvRow(label: string, value: string | HTMLElement): HTMLElement {
  return E('div', { class: 'yr_status__row' }, [
    E('span', { class: 'yr_status__label' }, label),
    typeof value === 'string' ? E('span', { class: 'yr_status__val' }, value) : value,
  ]);
}

function renderDiagCards(root: HTMLElement, d: DiagResult) {
  const host = root.querySelector('#yr-status-cards');
  if (!host) return;

  const wanIpsText = d.wan_isp.has_wan_ip
    ? `${d.wan_isp.wan_ips.join(', ')}${d.wan_isp.behind_cgnat ? ' (CGNAT)' : d.wan_isp.wan_public ? ' (Public)' : ' (Private)'}`
    : _('No IP assigned');

  const ispBadge = d.wan_isp.isp_internet_ok
    ? badge(
        true,
        d.wan_isp.latency_ms >= 0
          ? `${_('Working')} (${d.wan_isp.latency_ms} ms)`
          : _('Working'),
      )
    : badge(false, d.wan_isp.error || _('Unreachable'));

  const rssMb = d.service.rss_kb > 0 ? `${(d.service.rss_kb / 1024).toFixed(1)} MB` : '—';
  const memAvailMb = d.service.mem?.available_kb
    ? `${(d.service.mem.available_kb / 1024).toFixed(0)} / ${(d.service.mem.total_kb / 1024).toFixed(0)} MB`
    : '—';

  host.replaceChildren(
    E('div', { class: 'yr_status__card' }, [
      E('h4', {}, _('Service & Xray-core')),
      kvRow(_('Service Status'), badge(d.service.running, d.service.running ? _('Running') : _('Stopped'))),
      kvRow(_('Xray-core'), d.core.installed ? `${d.core.version || _('Installed')}` : badge(false, _('Not installed'))),
      kvRow(_('Xray Memory (RSS)'), rssMb),
      kvRow(_('Router Free / Total RAM'), memAvailMb),
    ]),
    E('div', { class: 'yr_status__card' }, [
      E('h4', {}, _('WAN & ISP Internet Test')),
      kvRow(_('WAN Interface'), d.wan_isp.wan_interface || _('Not detected')),
      kvRow(_('WAN Provider IP'), badge(d.wan_isp.has_wan_ip, wanIpsText)),
      kvRow(_('ISP Internet (Direct)'), ispBadge),
    ]),
    E('div', { class: 'yr_status__card' }, [
      E('h4', {}, _('DNS & Proxy Connectivity')),
      kvRow(
        _('DNS Resolution'),
        badge(d.dns.ok, d.dns.ok ? d.dns.resolved.join(', ') : _('Failed')),
      ),
      kvRow(
        _('Current Exit IP'),
        badge(d.traffic.answered, d.traffic.answered ? d.traffic.exit_ip : _('Unavailable')),
      ),
    ]),
  );
}

function renderUpdatesCard(root: HTMLElement, u: UpdatesInfo) {
  const box = root.querySelector('#yr-updates-info');
  if (!box) return;

  box.replaceChildren(
    kvRow(
      _('Yuroray App'),
      `${u.app.current || 'dev'} → ${u.app.latest || '—'}${u.app.update_available ? ` (${_('Update available')})` : ''}`,
    ),
    kvRow(
      _('Xray-core'),
      `${u.xray.current || _('Not installed')} → ${u.xray.latest || '—'}${u.xray.arch ? ` [${u.xray.arch}]` : ''}${u.xray.update_available ? ` (${_('Update available')})` : ''}`,
    ),
  );
}

export const styles = `
#cbi-${YURORAY_UCI_PACKAGE}-diagnostic-_mount_node { display: block !important; width: 100% !important; }
#cbi-${YURORAY_UCI_PACKAGE}-diagnostic > h3 { display: none; }
.yr_status { display: flex; flex-direction: column; gap: 12px; width: 100%; }
.yr_status__toolbar { display: flex; flex-wrap: wrap; gap: 8px; }
.yr_status__grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(280px, 1fr)); gap: 12px; }
.yr_status__card { border: 1px solid var(--border-color-medium, #d0d7de); border-radius: 6px; padding: 12px; display: flex; flex-direction: column; gap: 8px; }
.yr_status__card h4 { margin: 0 0 4px 0; font-size: 1em; border-bottom: 1px solid var(--border-color-low, #e5e5e5); padding-bottom: 6px; }
.yr_status__row { display: flex; justify-content: space-between; align-items: center; gap: 10px; font-size: 0.92em; }
.yr_status__label { opacity: 0.8; }
.yr_status__val { font-weight: 600; text-align: right; }
.yr_status__badge { display: inline-block; padding: 2px 8px; border-radius: 4px; font-size: 0.85em; font-weight: 600; }
.yr_status__badge--ok { background: rgba(46, 160, 67, 0.16); color: #1a7f37; }
.yr_status__badge--err { background: rgba(207, 34, 46, 0.14); color: #cf222e; }
`;

export function render(): HTMLElement {
  return E('div', { id: 'yr-status-root', class: 'yr_status' }, [
    E('div', { class: 'yr_status__toolbar' }, [
      E('button', { id: 'yr-btn-start', type: 'button', class: 'btn cbi-button cbi-button-apply' }, _('Start')),
      E('button', { id: 'yr-btn-restart', type: 'button', class: 'btn cbi-button cbi-button-action' }, _('Restart')),
      E('button', { id: 'yr-btn-stop', type: 'button', class: 'btn cbi-button cbi-button-reset' }, _('Stop')),
      E('button', { id: 'yr-btn-recheck', type: 'button', class: 'btn cbi-button cbi-button-neutral' }, _('Run Diagnostics')),
    ]),
    E('div', { id: 'yr-status-cards', class: 'yr_status__grid' }, [
      E('div', { class: 'yr_status__card' }, _('Running diagnostics...')),
    ]),
    E('div', { class: 'yr_status__card' }, [
      E('h4', {}, _('Updates (Yuroray & Xray-core)')),
      E('div', { id: 'yr-updates-info' }, _('Click "Check Updates" to query GitHub releases')),
      E('div', { class: 'yr_status__toolbar', style: 'margin-top:6px;' }, [
        E('button', { id: 'yr-btn-check-upd', type: 'button', class: 'btn cbi-button cbi-button-neutral' }, _('Check Updates')),
        E('button', { id: 'yr-btn-upd-xray', type: 'button', class: 'btn cbi-button cbi-button-action' }, _('Update Xray-core')),
        E('button', { id: 'yr-btn-upd-app', type: 'button', class: 'btn cbi-button cbi-button-apply' }, _('Update Yuroray')),
      ]),
    ]),
  ]);
}

export function initController() {
  onMount('yr-status-root').then((root) => {
    if (!root) return;

    const loadDiagnostics = async () => {
      const btn = root.querySelector('#yr-btn-recheck');
      btn?.setAttribute('disabled', 'disabled');
      try {
        const res = await fs.exec('/usr/bin/yuroray', ['diagnostics']);
        if (res.code !== 0 || !res.stdout) throw new Error(res.stderr || _('Diagnostics failed'));
        renderDiagCards(root, JSON.parse(res.stdout) as DiagResult);
      } catch (err) {
        showToast(err instanceof Error ? err.message : _('Diagnostics failed'), 'error');
      } finally {
        btn?.removeAttribute('disabled');
      }
    };

    const runServiceCmd = async (cmd: string, label: string) => {
      try {
        const res = await fs.exec('/usr/bin/yuroray', [cmd]);
        if (res.code !== 0) throw new Error(res.stderr || _('Command failed'));
        showToast(label, 'success');
        await loadDiagnostics();
      } catch (err) {
        showToast(err instanceof Error ? err.message : _('Command failed'), 'error');
      }
    };

    const checkUpdates = async () => {
      const btn = root.querySelector('#yr-btn-check-upd');
      btn?.setAttribute('disabled', 'disabled');
      try {
        const res = await fs.exec('/usr/bin/yuroray', ['check_updates']);
        if (res.code !== 0 || !res.stdout) throw new Error(res.stderr || _('Failed to check updates'));
        renderUpdatesCard(root, JSON.parse(res.stdout) as UpdatesInfo);
      } catch (err) {
        showToast(err instanceof Error ? err.message : _('Failed to check updates'), 'error');
      } finally {
        btn?.removeAttribute('disabled');
      }
    };

    const runUpdate = async (cmd: string, btnId: string, label: string) => {
      const btn = root.querySelector(`#${btnId}`);
      btn?.setAttribute('disabled', 'disabled');
      try {
        const res = await fs.exec('/usr/bin/yuroray', [cmd]);
        const parsed = res.stdout ? (JSON.parse(res.stdout) as { ok?: boolean; error?: string; version?: string }) : {};
        if (res.code !== 0 || !parsed.ok) {
          throw new Error(parsed.error || res.stderr || _('Update failed'));
        }
        showToast(`${label}: ${parsed.version || 'OK'}`, 'success');
        await loadDiagnostics();
      } catch (err) {
        showToast(err instanceof Error ? err.message : _('Update failed'), 'error');
      } finally {
        btn?.removeAttribute('disabled');
      }
    };

    root.querySelector('#yr-btn-start')?.addEventListener('click', () => runServiceCmd('start', _('Yuroray started')));
    root.querySelector('#yr-btn-restart')?.addEventListener('click', () => runServiceCmd('restart', _('Yuroray restarted')));
    root.querySelector('#yr-btn-stop')?.addEventListener('click', () => runServiceCmd('stop', _('Yuroray stopped')));
    root.querySelector('#yr-btn-recheck')?.addEventListener('click', () => loadDiagnostics());
    root.querySelector('#yr-btn-check-upd')?.addEventListener('click', () => checkUpdates());
    root.querySelector('#yr-btn-upd-xray')?.addEventListener('click', () =>
      runUpdate('update_xray', 'yr-btn-upd-xray', _('Xray-core updated')),
    );
    root.querySelector('#yr-btn-upd-app')?.addEventListener('click', () =>
      runUpdate('update_app', 'yr-btn-upd-app', _('Yuroray updated')),
    );

    loadDiagnostics();
  });
}

export const DiagnosticTab = {
  render,
  initController,
  styles,
};
