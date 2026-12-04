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

export async function refreshYurorayServiceState() {
  const res = await callUbus<UbusStateReply>({
    object: 'yuroray',
    method: 'state',
    timeoutMs: 3000,
  });
  if (res.success && res.data) {
    const running = res.data.service?.running ? 1 : 0;
    const enabled = res.data.enabled ? 1 : 0;
    store.set({
      serviceState: {
        loading: false,
        failed: false,
        data: {
          singbox: running,
          forkopRunning: running,
          forkopEnabled: enabled,
          forkopBusy: null,
        },
      },
    });
  }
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
