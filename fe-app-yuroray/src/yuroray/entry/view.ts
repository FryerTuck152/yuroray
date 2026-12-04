import { YURORAY_LUCI_APP_VERSION, YURORAY_UCI_PACKAGE } from '../../constants';
import { injectGlobalStyles } from '../../helpers/injectGlobalStyles';
import { coreService } from '../services/core.service';
import { loadCoreFeatures } from '../services/coreFeatures.service';
import { DashboardTab } from '../tabs/dashboard';
import { DiagnosticTab } from '../tabs/diagnostic';
import { LogsTab } from '../tabs/logs';
import { MonitoringTab } from '../tabs/monitoring';
import { mountTabOption } from '../tabs/mountTab';
import {
  configureSectionSection,
  createSectionContent,
} from '../tabs/sections';
import { createSettingsContent } from '../tabs/settings';
import { configureGridSection } from './gridSection';
import { createPageStatus } from './pageStatus';
import { pageTitle } from './pageTitle';

function addMountedTab(
  map: CBIMap,
  type: string,
  title: string,
  tab: { render: () => HTMLElement; initController: () => unknown },
) {
  const section = map.section(form.TypedSection, type, title);
  section.anonymous = true;
  section.addremove = false;
  section.cfgsections = function () {
    return [type];
  };
  mountTabOption(section, type, tab);
}

export const YurorayView = {
  load() {
    return loadCoreFeatures().catch((error) => {
      console.warn('[CORE_FEATURES]', error);
    });
  },

  async render() {
    injectGlobalStyles();

    const yurorayMap = new form.Map(
      YURORAY_UCI_PACKAGE,
      pageTitle(YURORAY_LUCI_APP_VERSION, createPageStatus()),
    );
    yurorayMap.tabbed = true;

    const rulesSection = yurorayMap.section(
      form.GridSection,
      'section',
      _('Sections'),
      _('Routing rules are checked from top to bottom'),
    );
    configureGridSection(
      rulesSection,
      'section',
      _('Section'),
      _('Add a section'),
    );
    const renderRuleContents = rulesSection.renderContents;
    rulesSection.renderContents = function (...args: unknown[]) {
      const node = renderRuleContents.apply(this, args) as HTMLElement;
      const placeholder = node.querySelector?.('.placeholder em');
      if (placeholder) {
        placeholder.textContent = _('Add a section to configure routing');
      }
      return node;
    };
    configureSectionSection(rulesSection);
    createSectionContent(rulesSection);

    const settingsSection = yurorayMap.section(
      form.TypedSection,
      'settings',
      _('Settings'),
    );
    settingsSection.anonymous = true;
    settingsSection.addremove = false;
    settingsSection.cfgsections = function () {
      return ['settings'];
    };
    createSettingsContent(settingsSection);

    // VPN server and Components tabs intentionally removed.
    // App & Xray-core updates are integrated into Status.
    addMountedTab(yurorayMap, 'diagnostic', _('Status'), DiagnosticTab);
    addMountedTab(yurorayMap, 'dashboard', _('Dashboard'), DashboardTab);
    addMountedTab(yurorayMap, 'monitoring', _('Monitoring'), MonitoringTab);
    addMountedTab(yurorayMap, 'logs', _('Logs'), LogsTab);

    const rendered = await yurorayMap.render();
    coreService();

    return rendered;
  },

  async handleSaveApply(
    this: { super: (name: string, args: unknown[]) => Promise<unknown> },
    ev: Event,
    mode: string,
  ) {
    await this.super('handleSaveApply', [ev, mode]);
    try {
      await fs.exec('/usr/bin/yuroray', ['restart']);
    } catch {
      // Ignore if restart fails
    }
  },
};
