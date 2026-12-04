// The dashboard's latency colours: green when <= threshold, red when > threshold or timeout.
export function latencyClassName(
  latency: number | null | undefined,
  highThreshold = 100,
) {
  if (latency === null || latency === undefined || latency === 0) {
    return 'fkp_dashboard-page__outbound-grid__item__latency--empty';
  }

  if (latency < 0 || latency > highThreshold) {
    return 'fkp_dashboard-page__outbound-grid__item__latency--red';
  }

  return 'fkp_dashboard-page__outbound-grid__item__latency--green';
}
