import { describe, expect, it } from 'vitest';

import {
  DOMAIN_LIST_INCLUDES,
  DOMAIN_LIST_OPTIONS,
} from '../../../../constants';
import { builtinListRefusal } from '../ruleSets';

describe('tachyon-lists built-in list options', () => {
  it('offers all 155 tachyon-lists categories', () => {
    const offered = Object.keys(DOMAIN_LIST_OPTIONS);
    expect(offered.length).toBe(155);
    expect(offered).toContain('russia_inside');
    expect(offered).toContain('openai');
    expect(offered).toContain('geoip_cn');
  });

  it('allows any combination when no includes map is active', () => {
    expect(builtinListRefusal(['russia_inside'], 'youtube')).toBeNull();
    expect(builtinListRefusal(['youtube'], 'ai_all')).toBeNull();
  });

  it('names only lists the page offers', () => {
    const offered = Object.keys(DOMAIN_LIST_OPTIONS);
    Object.entries(DOMAIN_LIST_INCLUDES).forEach(([list, held]) => {
      expect(offered).toContain(list);
      held.forEach((value) => expect(offered).toContain(value));
    });
  });
});
