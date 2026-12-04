import { callUbus } from '../../helpers/callUbus';
import { isDocumentVisible } from '../../helpers/isDocumentVisible';
import { TabServiceInstance } from './tab.service';
import { store } from './store.service';
import { logger } from './logger.service';

const STATE_POLL_INTERVAL_MS = 10000;
let statePollTimer: ReturnType<typeof setInterval> | null = null;

interface UbusStateReply {
  version?: string;
  enabled?: boolean;
  service?: {
    running?: boolean;
  };
}

export async function refreshYurorayServiceState(): Promise<{
  running: boolean;
  enabled: boolean;
} | null> {
  const res = await callUbus<UbusStateReply>({
    object: 'yuroray',
    method: 'state',
    timeoutMs: 3000,
  });
  if (res.success && res.data) {
    const running = Boolean(res.data.service?.running);
    const enabled = Boolean(res.data.enabled);
    store.set({
      serviceState: {
        loading: false,
        failed: false,
        data: {
          singbox: running ? 1 : 0,
          yurorayRunning: running ? 1 : 0,
          yurorayEnabled: enabled ? 1 : 0,
          yurorayBusy: null,
        },
      },
    });
    return { running, enabled };
  }

  try {
    const cliRes = await fs.exec('/usr/bin/yuroray', ['check_service']);
    if (cliRes.code === 0 && cliRes.stdout) {
      const parsed = JSON.parse(cliRes.stdout) as {
        running?: boolean;
        enabled?: boolean;
      };
      const running = Boolean(parsed.running);
      const enabled = Boolean(parsed.enabled);
      store.set({
        serviceState: {
          loading: false,
          failed: false,
          data: {
            singbox: running ? 1 : 0,
            yurorayRunning: running ? 1 : 0,
            yurorayEnabled: enabled ? 1 : 0,
            yurorayBusy: null,
          },
        },
      });
      return { running, enabled };
    }
  } catch (error) {
    logger.error('[CORE]', 'CLI state fallback failed', error);
  }

  return null;
}

export function coreService() {
  TabServiceInstance.onChange((activeId, tabs) => {
    logger.info('[TAB]', activeId);
    store.set({
      tabService: {
        current: activeId || '',
        all: tabs.map((tab) => tab.id),
      },
    });
  });

  void refreshYurorayServiceState();

  if (statePollTimer) {
    clearInterval(statePollTimer);
  }
  statePollTimer = setInterval(() => {
    if (isDocumentVisible()) {
      void refreshYurorayServiceState();
    }
  }, STATE_POLL_INTERVAL_MS);
}
