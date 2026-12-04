'use strict';
'require baseclass';
'require dom';
'require form';
'require fs';
'require network';
'require rpc';
'require tools.widgets as widgets';
'require uci';
'require ui';

import './helpers/structuredClonePolyfill';

// view/yuroray/yuroray.js hands this to view.extend().
export { YurorayView } from './yuroray/entry';

export {
  configureSectionSection,
  createSectionContent,
} from './yuroray/tabs/sections';
export { createSettingsContent } from './yuroray/tabs/settings';
export { setCoreFeatures } from './yuroray/services/coreFeatures.service';
