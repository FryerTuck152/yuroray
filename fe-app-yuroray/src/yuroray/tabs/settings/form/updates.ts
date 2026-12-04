import {
  DEFAULT_LATENCY_TEST_URL,
  YURORAY_UCI_PACKAGE,
  LATENCY_TEST_URL_OPTIONS,
} from '../../../../constants';
import { validateRequiredSingBoxDuration } from '../../../../validators/validateSingBoxDuration';
import { wholeNumberField } from '../../../../validators/fields';
import { required } from '../../../cbi/required';
import {
  configureDownloadSectionOption,
  configureDownloadViaProxyFlag,
} from '../sectionChoices';
import { validateUrlField } from '../../../../validators/validateUrl';

export function addUpdateOptions(section: CBISection) {
  let o = section.option(
    form.Flag,
    'list_update_enabled',
    _('Rule set auto update'),
    _('Update remote lists and rule sets on a schedule'),
  );
  o.default = '1';
  o.rmempty = false;

  o = section.option(form.Value, 'update_interval', _('List update interval'));
  o.depends('list_update_enabled', '1');
  o.retain = true;
  o.placeholder = '1d';
  o.default = '1d';
  o.cfgvalue = function (section_id: string) {
    return uci.get(YURORAY_UCI_PACKAGE, section_id, 'update_interval') || '1d';
  };
  o.write = function (section_id: string, value: string) {
    const normalized = value ? `${value}`.trim() : '';
    uci.set(
      YURORAY_UCI_PACKAGE,
      section_id,
      'update_interval',
      normalized.length ? normalized : '1d',
    );
  };
  o.validate = function (_section_id: string, value: string) {
    return validateRequiredSingBoxDuration(value);
  };

  o = section.option(
    form.Value,
    'latency_test_url',
    _('Latency test URL'),
    _('URL used by Xray Observatory to probe section servers'),
  );
  LATENCY_TEST_URL_OPTIONS.forEach((value: string) => o.value(value));
  o.default =
    DEFAULT_LATENCY_TEST_URL || 'https://www.gstatic.com/generate_204';
  o.validate = function (_section_id: string, value: string) {
    return validateUrlField(value);
  };

  o = section.option(
    form.Value,
    'high_latency_threshold',
    _('High latency threshold (ms)'),
    _('Ping values higher than this threshold and timeouts are highlighted in red on the Dashboard'),
  );
  o.default = '100';
  o.placeholder = '100';
  o.datatype = 'uinteger';
  o.rmempty = false;
  o.validate = required(wholeNumberField(1));

  o = section.option(
    form.Flag,
    'download_lists_via_proxy',
    _('Download lists through a section'),
    _('Download remote lists through the selected section'),
  );
  configureDownloadViaProxyFlag(o, 'download_lists_via_proxy_section');

  o = section.option(
    form.ListValue,
    'download_lists_via_proxy_section',
    _('Download lists through'),
  );
  o.depends('download_lists_via_proxy', '1');
  o.retain = true;
  configureDownloadSectionOption(o, 'download_lists_via_proxy_section');
}
