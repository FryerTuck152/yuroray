import { describe, expect, it } from 'vitest';
import { latencyClassName } from '../latencyClassName';

describe('latencyClassName', () => {
  it('marks untested / zero latency as empty', () => {
    expect(latencyClassName(null)).toBe(
      'fkp_dashboard-page__outbound-grid__item__latency--empty',
    );
    expect(latencyClassName(0)).toBe(
      'fkp_dashboard-page__outbound-grid__item__latency--empty',
    );
  });

  it('marks latency <= threshold (default 100ms) as green', () => {
    expect(latencyClassName(1)).toBe(
      'fkp_dashboard-page__outbound-grid__item__latency--green',
    );
    expect(latencyClassName(100)).toBe(
      'fkp_dashboard-page__outbound-grid__item__latency--green',
    );
    expect(latencyClassName(150, 200)).toBe(
      'fkp_dashboard-page__outbound-grid__item__latency--green',
    );
  });

  it('marks latency > threshold and timeouts (< 0) as red', () => {
    expect(latencyClassName(101)).toBe(
      'fkp_dashboard-page__outbound-grid__item__latency--red',
    );
    expect(latencyClassName(201, 200)).toBe(
      'fkp_dashboard-page__outbound-grid__item__latency--red',
    );
    expect(latencyClassName(-1)).toBe(
      'fkp_dashboard-page__outbound-grid__item__latency--red',
    );
  });
});
