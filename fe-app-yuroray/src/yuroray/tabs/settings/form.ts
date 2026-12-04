import { addDnsOptions } from './form/dns';
import { addNetworkOptions } from './form/network';
import { addServiceOptions } from './form/service';
import { addSubscriptionHeaderOptions } from './form/subscriptions';
import { addTrafficOptions } from './form/traffic';
import { addUpdateOptions } from './form/updates';

export function createSettingsContent(section: CBISection) {
  addDnsOptions(section);
  addNetworkOptions(section);
  addTrafficOptions(section);
  addSubscriptionHeaderOptions(section);
  addUpdateOptions(section);
  addServiceOptions(section);
}
