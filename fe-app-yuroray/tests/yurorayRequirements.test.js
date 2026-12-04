import { describe, expect, it } from 'vitest';
import fs from 'node:fs';
import path from 'node:path';
import { styles as dashboardStyles } from '../src/yuroray/tabs/dashboard';
import { styles as statusStyles } from '../src/yuroray/tabs/diagnostic';

describe('Yuroray requirements verification', () => {
  it('Dashboard uses single-column vertical layout (в столбик) without multi-column node grids', () => {
    expect(dashboardStyles).toContain('.yr_dash__node-column');
    expect(dashboardStyles).toContain('flex-direction: column');
    expect(dashboardStyles).not.toContain('--dashboard-grid-columns: 4');
  });

  it('Status tab mounts under yuroray diagnostic section', () => {
    expect(statusStyles).toContain('#cbi-yuroray-diagnostic');
  });

  it('Settings traffic form has SOCKS5 on port 8080 disabled by default, no HTTP/HTTPS proxy, and no YACD', () => {
    const trafficSrc = fs.readFileSync(
      path.resolve(__dirname, '../src/yuroray/tabs/settings/form/traffic.ts'),
      'utf8',
    );
    expect(trafficSrc).toContain("'enable_socks_proxy'");
    expect(trafficSrc).toContain("o.default = '0'");
    expect(trafficSrc).toContain("o.default = '8080'");
    expect(trafficSrc).not.toContain('enable_yacd');
    expect(trafficSrc).not.toContain('yacd_secret_key');
    expect(trafficSrc).not.toContain('http_proxy');
  });

  it('Settings subscription headers are empty by default and provide Auto button', () => {
    const subSrc = fs.readFileSync(
      path.resolve(__dirname, '../src/yuroray/tabs/settings/form/subscriptions.ts'),
      'utf8',
    );
    expect(subSrc).toContain("'sub_hwid'");
    expect(subSrc).toContain("'sub_device_os'");
    expect(subSrc).toContain("'sub_ver_os'");
    expect(subSrc).toContain("'sub_device_model'");
    expect(subSrc).toContain("'sub_user_agent'");
    expect(subSrc).toContain("o.default = ''");
    expect(subSrc).toContain('auto_subscription_headers');
    expect(subSrc).toContain("_('Auto')");
  });

  it('Entry view removes VPN server and Components tabs', () => {
    const viewSrc = fs.readFileSync(
      path.resolve(__dirname, '../src/yuroray/entry/view.ts'),
      'utf8',
    );
    expect(viewSrc).not.toContain('tabs/servers');
    expect(viewSrc).not.toContain('tabs/components');
    expect(viewSrc).toContain('DashboardTab');
    expect(viewSrc).toContain('DiagnosticTab');
    expect(viewSrc).toContain('MonitoringTab');
    expect(viewSrc).toContain('LogsTab');
  });
});
