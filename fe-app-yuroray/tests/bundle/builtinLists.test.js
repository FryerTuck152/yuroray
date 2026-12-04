import { beforeEach, describe, expect, it } from 'vitest';

import { createHarness } from '../lib/luciForm.js';

let harness;

beforeEach(() => {
  harness = createHarness();
});

async function builtinListsOption() {
  harness.uci.add('yuroray', 'section', 'section_probe');
  Object.assign(harness.store.get('section_probe'), {
    action: 'connection',
    enabled: '1',
    label: 'Probe',
    community_lists: ['russia_inside'],
  });
  const map = new harness.form.Map('yuroray');
  const grid = map.section(harness.form.GridSection, 'section');
  harness.bundle.createSectionContent(grid);
  grid.cfgsections = () => ['section_probe'];
  await grid.load();
  return grid.children.find((child) => child.option === 'community_lists');
}

describe('the built-in lists field', () => {
  it('offers all tachyon-lists categories in order', async () => {
    const option = await builtinListsOption();

    expect(option.keylist.slice(0, 5)).toEqual([
      'russia_inside',
      'geoblock',
      'block',
      'ru_blocked',
      'ru_blocked_all',
    ]);
    expect(option.keylist.at(-1)).toBe('geoip_cn');
    expect(option.keylist.length).toBe(155);
    expect(option.vallist.slice(0, 3)).toEqual([
      'Россия (внутри)',
      'Геоблок',
      'Базовый региональный список (block)',
    ]);
  });
});
