// Status & Diagnostics tab: authentic Yuroray-style diagnostic tables + Provider Availability table + Autostart button.
import { YURORAY_UCI_PACKAGE } from '../../../constants';
import { E } from '../../../helpers/element';
import { onMount } from '../../../helpers/onMount';
import { showToast } from '../../../helpers/showToast';
import { formatDuration } from '../../helpers/formatDuration';
import { refreshYurorayServiceState } from '../../services/core.service';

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
    enabled: boolean;
    pid: number;
    rss_kb: number;
    uptime: number;
    last_error?: string;
    conflicts?: Array<{ table: string; kind: string }>;
    router_uptime?: number;
    mem: { total_kb: number; available_kb: number };
    core?: {
      installed: boolean;
      name: string;
      version: string;
      outdated: boolean;
      required: string;
      problem: string;
    };
  };
  dns: {
    ok: boolean;
    resolved: string[];
    main?: { servers: string; answered: boolean; status: string; ms: number };
    bootstrap?: { servers: string; host: string; answered: boolean; status: string; ms: number } | null;
    local?: { answered: boolean; status: string; ms: number };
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
    router?: { excluded: boolean; dns_fakeip: boolean; answered: boolean; fakeip: boolean; ip: string };
    exit?: { section: string; answered: boolean; ip: string } | null;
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

let currentAutostart = true;

function statusSpan(ok: boolean, text: string): HTMLElement {
  return E('span', { class: ok ? 'fkp_diag__ok' : 'fkp_diag__err' }, text);
}

function tableSection(title: string, rows: Array<[string, string | HTMLElement]>): HTMLElement {
  return E('div', { class: 'cbi-section fkp_diag__section' }, [
    E('h3', {}, title),
    E('table', { class: 'table fkp_diag__table' }, [
      E(
        'tbody',
        {},
        rows.map(([k, v]) =>
          E('tr', { class: 'tr' }, [
            E('td', { class: 'td fkp_diag__key' }, k),
            E('td', { class: 'td fkp_diag__val' }, typeof v === 'string' ? v : [v]),
          ]),
        ),
      ),
    ]),
  ]);
}

function updateAutostartButton(root: HTMLElement, enabled: boolean) {
  currentAutostart = enabled;
  const btn = root.querySelector('#yr-btn-autostart');
  if (!btn) return;
  btn.textContent = enabled ? _('Disable Autostart') : _('Enable Autostart');
  btn.className = `btn cbi-button ${enabled ? 'cbi-button-reset' : 'cbi-button-apply'}`;
}

function renderDiagTables(root: HTMLElement, d: DiagResult) {
  const host = root.querySelector('#yr-status-tables');
  if (!host) return;

  updateAutostartButton(root, Boolean(d.service.enabled));

  const rssMb = d.service.rss_kb > 0 ? `${(d.service.rss_kb / 1024).toFixed(1)} MB` : '—';
  const memAvailMb = d.service.mem?.available_kb
    ? `${(d.service.mem.available_kb / 1024).toFixed(0)} / ${(d.service.mem.total_kb / 1024).toFixed(0)} MB`
    : '—';
  const conflictsText =
    d.service.conflicts && d.service.conflicts.length > 0
      ? d.service.conflicts.map((c) => `${c.table} (${c.kind})`).join(', ')
      : _('None');

  const serviceRows: Array<[string, string | HTMLElement]> = [
    [_('Service Status'), statusSpan(d.service.running, d.service.running ? _('Running') : _('Stopped'))],
    [_('Autostart'), statusSpan(Boolean(d.service.enabled), d.service.enabled ? _('Enabled') : _('Disabled'))],
    [_('Uptime'), d.service.running && d.service.uptime >= 0 ? formatDuration(d.service.uptime) : '—'],
    [_('Xray-core'), d.core.installed ? `${d.core.version || _('Installed')}` : statusSpan(false, _('Not installed'))],
    [_('Xray Memory (RSS)'), rssMb],
    [_('Router Free / Total RAM'), memAvailMb],
    [_('Conflicts'), d.service.conflicts && d.service.conflicts.length > 0 ? statusSpan(false, conflictsText) : conflictsText],
    [_('Last Error'), d.service.last_error ? statusSpan(false, d.service.last_error) : _('None')],
  ];

  const dnsRows: Array<[string, string | HTMLElement]> = [
    [
      `${_('Main DNS')}${d.dns.main?.servers ? ` (${d.dns.main.servers})` : ''}`,
      statusSpan(
        Boolean(d.dns.main ? d.dns.main.answered : d.dns.ok),
        d.dns.main
          ? `${d.dns.main.answered ? _('OK') : _('Failed')} — ${d.dns.main.status} (${d.dns.main.ms} ms)`
          : d.dns.ok
            ? d.dns.resolved.join(', ')
            : _('Failed'),
      ),
    ],
    ...(d.dns.bootstrap
      ? [
          [
            `${_('Bootstrap DNS')} (${d.dns.bootstrap.servers})`,
            statusSpan(
              d.dns.bootstrap.answered,
              `${d.dns.bootstrap.answered ? _('OK') : _('Failed')} — ${d.dns.bootstrap.status} (${d.dns.bootstrap.ms} ms)`,
            ),
          ] as [string, string | HTMLElement],
        ]
      : []),
    ...(d.dns.local
      ? [
          [
            _('Local DNS (127.0.0.1)'),
            statusSpan(
              d.dns.local.answered,
              `${d.dns.local.answered ? _('OK') : _('Failed')} — ${d.dns.local.status} (${d.dns.local.ms} ms)`,
            ),
          ] as [string, string | HTMLElement],
        ]
      : []),
  ];

  const trafficRows: Array<[string, string | HTMLElement]> = [
    [
      _('Router Traffic'),
      d.traffic.router?.excluded
        ? _('Excluded (@system)')
        : d.traffic.answered
          ? statusSpan(true, _('Routed via Yuroray'))
          : statusSpan(false, _('Unavailable')),
    ],
    [
      _('FakeIP Check'),
      d.traffic.router?.fakeip ? statusSpan(false, `${_('FakeIP leaked')}: ${d.traffic.exit_ip}`) : _('OK'),
    ],
    [
      _('Current Exit IP'),
      statusSpan(d.traffic.answered, d.traffic.answered ? d.traffic.exit_ip : _('Unavailable')),
    ],
  ];

  const wanIpsText = d.wan_isp.has_wan_ip
    ? `${d.wan_isp.wan_ips.join(', ')}${d.wan_isp.behind_cgnat ? ' (CGNAT)' : d.wan_isp.wan_public ? ' (Public)' : ' (Private)'}`
    : _('No IP assigned');

  const ispStatus = d.wan_isp.isp_internet_ok
    ? statusSpan(
        true,
        d.wan_isp.latency_ms >= 0
          ? `${_('Available')} (${d.wan_isp.latency_ms} ms)`
          : _('Available'),
      )
    : statusSpan(false, d.wan_isp.error || _('Unreachable'));

  const providerRows: Array<[string, string | HTMLElement]> = [
    [_('WAN Interface'), d.wan_isp.wan_interface || _('Not detected')],
    [_('WAN Provider IP'), statusSpan(d.wan_isp.has_wan_ip, wanIpsText)],
    [_('ISP Direct Internet'), ispStatus],
  ];

  host.replaceChildren(
    tableSection(_('Service'), serviceRows),
    tableSection(_('DNS'), dnsRows),
    tableSection(_('Traffic'), trafficRows),
    tableSection(_('Provider Availability'), providerRows),
  );
}

function renderUpdatesCard(root: HTMLElement, u: UpdatesInfo) {
  const box = root.querySelector('#yr-updates-info');
  if (!box) return;

  box.replaceChildren(
    E('table', { class: 'table fkp_diag__table' }, [
      E('tbody', {}, [
        E('tr', { class: 'tr' }, [
          E('td', { class: 'td fkp_diag__key' }, _('Yuroray App')),
          E(
            'td',
            { class: 'td fkp_diag__val' },
            `${u.app.current || 'dev'} → ${u.app.latest || '—'}${u.app.update_available ? ` (${_('Update available')})` : ''}`,
          ),
        ]),
        E('tr', { class: 'tr' }, [
          E('td', { class: 'td fkp_diag__key' }, _('Xray-core')),
          E(
            'td',
            { class: 'td fkp_diag__val' },
            `${u.xray.current || _('Not installed')} → ${u.xray.latest || '—'}${u.xray.arch ? ` [${u.xray.arch}]` : ''}${u.xray.update_available ? ` (${_('Update available')})` : ''}`,
          ),
        ]),
      ]),
    ]),
  );
}

export const styles = `
#cbi-${YURORAY_UCI_PACKAGE}-diagnostic-_mount_node { display: block !important; width: 100% !important; }
#cbi-${YURORAY_UCI_PACKAGE}-diagnostic > h3 { display: none; }
.fkp_diag { display: flex; flex-direction: column; gap: 12px; width: 100%; }
.fkp_diag__toolbar { display: flex; flex-wrap: wrap; gap: 6px; }
.fkp_diag__section { margin-bottom: 6px !important; }
.fkp_diag__section > h3 { margin-bottom: 6px !important; }
.fkp_diag__table { width: 100%; margin: 0 !important; }
.fkp_diag__key { width: 38%; opacity: 0.85; }
.fkp_diag__val { font-weight: 600; }
.fkp_diag__ok { color: var(--success-color-medium, #1a7f37); font-weight: 600; }
.fkp_diag__err { color: var(--error-color-medium, #cf222e); font-weight: 600; }
`;

export function render(): HTMLElement {
  return E('div', { id: 'yr-status-root', class: 'fkp_diag' }, [
    E('div', { class: 'fkp_diag__toolbar' }, [
      E('button', { id: 'yr-btn-start', type: 'button', class: 'btn cbi-button cbi-button-apply' }, _('Start')),
      E('button', { id: 'yr-btn-restart', type: 'button', class: 'btn cbi-button cbi-button-action' }, _('Restart')),
      E('button', { id: 'yr-btn-stop', type: 'button', class: 'btn cbi-button cbi-button-reset' }, _('Stop')),
      E('button', { id: 'yr-btn-autostart', type: 'button', class: 'btn cbi-button cbi-button-neutral' }, _('Disable Autostart')),
      E('button', { id: 'yr-btn-recheck', type: 'button', class: 'btn cbi-button cbi-button-neutral' }, _('Run Diagnostics')),
    ]),
    E('div', { id: 'yr-status-tables' }, [
      E(
        'div',
        { class: 'cbi-section-descr' },
        _('Click "Run Diagnostics" to check service, DNS, traffic, and provider availability'),
      ),
    ]),
    E('div', { class: 'cbi-section fkp_diag__section' }, [
      E('h3', {}, _('Updates (Yuroray & Xray-core)')),
      E('div', { id: 'yr-updates-info', class: 'cbi-section-descr' }, _('Click "Check Updates" to query GitHub releases')),
      E('div', { class: 'fkp_diag__toolbar', style: 'margin-top:8px;' }, [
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
    if (root.dataset.bound === '1') return;
    root.dataset.bound = '1';

    const syncServiceState = async () => {
      const state = await refreshYurorayServiceState();
      if (state) {
        updateAutostartButton(root, state.enabled);
      }
    };

    const loadDiagnostics = async () => {
      const btn = root.querySelector('#yr-btn-recheck');
      const host = root.querySelector('#yr-status-tables');
      btn?.setAttribute('disabled', 'disabled');
      if (host) {
        host.replaceChildren(
          E('div', { class: 'cbi-section-descr' }, _('Running diagnostics...')),
        );
      }
      try {
        const res = await fs.exec('/usr/bin/yuroray', ['diagnostics']);
        if (res.code !== 0 || !res.stdout) throw new Error(res.stderr || _('Diagnostics failed'));
        renderDiagTables(root, JSON.parse(res.stdout) as DiagResult);
        void refreshYurorayServiceState();
      } catch (err) {
        if (host) {
          host.replaceChildren(
            E(
              'div',
              { class: 'cbi-section-descr fkp_diag__err' },
              err instanceof Error ? err.message : _('Diagnostics failed'),
            ),
          );
        }
        showToast(err instanceof Error ? err.message : _('Diagnostics failed'), 'error');
      } finally {
        btn?.removeAttribute('disabled');
      }
    };

    const runServiceCmd = async (cmd: string, label: string, btnId: string) => {
      const btn = root.querySelector(`#${btnId}`);
      btn?.setAttribute('disabled', 'disabled');
      try {
        const res = await fs.exec('/usr/bin/yuroray', [cmd]);
        if (res.code !== 0) throw new Error(res.stderr || _('Command failed'));
        showToast(label, 'success');
        await syncServiceState();
      } catch (err) {
        showToast(err instanceof Error ? err.message : _('Command failed'), 'error');
        await syncServiceState();
      } finally {
        btn?.removeAttribute('disabled');
      }
    };

    const toggleAutostart = async () => {
      const btn = root.querySelector('#yr-btn-autostart');
      btn?.setAttribute('disabled', 'disabled');
      const cmd = currentAutostart ? 'disable' : 'enable';
      try {
        const res = await fs.exec('/usr/bin/yuroray', [cmd]);
        if (res.code !== 0) throw new Error(res.stderr || _('Command failed'));
        const parsed = res.stdout ? (JSON.parse(res.stdout) as { enabled?: boolean }) : {};
        const nextEnabled = typeof parsed.enabled === 'boolean' ? parsed.enabled : !currentAutostart;
        updateAutostartButton(root, nextEnabled);
        showToast(nextEnabled ? _('Autostart enabled') : _('Autostart disabled'), 'success');
        await syncServiceState();
      } catch (err) {
        showToast(err instanceof Error ? err.message : _('Command failed'), 'error');
      } finally {
        btn?.removeAttribute('disabled');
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
        await syncServiceState();
      } catch (err) {
        showToast(err instanceof Error ? err.message : _('Update failed'), 'error');
      } finally {
        btn?.removeAttribute('disabled');
      }
    };

    root.querySelector('#yr-btn-start')?.addEventListener('click', () => runServiceCmd('start', _('Yuroray started'), 'yr-btn-start'));
    root.querySelector('#yr-btn-restart')?.addEventListener('click', () => runServiceCmd('restart', _('Yuroray restarted'), 'yr-btn-restart'));
    root.querySelector('#yr-btn-stop')?.addEventListener('click', () => runServiceCmd('stop', _('Yuroray stopped'), 'yr-btn-stop'));
    root.querySelector('#yr-btn-autostart')?.addEventListener('click', () => toggleAutostart());
    root.querySelector('#yr-btn-recheck')?.addEventListener('click', () => loadDiagnostics());
    root.querySelector('#yr-btn-check-upd')?.addEventListener('click', () => checkUpdates());
    root.querySelector('#yr-btn-upd-xray')?.addEventListener('click', () =>
      runUpdate('update_xray', 'yr-btn-upd-xray', _('Xray-core updated')),
    );
    root.querySelector('#yr-btn-upd-app')?.addEventListener('click', () =>
      runUpdate('update_app', 'yr-btn-upd-app', _('Yuroray updated')),
    );

    void syncServiceState();
  });
}

export const DiagnosticTab = {
  render,
  initController,
  styles,
};
