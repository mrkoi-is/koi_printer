part of 'koi_native_commands.dart';

// Zebra ZPL II / SGD Programming Guide, 2026 revision A.
// Entries are ordered by definition page in the public command index.
const _SgdOperation _set = _SgdOperation.setvar;
const _SgdOperation _invoke = _SgdOperation.invoke;

const _zebraSgdWritableSettings = [
  // Guide page 613.
  _SgdMutation(_invoke, 'alerts.add', null, rule: _SgdRule.alert),
  _SgdMutation(_set, 'alerts.add', null, rule: _SgdRule.alert),
  // Guide page 616.
  _SgdMutation(_set, 'alerts.configured', null, rule: _SgdRule.alertList),
  // Guide page 618.
  _SgdMutation(
    _invoke,
    'alerts.http.authentication.add',
    null,
    rule: _SgdRule.optionalAuthentication,
  ),
  _SgdMutation(
    _set,
    'alerts.http.authentication.add',
    null,
    rule: _SgdRule.optionalAuthentication,
  ),
  // Guide page 621.
  _SgdMutation(
    _invoke,
    'alerts.http.authentication.remove',
    null,
    rule: _SgdRule.serverName,
  ),
  _SgdMutation(
    _set,
    'alerts.http.authentication.remove',
    null,
    rule: _SgdRule.serverName,
  ),
  // Guide page 622.
  _SgdMutation(
    _invoke,
    'alerts.http.logging.clear',
    KoiNativeArgument._text('设置值', '', _sgdQuoted, null),
  ),
  _SgdMutation(
    _set,
    'alerts.http.logging.clear',
    KoiNativeArgument._text('设置值', '', _sgdQuoted, null),
    allowTrailingExample: true,
  ),
  // Guide page 624.
  _SgdMutation(
    _invoke,
    'alerts.http.logging.max_entries',
    KoiNativeArgument._integer('设置值', 0, 10000, '0', _sgdQuoted),
  ),
  // Guide page 626.
  _SgdMutation(_invoke, 'alerts.http.proxy', null, rule: _SgdRule.proxyHttp),
  _SgdMutation(_set, 'alerts.http.proxy', null, rule: _SgdRule.proxyHttp),
  // Guide page 628.
  _SgdMutation(
    _set,
    'alerts.send_current_status_alerts',
    null,
    rule: _SgdRule.alertStatus,
  ),
  // Guide page 629.
  _SgdMutation(
    _invoke,
    'alerts.tracked_settings.clear_log',
    KoiNativeArgument._text('设置值', '', _sgdQuoted, null),
  ),
  _SgdMutation(
    _set,
    'alerts.tracked_settings.clear_log',
    KoiNativeArgument._text('设置值', '', _sgdQuoted, null),
  ),
  // Guide page 630.
  _SgdMutation(
    _invoke,
    'alerts.tracked_settings.log_tracked',
    null,
    rule: _SgdRule.variableList,
  ),
  _SgdMutation(
    _set,
    'alerts.tracked_settings.log_tracked',
    null,
    rule: _SgdRule.variableList,
  ),
  // Guide page 631.
  _SgdMutation(
    _set,
    'alerts.tracked_settings.max_log_entries',
    KoiNativeArgument._integer('设置值', 0, 10000, '100', _sgdQuoted),
  ),
  // Guide page 633.
  _SgdMutation(
    _set,
    'alerts.tracked_sgds.max_log_entries',
    KoiNativeArgument._integer('设置值', 0, 10000, '100', _sgdQuoted),
  ),
  // Guide page 635.
  _SgdMutation(
    _set,
    'apl.enable',
    KoiNativeArgument._choice(
      '设置值',
      [
        'none',
        'apl-d',
        'apl-i',
        'apl-e',
        'apl-l',
        'apl-m',
        'apl-mi',
        'apl-o',
        'apl-t',
        'pdf',
      ],
      'none',
      _sgdQuoted,
    ),
  ),
  // Guide page 637.
  _SgdMutation(_set, 'apl.settings', null, rule: _SgdRule.aplFlags),
  // Guide page 649.
  _SgdMutation(
    _set,
    'capture.channel1.delimiter',
    null,
    rule: _SgdRule.captureDelimiter,
  ),
  // Guide page 650.
  _SgdMutation(
    _set,
    'capture.channel1.max_length',
    KoiNativeArgument._integer('设置值', 1, 3000, '1000', _sgdQuoted),
  ),
  // Guide page 651.
  _SgdMutation(
    _set,
    'capture.channel1.port',
    KoiNativeArgument._choice(
      '设置值',
      ['off', 'serial', 'usb', 'bt'],
      'off',
      _sgdQuoted,
    ),
  ),
  // Guide page 654.
  _SgdMutation(
    _set,
    'comm.baud',
    KoiNativeArgument._choice(
      '设置值',
      ['9600', '19200', '38400', '57600', '115200'],
      '19200',
      _sgdQuoted,
    ),
  ),
  // Guide page 655.
  _SgdMutation(
    _set,
    'comm.halt',
    KoiNativeArgument._choice('设置值', ['yes', 'no'], 'yes', _sgdQuoted),
  ),
  // Guide page 656.
  _SgdMutation(
    _set,
    'comm.mode',
    KoiNativeArgument._choice(
      '设置值',
      ['rs232', 'rs422_rs485', 'rs485_multidrop'],
      'rs232',
      _sgdQuoted,
    ),
  ),
  // Guide page 657.
  _SgdMutation(
    _set,
    'comm.parity',
    KoiNativeArgument._choice('设置值', ['N', 'E', 'O'], 'N', _sgdQuoted),
  ),
  // Guide page 658.
  _SgdMutation(
    _set,
    'comm.pnp_option',
    KoiNativeArgument._choice('设置值', ['off', 'on'], 'off', _sgdQuoted),
  ),
  // Guide page 659.
  _SgdMutation(
    _set,
    'comm.stop_bits',
    KoiNativeArgument._choice('设置值', ['1', '2'], '1', _sgdQuoted),
  ),
  // Guide page 660.
  _SgdMutation(
    _set,
    'comm.type',
    KoiNativeArgument._choice(
      '设置值',
      ['auto', 'dte', 'dce'],
      'auto',
      _sgdQuoted,
    ),
  ),
  // Guide page 661.
  _SgdMutation(
    _set,
    'cradle.comm.baud',
    KoiNativeArgument._choice(
      '设置值',
      [
        '300',
        '1200',
        '2400',
        '4800',
        '9600',
        '19200',
        '38400',
        '57600',
        '115200',
        '230400',
        '460800',
        '921600',
      ],
      '115200',
      _sgdQuoted,
    ),
  ),
  // Guide page 662.
  _SgdMutation(
    _set,
    'cradle.comm.handshake',
    KoiNativeArgument._choice(
      '设置值',
      ['rts/cts', 'xon/xoff', 'none'],
      'rts/cts',
      _sgdQuoted,
    ),
  ),
  // Guide page 663.
  _SgdMutation(
    _set,
    'cutter.clean_cutter',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 665.
  _SgdMutation(
    _set,
    'cutter.clean_reminder_threshold',
    KoiNativeArgument._integer('设置值', 0, 4294967295, '100000', _sgdQuoted),
  ),
  // Guide page 667.
  _SgdMutation(
    _set,
    'device.allow_firmware_downloads',
    KoiNativeArgument._choice('设置值', ['yes', 'no'], 'yes', _sgdQuoted),
  ),
  // Guide page 668.
  _SgdMutation(
    _set,
    'device.applicator.voltage',
    KoiNativeArgument._choice('设置值', ['0', '5', '24'], '0', _sgdQuoted),
  ),
  // Guide page 669.
  _SgdMutation(
    _set,
    'device.applicator.data_ready',
    KoiNativeArgument._choice('设置值', ['high', 'low'], 'high', _sgdQuoted),
  ),
  // Guide page 670.
  _SgdMutation(
    _set,
    'device.applicator.data_ready_activation',
    KoiNativeArgument._choice('设置值', ['print', 'format'], 'format', _sgdQuoted),
  ),
  // Guide page 673.
  _SgdMutation(
    _set,
    'device.applicator.feed',
    KoiNativeArgument._choice('设置值', ['high', 'low'], 'low', _sgdQuoted),
  ),
  // Guide page 674.
  _SgdMutation(
    _set,
    'device.applicator.media_out',
    KoiNativeArgument._choice('设置值', ['high', 'low'], 'low', _sgdQuoted),
  ),
  // Guide page 675.
  _SgdMutation(
    _set,
    'device.applicator.pause',
    KoiNativeArgument._choice('设置值', ['high', 'low'], 'low', _sgdQuoted),
  ),
  // Guide page 676.
  _SgdMutation(
    _set,
    'device.applicator.reprint',
    KoiNativeArgument._choice('设置值', ['high', 'low'], 'low', _sgdQuoted),
  ),
  // Guide page 677.
  _SgdMutation(
    _set,
    'device.applicator.rfid_void',
    KoiNativeArgument._choice('设置值', ['high', 'low'], 'low', _sgdQuoted),
  ),
  // Guide page 678.
  _SgdMutation(
    _set,
    'device.applicator.ribbon_low',
    KoiNativeArgument._choice('设置值', ['high', 'low'], 'high', _sgdQuoted),
  ),
  // Guide page 679.
  _SgdMutation(
    _set,
    'device.applicator.ribbon_out',
    KoiNativeArgument._choice('设置值', ['high', 'low'], 'low', _sgdQuoted),
  ),
  // Guide page 680.
  _SgdMutation(
    _set,
    'device.applicator.service_required',
    KoiNativeArgument._choice('设置值', ['high', 'low'], 'low', _sgdQuoted),
  ),
  // Guide page 681.
  _SgdMutation(
    _set,
    'device.applicator.start_print',
    KoiNativeArgument._choice('设置值', ['high', 'low'], 'low', _sgdQuoted),
  ),
  // Guide page 682.
  _SgdMutation(
    _set,
    'device.applicator.start_print_mode',
    KoiNativeArgument._choice('设置值', ['level', 'pulse'], 'pulse', _sgdQuoted),
  ),
  // Guide page 684.
  _SgdMutation(
    _set,
    'device.command_override.active',
    KoiNativeArgument._choice('设置值', ['yes', 'no'], 'yes', _sgdQuoted),
  ),
  // Guide page 686.
  _SgdMutation.fixed(_set, 'device.command_override.clear', ''),
  // Guide page 688.
  _SgdMutation(
    _set,
    'device.company_contact',
    KoiNativeArgument._text('设置值', '', _sgdQuoted, 128),
  ),
  // Guide page 690.
  _SgdMutation(
    _set,
    'device.cpcl_synchronous_mode',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'off', _sgdQuoted),
  ),
  // Guide page 692.
  _SgdMutation(
    _set,
    'device.download_connection_timeout',
    KoiNativeArgument._integer('设置值', 0, 65535, '0', _sgdQuoted),
  ),
  // Guide page 693.
  _SgdMutation(
    _set,
    'device.download_interactive_mode',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 694.
  _SgdMutation(
    _set,
    'device.epl_legacy_mode',
    KoiNativeArgument._choice(
      '设置值',
      ['off', 'registration', 'print_orientation', 'print orientation', 'all'],
      'off',
      _sgdQuoted,
    ),
  ),
  // Guide page 706.
  _SgdMutation(
    _set,
    'device.friendly_name',
    KoiNativeArgument._text('设置值', '', _sgdQuoted, 63),
  ),
  // Guide page 707.
  _SgdMutation(
    _set,
    'device.frontpanel.feedenabled',
    KoiNativeArgument._choice('设置值', ['yes', 'no'], 'yes', _sgdQuoted),
  ),
  // Guide page 720.
  _SgdMutation(
    _set,
    'device.internal_wired_setting_location',
    KoiNativeArgument._choice(
      '设置值',
      ['network card', 'printer'],
      'network card',
      _sgdQuoted,
    ),
  ),
  // Guide page 723.
  _SgdMutation(
    _set,
    'device.languages',
    KoiNativeArgument._choice(
      '设置值',
      [
        'epl',
        'epl_zpl',
        'zpl',
        'hybrid_xml_zpl',
        'apl-d',
        'apl-t',
        'apl-e',
        'apl-o',
        'apl-i',
      ],
      'epl_zpl',
      _sgdQuoted,
    ),
  ),
  // Guide page 724.
  _SgdMutation(
    _set,
    'device.light.cover_open_brightness',
    KoiNativeArgument._choice(
      '设置值',
      ['high', 'medium', 'low', 'off'],
      'high',
      _sgdQuoted,
    ),
  ),
  // Guide page 725.
  _SgdMutation(
    _set,
    'device.light.head_open_brightness',
    KoiNativeArgument._choice(
      '设置值',
      ['high', 'medium', 'low', 'off'],
      'high',
      _sgdQuoted,
    ),
  ),
  // Guide page 726.
  _SgdMutation(
    _set,
    'device.light.ribbon_path_brightness',
    KoiNativeArgument._choice(
      '设置值',
      ['off', 'low', 'medium', 'high'],
      'high',
      _sgdQuoted,
    ),
  ),
  // Guide page 727.
  _SgdMutation(
    _set,
    'device.light.media_path_brightness',
    KoiNativeArgument._choice(
      '设置值',
      ['off', 'low', 'medium', 'high'],
      'high',
      _sgdQuoted,
    ),
  ),
  // Guide page 729.
  _SgdMutation(
    _set,
    'device.location',
    KoiNativeArgument._text('设置值', '', _sgdQuoted, 128),
  ),
  // Guide page 736.
  _SgdMutation(
    _set,
    'device.orientation',
    KoiNativeArgument._choice('设置值', ['0', '1'], '0', _sgdQuoted),
  ),
  // Guide page 737.
  _SgdMutation.fixed(_invoke, 'device.pause', ''),
  _SgdMutation.fixed(_set, 'device.pause', ''),
  // Guide page 738.
  _SgdMutation(
    _set,
    'device.pnp_option',
    KoiNativeArgument._choice('设置值', ['epl', 'zpl'], 'zpl', _sgdQuoted),
  ),
  // Guide page 744.
  _SgdMutation.fixed(_invoke, 'device.print_2key', null),
  _SgdMutation.fixed(_set, 'device.print_2key', ''),
  // Guide page 745.
  _SgdMutation(
    _set,
    'device.print_reprogram_2key',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'off', _sgdQuoted),
  ),
  // Guide page 750.
  _SgdMutation(
    _set,
    'device.prompted_network_reset',
    KoiNativeArgument._choice('设置值', ['yes', 'no'], 'yes', _sgdQuoted),
  ),
  // Guide page 751.
  _SgdMutation(
    _set,
    'device.prompted_default_network',
    KoiNativeArgument._choice('设置值', ['Y', 'N'], 'Y', _sgdQuoted),
  ),
  // Guide page 752.
  _SgdMutation(
    _set,
    'device.prompted_reset',
    KoiNativeArgument._choice('设置值', ['Y', 'N'], 'Y', _sgdQuoted),
  ),
  // Guide page 755.
  _SgdMutation.fixed(_set, 'device.reset', ''),
  // Guide page 756.
  _SgdMutation(
    _set,
    'device.reset_button_enable',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 757.
  _SgdMutation(
    _invoke,
    'device.restore_defaults',
    KoiNativeArgument._choice(
      '设置值',
      ['ip', 'wlan', 'internal_wired'],
      'ip',
      _sgdQuoted,
    ),
  ),
  _SgdMutation(
    _set,
    'device.restore_defaults',
    KoiNativeArgument._choice(
      '设置值',
      ['ip', 'wlan', 'internal_wired', 'device.download_interactive_mode'],
      'ip',
      _sgdQuoted,
    ),
  ),
  // Guide page 759.
  _SgdMutation(
    _set,
    'device.save_2key',
    KoiNativeArgument._choice('设置值', ['on', 'off', 'now'], 'on', _sgdQuoted),
  ),
  // Guide page 761.
  _SgdMutation(
    _set,
    'device.sensor_profile_select',
    KoiNativeArgument._choice('设置值', ['rear', 'front'], 'rear', _sgdQuoted),
  ),
  // Guide page 762.
  _SgdMutation(
    _set,
    'device.sensor_select',
    KoiNativeArgument._choice(
      '设置值',
      ['reflective', 'transmissive'],
      'reflective',
      _sgdQuoted,
    ),
  ),
  // Guide page 779.
  _SgdMutation(
    _set,
    'device.set_clock_to_build_date',
    KoiNativeArgument._choice(
      '设置值',
      ['enabled', 'disabled'],
      'enabled',
      _sgdQuoted,
    ),
  ),
  // Guide page 783.
  _SgdMutation.fixed(_invoke, 'device.syslog.clear_log', ''),
  _SgdMutation.fixed(_set, 'device.syslog.clear_log', ''),
  // Guide page 786.
  _SgdMutation(
    _set,
    'device.syslog.enable',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'off', _sgdQuoted),
  ),
  // Guide page 788.
  _SgdMutation(
    _set,
    'device.syslog.log_max_file_size',
    KoiNativeArgument._integer('设置值', 10000, 400000, '10000', _sgdQuoted),
  ),
  // Guide page 789.
  _SgdMutation(
    _set,
    'device.syslog.save_local_file',
    KoiNativeArgument._choice('设置值', ['yes', 'no'], 'no', _sgdQuoted),
  ),
  // Guide page 793.
  _SgdMutation(_set, 'device.user_p1', null, rule: _SgdRule.alphanumeric20),
  // Guide page 794.
  _SgdMutation(_set, 'device.user_p2', null, rule: _SgdRule.alphanumeric20),
  // Guide page 801.
  _SgdMutation(
    _set,
    'display.backlight',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 802.
  _SgdMutation(
    _set,
    'display.backlight_on_time',
    KoiNativeArgument._integer('设置值', 0, 8191, '0', _sgdQuoted),
  ),
  // Guide page 803.
  _SgdMutation(
    _set,
    'display.batch_counter',
    KoiNativeArgument._choice(
      '设置值',
      ['enabled', 'disabled'],
      'disabled',
      _sgdQuoted,
    ),
  ),
  // Guide page 805.
  _SgdMutation.fixed(_invoke, 'display.calibrate', ''),
  _SgdMutation.fixed(_set, 'display.calibrate', ''),
  // Guide page 806.
  _SgdMutation(
    _set,
    'display.language',
    KoiNativeArgument._choice(
      '设置值',
      [
        'english',
        'spanish',
        'french',
        'german',
        'italian',
        'norwegian',
        'portuguese',
        'swedish',
        'danish',
        'spanish2',
        'dutch',
        'finnish',
        'japanese',
        'korean',
        'simplified chinese',
        'traditional chinese',
        'russian',
        'polish',
        'czech',
        'romanian',
      ],
      'english',
      _sgdQuoted,
    ),
  ),
  // Guide page 809.
  _SgdMutation(
    _set,
    'display.password.current',
    null,
    rule: _SgdRule.displayPassword,
  ),
  // Guide page 810.
  _SgdMutation(
    _set,
    'display.password.level',
    KoiNativeArgument._choice(
      '设置值',
      ['all', 'none', 'selected'],
      'all',
      _sgdQuoted,
    ),
  ),
  // Guide page 811.
  _SgdMutation(
    _set,
    'display.root_wml',
    KoiNativeArgument._text('设置值', 'Z:INDEX420.WML', _sgdQuoted, 128),
  ),
  // Guide page 816.
  _SgdMutation.fixed(_invoke, 'ezpl.manual_calibration', ''),
  _SgdMutation.fixed(_set, 'ezpl.manual_calibration', ''),
  // Guide page 817.
  _SgdMutation(
    _set,
    'ezpl.media_type',
    KoiNativeArgument._choice(
      '设置值',
      ['continuous', 'gap/notch', 'mark'],
      'gap/notch',
      _sgdQuoted,
    ),
  ),
  // Guide page 818.
  _SgdMutation(
    _set,
    'ezpl.power_up_action',
    KoiNativeArgument._choice(
      '设置值',
      ['calibrate', 'feed', 'length', 'no motion', 'short cal'],
      'calibrate',
      _sgdQuoted,
    ),
  ),
  // Guide page 819.
  _SgdMutation(
    _set,
    'ezpl.print_method',
    KoiNativeArgument._choice(
      '设置值',
      ['thermal trans', 'direct thermal'],
      'thermal trans',
      _sgdQuoted,
    ),
  ),
  // Guide page 821.
  _SgdMutation(
    _set,
    'ezpl.reprint_mode',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'off', _sgdQuoted),
  ),
  // Guide page 822.
  _SgdMutation(
    _set,
    'ezpl.take_label',
    KoiNativeArgument._integer('设置值', 0, 255, '0', _sgdQuoted),
  ),
  // Guide page 823.
  _SgdMutation.fixed(_set, 'ezpl.take_label_calibration', null),
  // Guide page 824.
  _SgdMutation(
    _set,
    'ezpl.tear_off',
    KoiNativeArgument._integer('设置值', -120, 120, '-120', _sgdQuoted),
  ),
  // Guide page 825.
  _SgdMutation.fixed(_invoke, 'file.capture_response.begin', ''),
  // Guide page 827.
  _SgdMutation.fixed(_invoke, 'file.capture_response.end', ''),
  // Guide page 830.
  _SgdMutation(_invoke, 'file.delete', null, rule: _SgdRule.filename),
  // Guide page 831.
  _SgdMutation(_invoke, 'file.dir', null, rule: _SgdRule.drive),
  _SgdMutation(_set, 'file.dir', null, rule: _SgdRule.drive),
  // Guide page 832.
  _SgdMutation(
    _invoke,
    'file.dir_format',
    KoiNativeArgument._choice('设置值', ['cpcl', 'zpl'], 'cpcl', _sgdQuoted),
  ),
  _SgdMutation(
    _set,
    'file.dir_format',
    KoiNativeArgument._choice('设置值', ['cpcl', 'zpl'], 'cpcl', _sgdQuoted),
  ),
  // Guide page 833.
  _SgdMutation(_invoke, 'file.type', null, rule: _SgdRule.filename),
  _SgdMutation(_set, 'file.type', null, rule: _SgdRule.filename),
  // Guide page 834.
  _SgdMutation(_invoke, 'file.run', null, rule: _SgdRule.filename),
  _SgdMutation(_set, 'file.run', null, rule: _SgdRule.filename),
  // Guide page 835.
  _SgdMutation.fixed(_invoke, 'formats.cancel_all', ''),
  _SgdMutation.fixed(_set, 'formats.cancel_all', ''),
  // Guide page 837.
  _SgdMutation(
    _set,
    'head.darkness_switch_enable',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 839.
  _SgdMutation.fixed(_invoke, 'head.element_test', ''),
  // Guide page 842.
  _SgdMutation(
    _set,
    'input.capture',
    KoiNativeArgument._choice(
      '设置值',
      ['print', 'usb_host', 'run', 'off'],
      'print',
      _sgdQuoted,
    ),
  ),
  // Guide page 849.
  _SgdMutation.fixed(_set, 'mcr.cancel', ''),
  // Guide page 863.
  _SgdMutation.fixed(_invoke, 'media.cut_now', ''),
  _SgdMutation.fixed(_set, 'media.cut_now', ''),
  // Guide page 864.
  _SgdMutation(
    _set,
    'media.darkness_mode',
    KoiNativeArgument._choice(
      '设置值',
      ['cartridge', 'user', 'relative'],
      'cartridge',
      _sgdQuoted,
    ),
  ),
  // Guide page 868.
  _SgdMutation(
    _set,
    'media.feed_skip',
    KoiNativeArgument._integer('设置值', 0, 50, '5', _sgdQuoted),
  ),
  // Guide page 869.
  _SgdMutation(
    _set,
    'media.linerless_offset',
    KoiNativeArgument._integer('设置值', 0, 225, '0', _sgdQuoted),
  ),
  // Guide page 872.
  _SgdMutation(_set, 'media.part_number', null, rule: _SgdRule.alphanumeric64),
  // Guide page 873.
  _SgdMutation(
    _set,
    'media.present.cut_amount',
    null,
    rule: _SgdRule.cutAmount,
  ),
  // Guide page 874.
  _SgdMutation(
    _invoke,
    'media.present.eject',
    KoiNativeArgument._integer('设置值', 0, 255, '0', _sgdQuoted),
  ),
  _SgdMutation(
    _set,
    'media.present.eject',
    KoiNativeArgument._integer('设置值', 0, 255, '0', _sgdQuoted),
  ),
  // Guide page 875.
  _SgdMutation(
    _set,
    'media.present.length_addition',
    KoiNativeArgument._integer('设置值', 0, 255, '0', _sgdQuoted),
  ),
  // Guide page 876.
  _SgdMutation(
    _set,
    'media.present.loop_length',
    null,
    rule: _SgdRule.loopLength,
  ),
  // Guide page 877.
  _SgdMutation(
    _set,
    'media.present.loop_length_max',
    null,
    rule: _SgdRule.loopLength,
  ),
  // Guide page 878.
  _SgdMutation(
    _set,
    'media.present.cut_margin',
    KoiNativeArgument._integer('设置值', 2, 9, '9', _sgdQuoted),
  ),
  // Guide page 879.
  _SgdMutation(
    _set,
    'media.present.present_timeout',
    KoiNativeArgument._integer('设置值', 0, 300, '0', _sgdQuoted),
  ),
  // Guide page 880.
  _SgdMutation(
    _set,
    'media.present.present_type',
    KoiNativeArgument._choice('设置值', ['0', '1', '2'], '0', _sgdQuoted),
  ),
  // Guide page 881.
  _SgdMutation(
    _set,
    'media.printmode',
    KoiNativeArgument._choice(
      '设置值',
      ['T', 'P', 'R', 'A', 'C', 'D', 'F', 'L', 'U', 'K', 'V', 'S'],
      'T',
      _sgdQuoted,
    ),
  ),
  // Guide page 884.
  _SgdMutation(_set, 'media.speed', null, rule: _SgdRule.printSpeed),
  // Guide page 885.
  _SgdMutation(
    _set,
    'media.serial_number',
    null,
    rule: _SgdRule.alphanumeric64,
  ),
  // Guide page 892.
  _SgdMutation(
    _set,
    'mqtt.enable',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'off', _sgdQuoted),
  ),
  // Guide page 893.
  _SgdMutation.fixed(_invoke, 'mqtt.logging.clear', null),
  // Guide page 896.
  _SgdMutation.fixed(_set, 'mqtt.restore_defaults', null),
  // Guide page 897.
  _SgdMutation(
    _set,
    'mqtt.conn1.clean_session_flag',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  _SgdMutation(
    _set,
    'mqtt.conn2.clean_session_flag',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 900.
  _SgdMutation.fixed(_set, 'mqtt.conn1.reset_now', ''),
  _SgdMutation.fixed(_set, 'mqtt.conn2.reset_now', ''),
  // Guide page 905.
  _SgdMutation(
    _set,
    'mqtt.conn1.username',
    KoiNativeArgument._text('设置值', '', _sgdQuoted, 64),
  ),
  _SgdMutation(
    _set,
    'mqtt.conn2.username',
    KoiNativeArgument._text('设置值', '', _sgdQuoted, 64),
  ),
  // Guide page 906.
  _SgdMutation(
    _set,
    'netmanage.avalanche.agent_addr',
    null,
    rule: _SgdRule.ipv4,
  ),
  // Guide page 908.
  _SgdMutation(
    _set,
    'netmanage.avalanche.available_port',
    KoiNativeArgument._integer('设置值', 0, 65535, '0', _sgdQuoted),
  ),
  // Guide page 909.
  _SgdMutation(
    _set,
    'netmanage.avalanche.encryption_type',
    KoiNativeArgument._choice('设置值', ['0', '1', '2'], '0', _sgdQuoted),
  ),
  // Guide page 910.
  _SgdMutation(
    _set,
    'netmanage.avalanche.interval',
    KoiNativeArgument._integer('设置值', 0, 4294967295, '0', _sgdQuoted),
  ),
  // Guide page 911.
  _SgdMutation(
    _set,
    'netmanage.avalanche.interval_update',
    KoiNativeArgument._choice('设置值', ['off', 'on'], 'off', _sgdQuoted),
  ),
  // Guide page 912.
  _SgdMutation(
    _set,
    'netmanage.avalanche.model_name',
    KoiNativeArgument._text('设置值', '', _sgdQuoted, 31),
  ),
  // Guide page 914.
  _SgdMutation(
    _set,
    'netmanage.avalanche.startup_update',
    KoiNativeArgument._choice('设置值', ['off', 'on'], 'off', _sgdQuoted),
  ),
  // Guide page 915.
  _SgdMutation(
    _set,
    'netmanage.avalanche.tcp_connection_timeout',
    KoiNativeArgument._integer('设置值', 0, 4294967295, '0', _sgdQuoted),
  ),
  // Guide page 916.
  _SgdMutation(
    _set,
    'netmanage.avalanche.terminal_id',
    KoiNativeArgument._integer('设置值', 0, 402653183, '0', _sgdQuoted),
  ),
  // Guide page 917.
  _SgdMutation(
    _set,
    'netmanage.avalanche.text_msg.beep',
    KoiNativeArgument._choice('设置值', ['off', 'on'], 'off', _sgdQuoted),
  ),
  // Guide page 918.
  _SgdMutation(
    _set,
    'netmanage.avalanche.text_msg.display',
    KoiNativeArgument._choice('设置值', ['off', 'on'], 'off', _sgdQuoted),
  ),
  // Guide page 919.
  _SgdMutation(
    _set,
    'netmanage.avalanche.text_msg.print',
    KoiNativeArgument._choice('设置值', ['off', 'on'], 'off', _sgdQuoted),
  ),
  // Guide page 920.
  _SgdMutation(
    _set,
    'netmanage.avalanche.udp_timeout',
    KoiNativeArgument._integer('设置值', 0, 4294967295, '0', _sgdQuoted),
  ),
  // Guide page 924.
  _SgdMutation(
    _set,
    'odometer.cut_marker_count',
    KoiNativeArgument._choice('设置值', ['0'], '0', _sgdQuoted),
  ),
  // Guide page 925.
  _SgdMutation(
    _set,
    'odometer.headclean',
    KoiNativeArgument._choice('设置值', ['0'], '0', _sgdQuoted),
  ),
  // Guide page 926.
  _SgdMutation(
    _set,
    'odometer.headnew',
    KoiNativeArgument._choice('设置值', ['0'], '0', _sgdQuoted),
  ),
  // Guide page 928.
  _SgdMutation(
    _set,
    'odometer.latch_open_count',
    KoiNativeArgument._integer('设置值', 0, 4294967295, '0', _sgdQuoted),
  ),
  // Guide page 929.
  _SgdMutation(
    _set,
    'odometer.media_marker_count',
    KoiNativeArgument._integer('设置值', 0, 4294967295, '0', _sgdQuoted),
  ),
  // Guide page 930.
  _SgdMutation(
    _set,
    'odometer.media_marker_count1',
    KoiNativeArgument._choice('设置值', ['0'], '0', _sgdQuoted),
  ),
  // Guide page 931.
  _SgdMutation(
    _set,
    'odometer.media_marker_count2',
    KoiNativeArgument._choice('设置值', ['0'], '0', _sgdQuoted),
  ),
  // Guide page 934.
  _SgdMutation(
    _set,
    'odometer.retracts_count',
    KoiNativeArgument._choice('设置值', ['0'], '0', _sgdQuoted),
  ),
  // Guide page 935.
  _SgdMutation(
    _set,
    'odometer.rfid.valid_resettable',
    KoiNativeArgument._choice('设置值', ['0'], '0', _sgdQuoted),
  ),
  // Guide page 937.
  _SgdMutation(
    _set,
    'odometer.rfid.void_resettable',
    KoiNativeArgument._choice('设置值', ['0'], '0', _sgdQuoted),
  ),
  // Guide page 942.
  _SgdMutation(
    _set,
    'odometer.user_label_count',
    KoiNativeArgument._integer('设置值', 0, 65000, '0', _sgdQuoted),
  ),
  // Guide page 943.
  _SgdMutation(
    _set,
    'odometer.user_label_count1',
    KoiNativeArgument._integer('设置值', 0, 4294967295, '0', _sgdQuoted),
  ),
  _SgdMutation(
    _set,
    'odometer.user_label_count2',
    KoiNativeArgument._integer('设置值', 0, 4294967295, '0', _sgdQuoted),
  ),
  // Guide page 944.
  _SgdMutation(
    _set,
    'odometer.user_total_cuts',
    KoiNativeArgument._choice('设置值', ['0'], '0', _sgdQuoted),
  ),
  // Guide page 945.
  _SgdMutation(
    _set,
    'parallel_port.mode',
    KoiNativeArgument._choice(
      '设置值',
      ['bidirectional', 'unidirectional'],
      'bidirectional',
      _sgdQuoted,
    ),
  ),
  // Guide page 948.
  _SgdMutation(
    _set,
    'power.battery_led_blink_rate',
    KoiNativeArgument._integer('设置值', 0, 127, '2', _sgdQuoted),
  ),
  // Guide page 950.
  _SgdMutation(
    _set,
    'power.battery_led_off_duration',
    KoiNativeArgument._integer('设置值', 0, 255, '9', _sgdQuoted),
  ),
  // Guide page 951.
  _SgdMutation(
    _set,
    'power.battery_led_on_duration',
    KoiNativeArgument._integer('设置值', 0, 255, '2', _sgdQuoted),
  ),
  // Guide page 955.
  _SgdMutation(
    _set,
    'power.dtr_power_off',
    KoiNativeArgument._choice('设置值', ['off', 'on'], 'on', _sgdQuoted),
  ),
  // Guide page 956.
  _SgdMutation(
    _set,
    'power.energy_star.enable',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 957.
  _SgdMutation(
    _set,
    'power.energy_star.timeout',
    KoiNativeArgument._integer('设置值', 180, 65535, '180', _sgdQuoted),
  ),
  // Guide page 959.
  _SgdMutation(
    _set,
    'power.label_queue.shutdown',
    KoiNativeArgument._choice('设置值', ['yes', 'no'], 'no', _sgdQuoted),
  ),
  // Guide page 961.
  _SgdMutation.fixed(_invoke, 'power.shutdown', ''),
  // Guide page 965.
  _SgdMutation(
    _set,
    'power.sleep.cradle',
    KoiNativeArgument._choice(
      '设置值',
      ['enabled', 'disabled'],
      'enabled',
      _sgdQuoted,
    ),
  ),
  // Guide page 969.
  _SgdMutation(
    _set,
    'print.front_sensor',
    KoiNativeArgument._choice(
      '设置值',
      ['enabled', 'disabled'],
      'enabled',
      _sgdQuoted,
    ),
  ),
  // Guide page 970.
  _SgdMutation(
    _set,
    'print.legacy_compatibility',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'off', _sgdQuoted),
  ),
  // Guide page 971.
  _SgdMutation(_set, 'print.tone', null, rule: _SgdRule.tone),
  // Guide page 972.
  _SgdMutation(
    _set,
    'print.troubleshooting_label_print',
    KoiNativeArgument._choice(
      '设置值',
      ['enabled', 'disabled'],
      'disabled',
      _sgdQuoted,
    ),
  ),
  // Guide page 973.
  _SgdMutation(
    _set,
    'ribbon.serial_number',
    null,
    rule: _SgdRule.alphanumeric64,
  ),
  // Guide page 974.
  _SgdMutation(_set, 'ribbon.part_number', null, rule: _SgdRule.alphanumeric64),
  // Guide page 980.
  _SgdMutation(
    _set,
    'ribbon.coating',
    KoiNativeArgument._choice(
      '设置值',
      ['ink side in', 'ink side out'],
      'ink side in',
      _sgdQuoted,
    ),
  ),
  // Guide page 981.
  _SgdMutation(
    _set,
    'ribbon.tension',
    KoiNativeArgument._choice(
      '设置值',
      ['low', 'medium', 'high'],
      'low',
      _sgdQuoted,
    ),
  ),
  // Guide page 983.
  _SgdMutation(_set, 'rtc.date', null, rule: _SgdRule.date),
  // Guide page 984.
  _SgdMutation(_set, 'rtc.time', null, rule: _SgdRule.time),
  // Guide page 987.
  _SgdMutation(
    _set,
    'rtc.unix_timestamp',
    KoiNativeArgument._integer('设置值', 0, 4294967295, '123123', _sgdQuoted),
  ),
  // Guide page 1025.
  _SgdMutation(
    _set,
    'sensor.self_adjusting_enable',
    KoiNativeArgument._choice('设置值', ['yes', 'no'], 'yes', _sgdQuoted),
  ),
  // Guide page 1027.
  _SgdMutation(
    _set,
    'usb.device.device_unique_id',
    KoiNativeArgument._choice('设置值', ['off', 'on'], 'on', _sgdQuoted),
  ),
  // Guide page 1029.
  _SgdMutation(
    _set,
    'usb.device.mode',
    KoiNativeArgument._choice(
      '设置值',
      ['composite', 'legacy'],
      'legacy',
      _sgdQuoted,
    ),
  ),
  // Guide page 1035.
  _SgdMutation(
    _set,
    'usb.halt',
    KoiNativeArgument._choice('设置值', ['yes', 'no'], 'no', _sgdQuoted),
  ),
  // Guide page 1040.
  _SgdMutation(
    _set,
    'usb.host.keyboard_input',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 1041.
  _SgdMutation(
    _set,
    'usb.host.lock_out',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'off', _sgdQuoted),
  ),
  // Guide page 1043.
  _SgdMutation(
    _set,
    'usb.host.read_list',
    KoiNativeArgument._choice(
      '设置值',
      ['fill_store', 'store', 'fill_print', 'print', 'clear'],
      'fill_store',
      _sgdQuoted,
    ),
  ),
  // Guide page 1044.
  _SgdMutation(
    _set,
    'usb.host.read_list_print_delay',
    KoiNativeArgument._integer('设置值', 0, 65535, '0', _sgdQuoted),
  ),
  // Guide page 1046.
  _SgdMutation(
    _set,
    'usb.host.template_print_amount',
    null,
    rule: _SgdRule.templateAmount,
  ),
  // Guide page 1048.
  _SgdMutation(
    _set,
    'usb.mirror.appl_path',
    KoiNativeArgument._text('设置值', 'zebra/appl', _sgdQuoted, 255),
  ),
  // Guide page 1049.
  _SgdMutation(
    _set,
    'usb.mirror.auto',
    KoiNativeArgument._choice('设置值', ['on', 'off', 'prompt'], 'on', _sgdQuoted),
  ),
  // Guide page 1050.
  _SgdMutation(
    _set,
    'usb.mirror.enable',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 1051.
  _SgdMutation(
    _set,
    'usb.mirror.error_retry',
    KoiNativeArgument._integer('设置值', 0, 65535, '0', _sgdQuoted),
  ),
  // Guide page 1052.
  _SgdMutation(
    _set,
    'usb.mirror.feedback.auto',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 1053.
  _SgdMutation(
    _set,
    'usb.mirror.feedback.odometer',
    KoiNativeArgument._integer('设置值', 0, 65535, '0', _sgdQuoted),
  ),
  // Guide page 1054.
  _SgdMutation(
    _set,
    'usb.mirror.feedback.path',
    KoiNativeArgument._text('设置值', 'zebra/feedback', _sgdQuoted, 255),
  ),
  // Guide page 1055.
  _SgdMutation.fixed(_invoke, 'usb.mirror.fetch', null),
  // ZE511/521 P1117212-03EN p.115 explicitly distinguishes the root
  // from appl_path. The programming guide p.1058 gives the length limit.
  _SgdMutation(
    _set,
    'usb.mirror.path',
    KoiNativeArgument._text('根目录', 'zebra', _sgdQuoted, 255),
  ),
  // Guide page 1059.
  _SgdMutation(
    _set,
    'usb.mirror.reset_delay',
    KoiNativeArgument._integer('设置值', 0, 900, '0', _sgdQuoted),
  ),
  // Guide page 1063.
  _SgdMutation.fixed(_set, 'zbi.control.break', ''),
  // Guide page 1064.
  _SgdMutation.fixed(_set, 'zbi.control.clear_breakpoints', ''),
  // Guide page 1068.
  _SgdMutation.fixed(_set, 'zbi.control.run', ''),
  // Guide page 1069.
  _SgdMutation.fixed(_set, 'zbi.control.step', ''),
  // Guide page 1073.
  _SgdMutation(
    _set,
    'zbi.enable',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 1076.
  _SgdMutation(
    _set,
    'zbi.program_list',
    KoiNativeArgument._choice(
      '设置值',
      ['fill', 'up', 'down', 'execute'],
      'fill',
      _sgdQuoted,
    ),
  ),
  // Guide page 1085.
  _SgdMutation.fixed(_invoke, 'zpl.calibrate', ''),
  // Guide page 1086.
  _SgdMutation(_set, 'zpl.caret', null, rule: _SgdRule.labelPrefix),
  // Guide page 1087.
  _SgdMutation(_set, 'zpl.control_character', null, rule: _SgdRule.prefixOctet),
  // Guide page 1088.
  _SgdMutation(_set, 'zpl.delimiter', null, rule: _SgdRule.prefixOctet),
  // Guide page 1089.
  _SgdMutation(_set, 'zpl.format_prefix', null, rule: _SgdRule.prefixOctet),
  // Guide page 1090.
  _SgdMutation(
    _set,
    'zpl.label_length',
    KoiNativeArgument._integer('设置值', 1, 32000, '400', _sgdQuoted),
  ),
  // Guide page 1091.
  _SgdMutation(
    _set,
    'zpl.label_length_always',
    KoiNativeArgument._choice('设置值', ['yes', 'no'], 'yes', _sgdQuoted),
  ),
  // Guide page 1092.
  _SgdMutation(
    _set,
    'zpl.label_orientation',
    KoiNativeArgument._choice(
      '设置值',
      ['0', '90', '180', '270'],
      '0',
      _sgdQuoted,
    ),
  ),
  // Guide page 1093.
  _SgdMutation(
    _set,
    'zpl.left_position',
    KoiNativeArgument._integer('设置值', -9999, 9999, '0', _sgdQuoted),
  ),
  // Guide page 1100.
  _SgdMutation(
    _set,
    'zpl.zpl_mode',
    KoiNativeArgument._choice('设置值', ['zpl', 'zpl II'], 'zpl II', _sgdQuoted),
  ),
  // Guide page 1101.
  _SgdMutation(
    _set,
    'zpl.zpl_override',
    KoiNativeArgument._choice(
      '设置值',
      ['disabled', 'enabled'],
      'disabled',
      _sgdQuoted,
    ),
  ),
  // Guide page 1108.
  _SgdMutation(
    _set,
    'bluetooth.authentication',
    KoiNativeArgument._choice('设置值', ['off', 'setpin'], 'off', _sgdQuoted),
  ),
  // Guide page 1109.
  _SgdMutation(
    _set,
    'bluetooth.bluetooth_pin',
    KoiNativeArgument._text('设置值', '', _sgdQuoted, 10),
  ),
  // Guide page 1110.
  _SgdMutation.fixed(_invoke, 'bluetooth.clear_bonding_cache', null),
  // Guide page 1113.
  _SgdMutation(
    _set,
    'bluetooth.enable',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 1114.
  _SgdMutation(
    _set,
    'bluetooth.enable_reconnect',
    KoiNativeArgument._choice('设置值', ['off', 'iOS_only'], 'off', _sgdQuoted),
  ),
  // Guide page 1115.
  _SgdMutation(
    _set,
    'bluetooth.friendly_name',
    KoiNativeArgument._text('设置值', '', _sgdQuoted, 63),
  ),
  // Guide page 1116.
  _SgdMutation(
    _set,
    'bluetooth.json_config_channel_enable',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 1118.
  _SgdMutation(
    _set,
    'bluetooth.le.controller_mode',
    KoiNativeArgument._choice(
      '设置值',
      ['both', 'le', 'classic'],
      'both',
      _sgdQuoted,
    ),
  ),
  // Guide page 1120.
  _SgdMutation(
    _set,
    'bluetooth.le.minimum_security',
    KoiNativeArgument._choice(
      '设置值',
      [
        'none',
        'unauth_key_signing',
        'auth_key_signing',
        'unauth_key_encrypt',
        'auth_key_encrypt',
      ],
      'none',
      _sgdQuoted,
    ),
  ),
  // Guide page 1131.
  _SgdMutation(
    _set,
    'external_wired.check',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 1132.
  _SgdMutation(_set, 'external_wired.ip.addr', null, rule: _SgdRule.ipv4),
  // Guide page 1133.
  _SgdMutation(
    _set,
    'external_wired.ip.arp_interval',
    KoiNativeArgument._integer('设置值', 0, 30, '0', _sgdQuoted),
  ),
  // Guide page 1134.
  _SgdMutation(
    _set,
    'external_wired.ip.default_addr_enable',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 1136.
  _SgdMutation(
    _set,
    'external_wired.ip.dhcp.cid_enable',
    KoiNativeArgument._choice('设置值', ['off', 'on'], 'off', _sgdQuoted),
  ),
  // Guide page 1139.
  _SgdMutation(
    _set,
    'external_wired.ip.dhcp.cid_type',
    KoiNativeArgument._choice('设置值', ['0', '1', '2'], '1', _sgdQuoted),
  ),
  // Guide page 1140.
  _SgdMutation(_set, 'external_wired.ip.gateway', null, rule: _SgdRule.ipv4),
  // Guide page 1141.
  _SgdMutation(_set, 'external_wired.ip.netmask', null, rule: _SgdRule.netmask),
  // Guide page 1142.
  _SgdMutation(
    _set,
    'external_wired.ip.port',
    KoiNativeArgument._integer('设置值', 1, 65535, '9100', _sgdQuoted),
  ),
  // Guide page 1143.
  _SgdMutation(
    _set,
    'external_wired.ip.protocol',
    KoiNativeArgument._choice(
      '设置值',
      ['bootp', 'dhcp', 'rarp', 'glean', 'permanent', 'all'],
      'all',
      _sgdQuoted,
    ),
  ),
  // Guide page 1144.
  _SgdMutation(
    _set,
    'external_wired.ip.timeout.enable',
    KoiNativeArgument._choice('设置值', ['off', 'on'], 'on', _sgdQuoted),
  ),
  // Guide page 1145.
  _SgdMutation(
    _set,
    'external_wired.ip.timeout.value',
    KoiNativeArgument._integer('设置值', 1, 3600, '300', _sgdQuoted),
  ),
  // Guide page 1173.
  _SgdMutation(
    _set,
    'internal_wired.8021x.password',
    KoiNativeArgument._text('设置值', '', _sgdQuoted, 32),
  ),
  // Guide page 1174.
  _SgdMutation(
    _set,
    'internal_wired.8021x.peap.validate_server_certificate',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 1175.
  _SgdMutation(
    _set,
    'internal_wired.8021x.peap.anonymous_identity',
    KoiNativeArgument._text('设置值', '', _sgdQuoted, 32),
  ),
  // Guide page 1176.
  _SgdMutation(
    _set,
    'internal_wired.8021x.private_key_password',
    KoiNativeArgument._text('设置值', '', _sgdQuoted, 32),
  ),
  // Guide page 1177.
  _SgdMutation(
    _set,
    'internal_wired.8021x.security',
    KoiNativeArgument._choice(
      '设置值',
      ['none', 'peap', 'eap-tls', 'eap-ttls'],
      'none',
      _sgdQuoted,
    ),
  ),
  // Guide page 1179.
  _SgdMutation(
    _set,
    'internal_wired.8021x.ttls_tunnel',
    KoiNativeArgument._choice(
      '设置值',
      ['pap', 'chap', 'mschap', 'mschapv2'],
      'mschapv2',
      _sgdQuoted,
    ),
  ),
  // Guide page 1180.
  _SgdMutation(
    _set,
    'internal_wired.8021x.username',
    KoiNativeArgument._text('设置值', '', _sgdQuoted, 32),
  ),
  // Guide page 1181.
  _SgdMutation(
    _set,
    'internal_wired.activity_led',
    KoiNativeArgument._choice('设置值', ['blink', 'solid'], 'blink', _sgdQuoted),
  ),
  // Guide page 1182.
  _SgdMutation(
    _set,
    'internal_wired.auto_switchover',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'off', _sgdQuoted),
  ),
  // Guide page 1183.
  _SgdMutation(
    _set,
    'internal_wired.enable',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 1185.
  _SgdMutation(_set, 'internal_wired.ip.addr', null, rule: _SgdRule.ipv4),
  // Guide page 1186.
  _SgdMutation(
    _set,
    'internal_wired.ip.arp_interval',
    KoiNativeArgument._integer('设置值', 0, 30, '0', _sgdQuoted),
  ),
  // Guide page 1187.
  _SgdMutation(
    _set,
    'internal_wired.ip.default_addr_enable',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 1189.
  _SgdMutation(
    _set,
    'internal_wired.ip.dhcp.cache_ip',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'off', _sgdQuoted),
  ),
  // Guide page 1191.
  _SgdMutation(
    _set,
    'internal_wired.ip.dhcp.cid_enable',
    KoiNativeArgument._choice('设置值', ['off', 'on'], 'off', _sgdQuoted),
  ),
  // Guide page 1194.
  _SgdMutation(
    _set,
    'internal_wired.ip.dhcp.cid_type',
    KoiNativeArgument._choice('设置值', ['0', '1', '2'], '0', _sgdQuoted),
  ),
  // Guide page 1199.
  _SgdMutation(
    _set,
    'internal_wired.ip.dhcp.option12',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 1202.
  _SgdMutation(
    _set,
    'internal_wired.ip.dhcp.requests_per_session',
    KoiNativeArgument._integer('设置值', 1, 10, '2', _sgdQuoted),
  ),
  // Guide page 1207.
  _SgdMutation(_set, 'internal_wired.ip.gateway', null, rule: _SgdRule.ipv4),
  // Guide page 1208.
  _SgdMutation(_set, 'internal_wired.ip.netmask', null, rule: _SgdRule.netmask),
  // Guide page 1209.
  _SgdMutation(
    _set,
    'internal_wired.ip.port',
    KoiNativeArgument._integer('设置值', 1, 65535, '9100', _sgdQuoted),
  ),
  // Guide page 1210.
  _SgdMutation(
    _set,
    'internal_wired.ip.port_alternate',
    KoiNativeArgument._integer('设置值', 1, 65535, '1', _sgdQuoted),
  ),
  // Guide page 1211.
  _SgdMutation(
    _set,
    'internal_wired.ip.port_json_config',
    KoiNativeArgument._integer('设置值', 0, 65535, '9200', _sgdQuoted),
  ),
  // Guide page 1212.
  _SgdMutation(
    _set,
    'internal_wired.ip.protocol',
    KoiNativeArgument._choice(
      '设置值',
      ['bootp', 'dhcp', 'rarp', 'glean', 'permanent', 'all'],
      'all',
      _sgdQuoted,
    ),
  ),
  // Guide page 1213.
  _SgdMutation(
    _set,
    'internal_wired.ip.timeout.enable',
    KoiNativeArgument._choice('设置值', ['off', 'on'], 'on', _sgdQuoted),
  ),
  // Guide page 1214.
  _SgdMutation(
    _set,
    'internal_wired.ip.timeout.value',
    KoiNativeArgument._integer('设置值', 1, 3600, '300', _sgdQuoted),
  ),
  // Guide page 1215.
  _SgdMutation(_set, 'internal_wired.ip.wins.addr', null, rule: _SgdRule.ipv4),
  // Guide page 1216.
  _SgdMutation(
    _set,
    'internal_wired.ip.wins.permanent_source',
    KoiNativeArgument._choice('设置值', ['off', 'on'], 'off', _sgdQuoted),
  ),
  // Guide page 1218.
  _SgdMutation(
    _set,
    'internal_wired.ipv6.address_type',
    KoiNativeArgument._choice('设置值', ['static', 'auto'], 'auto', _sgdQuoted),
  ),
  // Guide page 1222.
  _SgdMutation(
    _set,
    'internal_wired.ipv6.dhcp.option39_enable',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 1232.
  _SgdMutation(_set, 'ip.addr', null, rule: _SgdRule.ipv4),
  // Guide page 1233.
  _SgdMutation(
    _set,
    'ip.address_mode',
    KoiNativeArgument._choice(
      '设置值',
      ['ipv4', 'ipv6', 'all'],
      'ipv4',
      _sgdQuoted,
    ),
  ),
  // Guide page 1234.
  _SgdMutation(
    _set,
    'ip.arp_interval',
    KoiNativeArgument._integer('设置值', 0, 30, '0', _sgdQuoted),
  ),
  // Guide page 1235.
  _SgdMutation(
    _set,
    'ip.bootp.enable',
    KoiNativeArgument._choice('设置值', ['off', 'on'], 'on', _sgdQuoted),
  ),
  // Guide page 1236.
  _SgdMutation(
    _set,
    'ip.dhcp.arp_verify',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'off', _sgdQuoted),
  ),
  // Guide page 1237.
  _SgdMutation(
    _set,
    'ip.dhcp.auto_provision_enable',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 1238.
  _SgdMutation(
    _set,
    'ip.dhcp.cache_ip',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'off', _sgdQuoted),
  ),
  // Guide page 1240.
  _SgdMutation(
    _set,
    'ip.dhcp.cid_enable',
    KoiNativeArgument._choice('设置值', ['off', 'on'], 'off', _sgdQuoted),
  ),
  // Guide page 1244.
  _SgdMutation(
    _set,
    'ip.dhcp.cid_value',
    KoiNativeArgument._text('设置值', '', _sgdQuoted, 20),
  ),
  // Guide page 1246.
  _SgdMutation(
    _set,
    'ip.dhcp.enable',
    KoiNativeArgument._choice('设置值', ['off', 'on'], 'on', _sgdQuoted),
  ),
  // Guide page 1250.
  _SgdMutation(
    _set,
    'ip.dhcp.ntp.enable',
    KoiNativeArgument._choice('设置值', ['off', 'on'], 'off', _sgdQuoted),
  ),
  // Guide page 1252.
  _SgdMutation(
    _set,
    'ip.dhcp.option12',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 1255.
  _SgdMutation(
    _set,
    'ip.dhcp.request_timeout',
    KoiNativeArgument._integer('设置值', 2, 30, '2', _sgdQuoted),
  ),
  // Guide page 1256.
  _SgdMutation(
    _set,
    'ip.dhcp.requests_per_session',
    KoiNativeArgument._integer('设置值', 1, 10, '2', _sgdQuoted),
  ),
  // Guide page 1257.
  _SgdMutation(
    _set,
    'ip.dhcp.session_interval',
    KoiNativeArgument._integer('设置值', 0, 60, '10', _sgdQuoted),
  ),
  // Guide page 1269.
  _SgdMutation(
    _set,
    'ip.ftp.request_password',
    KoiNativeArgument._choice('设置值', ['no', 'yes'], 'no', _sgdQuoted),
  ),
  // Guide page 1270.
  _SgdMutation(_set, 'ip.gateway', null, rule: _SgdRule.ipv4),
  // Guide page 1272.
  _SgdMutation(
    _set,
    'ip.http.admin_name',
    KoiNativeArgument._text('设置值', 'admin', _sgdQuoted, 25),
  ),
  // Guide page 1273.
  _SgdMutation(
    _set,
    'ip.http.admin_password',
    KoiNativeArgument._text('设置值', '', _sgdQuoted, 25),
  ),
  // Guide page 1274.
  _SgdMutation(
    _set,
    'ip.http.custom_link_name',
    KoiNativeArgument._text('设置值', '', _sgdQuoted, 25),
  ),
  // Guide page 1278.
  _SgdMutation(
    _set,
    'ip.http.port',
    KoiNativeArgument._integer('设置值', 0, 65535, '80', _sgdQuoted),
  ),
  // Guide page 1279.
  _SgdMutation(
    _set,
    'ip.https.enable',
    KoiNativeArgument._choice('设置值', ['off', 'on'], 'off', _sgdQuoted),
  ),
  // Guide page 1286.
  _SgdMutation(
    _set,
    'ip.mirror.auto',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'off', _sgdQuoted),
  ),
  // Guide page 1292.
  _SgdMutation.fixed(_invoke, 'ip.mirror.fetch', ''),
  _SgdMutation.fixed(_set, 'ip.mirror.fetch', ''),
  // Guide page 1294.
  _SgdMutation(
    _set,
    'ip.mirror.freq_hours',
    KoiNativeArgument._integer('设置值', 0, 100, '0', _sgdQuoted),
  ),
  // Guide page 1302.
  _SgdMutation(_set, 'ip.mirror.server', null, rule: _SgdRule.ipv4),
  // Guide page 1307.
  _SgdMutation(_set, 'ip.netmask', null, rule: _SgdRule.netmask),
  // Guide page 1314.
  _SgdMutation(
    _set,
    'ip.pop3.poll',
    KoiNativeArgument._integer('设置值', 0, 65535, '0', _sgdQuoted),
  ),
  // Guide page 1315.
  _SgdMutation(
    _set,
    'ip.pop3.print_body',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'off', _sgdQuoted),
  ),
  // Guide page 1316.
  _SgdMutation(
    _set,
    'ip.pop3.print_headers',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'off', _sgdQuoted),
  ),
  // Guide page 1317.
  _SgdMutation(
    _set,
    'ip.pop3.save_attachments',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 1320.
  _SgdMutation(
    _set,
    'ip.pop3.verbose_headers',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'off', _sgdQuoted),
  ),
  // Guide page 1322.
  _SgdMutation(
    _set,
    'ip.port_alternate',
    KoiNativeArgument._integer('设置值', 1, 65535, '1', _sgdQuoted),
  ),
  // Guide page 1323.
  _SgdMutation(
    _set,
    'ip.port_json_config',
    KoiNativeArgument._integer('设置值', 0, 65535, '9200', _sgdQuoted),
  ),
  // Guide page 1329.
  _SgdMutation(_set, 'ip.smtp.server_addr', null, rule: _SgdRule.ipv4),
  // Guide page 1343.
  _SgdMutation(
    _set,
    'ip.tls.enable',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 1347.
  _SgdMutation(
    _set,
    'weblink.cloud_connect.enable',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 1349.
  _SgdMutation(
    _set,
    'weblink.ip.conn1.authentication.add',
    null,
    rule: _SgdRule.optionalAuthentication,
  ),
  _SgdMutation(
    _set,
    'weblink.ip.conn2.authentication.add',
    null,
    rule: _SgdRule.optionalAuthentication,
  ),
  // Guide page 1353.
  _SgdMutation(
    _set,
    'weblink.ip.conn1.location',
    null,
    rule: _SgdRule.webLinkUrl,
  ),
  _SgdMutation(
    _set,
    'weblink.ip.conn2.location',
    null,
    rule: _SgdRule.webLinkUrl,
  ),
  // Guide page 1356.
  _SgdMutation(
    _invoke,
    'weblink.ip.conn1.proxy',
    null,
    rule: _SgdRule.proxyHttpOrHttps,
  ),
  _SgdMutation(
    _set,
    'weblink.ip.conn1.proxy',
    null,
    rule: _SgdRule.proxyHttpOrHttps,
  ),
  _SgdMutation(
    _invoke,
    'weblink.ip.conn2.proxy',
    null,
    rule: _SgdRule.proxyHttpOrHttps,
  ),
  _SgdMutation(
    _set,
    'weblink.ip.conn2.proxy',
    null,
    rule: _SgdRule.proxyHttpOrHttps,
  ),
  // Guide page 1358.
  _SgdMutation(
    _invoke,
    'weblink.ip.conn1.retry_interval',
    KoiNativeArgument._integer('设置值', 1, 600, '10', _sgdQuoted),
  ),
  _SgdMutation(
    _set,
    'weblink.ip.conn1.retry_interval',
    KoiNativeArgument._integer('设置值', 1, 600, '10', _sgdQuoted),
  ),
  _SgdMutation(
    _invoke,
    'weblink.ip.conn2.retry_interval',
    KoiNativeArgument._integer('设置值', 1, 600, '10', _sgdQuoted),
  ),
  _SgdMutation(
    _set,
    'weblink.ip.conn2.retry_interval',
    KoiNativeArgument._integer('设置值', 1, 600, '10', _sgdQuoted),
  ),
  // Guide page 1359.
  _SgdMutation(
    _invoke,
    'weblink.ip.conn1.test.location',
    null,
    rule: _SgdRule.webLinkTestUrl,
  ),
  _SgdMutation(
    _set,
    'weblink.ip.conn1.test.location',
    null,
    rule: _SgdRule.webLinkTestUrl,
  ),
  _SgdMutation(
    _invoke,
    'weblink.ip.conn2.test.location',
    null,
    rule: _SgdRule.webLinkTestUrl,
  ),
  _SgdMutation(
    _set,
    'weblink.ip.conn2.test.location',
    null,
    rule: _SgdRule.webLinkTestUrl,
  ),
  // Guide page 1361.
  _SgdMutation(
    _invoke,
    'weblink.ip.conn1.test.retry_interval',
    KoiNativeArgument._integer('设置值', 0, 1800, '900', _sgdQuoted),
  ),
  _SgdMutation(
    _set,
    'weblink.ip.conn1.test.retry_interval',
    KoiNativeArgument._integer('设置值', 0, 1800, '900', _sgdQuoted),
  ),
  _SgdMutation(
    _invoke,
    'weblink.ip.conn2.test.retry_interval',
    KoiNativeArgument._integer('设置值', 0, 1800, '900', _sgdQuoted),
  ),
  _SgdMutation(
    _set,
    'weblink.ip.conn2.test.retry_interval',
    KoiNativeArgument._integer('设置值', 0, 1800, '900', _sgdQuoted),
  ),
  // Guide page 1363.
  _SgdMutation(
    _invoke,
    'weblink.ip.conn1.test.test_on',
    KoiNativeArgument._choice(
      '设置值',
      ['off', 'failure', 'interval', 'both'],
      'failure',
      _sgdQuoted,
    ),
  ),
  _SgdMutation(
    _set,
    'weblink.ip.conn1.test.test_on',
    KoiNativeArgument._choice(
      '设置值',
      ['off', 'failure', 'interval', 'both'],
      'failure',
      _sgdQuoted,
    ),
  ),
  _SgdMutation(
    _invoke,
    'weblink.ip.conn2.test.test_on',
    KoiNativeArgument._choice(
      '设置值',
      ['off', 'failure', 'interval', 'both'],
      'failure',
      _sgdQuoted,
    ),
  ),
  _SgdMutation(
    _set,
    'weblink.ip.conn2.test.test_on',
    KoiNativeArgument._choice(
      '设置值',
      ['off', 'failure', 'interval', 'both'],
      'failure',
      _sgdQuoted,
    ),
  ),
  // Guide page 1365.
  _SgdMutation(
    _invoke,
    'weblink.logging.clear',
    KoiNativeArgument._text('设置值', '', _sgdQuoted, null),
  ),
  _SgdMutation(
    _set,
    'weblink.logging.clear',
    KoiNativeArgument._text('设置值', '', _sgdQuoted, null),
  ),
  // Guide page 1370.
  _SgdMutation(
    _invoke,
    'weblink.restore_defaults',
    KoiNativeArgument._text('设置值', '', _sgdQuoted, null),
  ),
  _SgdMutation(
    _set,
    'weblink.restore_defaults',
    KoiNativeArgument._text('设置值', '', _sgdQuoted, null),
  ),
  // Guide page 1371.
  _SgdMutation(
    _set,
    'weblink.zebra_connector.authentication.add',
    null,
    rule: _SgdRule.authentication,
  ),
  // Guide page 1375.
  _SgdMutation(
    _set,
    'weblink.zebra_connector.proxy',
    null,
    rule: _SgdRule.proxyHttpOrHttps,
  ),
  // Guide page 1378.
  _SgdMutation(
    _set,
    'wlan.11ac.80mhz_enable',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 1379.
  _SgdMutation(
    _set,
    'wlan.11d.enable',
    KoiNativeArgument._choice('设置值', ['off', 'on'], 'off', _sgdQuoted),
  ),
  // Guide page 1380.
  _SgdMutation(
    _set,
    'wlan.11n.20mhz_only',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'off', _sgdQuoted),
  ),
  // Guide page 1381.
  _SgdMutation(
    _set,
    'wlan.11n.aggregation',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'off', _sgdQuoted),
  ),
  // Guide page 1382.
  _SgdMutation(
    _set,
    'wlan.11n.greenfield',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'off', _sgdQuoted),
  ),
  // Guide page 1383.
  _SgdMutation(
    _set,
    'wlan.11n.rifs',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'off', _sgdQuoted),
  ),
  // Guide page 1384.
  _SgdMutation(
    _set,
    'wlan.11n.short_gi_40mhz',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'off', _sgdQuoted),
  ),
  // Guide page 1385.
  _SgdMutation(
    _set,
    'wlan.11n.short_gi_20mhz',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'off', _sgdQuoted),
  ),
  // Guide page 1386.
  _SgdMutation(
    _set,
    'wlan.8021x.enable',
    KoiNativeArgument._choice('设置值', ['off', 'on', 'wpa'], 'off', _sgdQuoted),
  ),
  // Guide page 1387.
  _SgdMutation(
    _set,
    'wlan.8021x.validate_peap_server_certificate',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 1403.
  _SgdMutation(
    _set,
    'wlan.adhocautomode',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'off', _sgdQuoted),
  ),
  // Guide page 1406.
  _SgdMutation(
    _set,
    'wlan.auth_type',
    KoiNativeArgument._choice('设置值', ['open', 'shared'], 'open', _sgdQuoted),
  ),
  // Guide page 1414.
  _SgdMutation(
    _set,
    'wlan.enable',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 1415.
  _SgdMutation(
    _set,
    'wlan.encryption_index',
    KoiNativeArgument._choice('设置值', ['1', '2', '3', '4'], '1', _sgdQuoted),
  ),
  // Guide page 1418.
  _SgdMutation(
    _set,
    'wlan.encryption_mode',
    KoiNativeArgument._choice(
      '设置值',
      ['off', '40-bit', '128-bit'],
      'off',
      _sgdQuoted,
    ),
  ),
  // Guide page 1421.
  _SgdMutation(_set, 'wlan.ip.addr', null, rule: _SgdRule.ipv4),
  // Guide page 1422.
  _SgdMutation(
    _set,
    'wlan.ip.arp_interval',
    KoiNativeArgument._integer('设置值', 0, 30, '0', _sgdQuoted),
  ),
  // Guide page 1423.
  _SgdMutation(
    _set,
    'wlan.ip.default_addr_enable',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 1424.
  _SgdMutation(
    _set,
    'wlan.ip.dhcp.arp_verify',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 1427.
  _SgdMutation(
    _set,
    'wlan.ip.dhcp.cid_enable',
    KoiNativeArgument._choice('设置值', ['off', 'on'], 'off', _sgdQuoted),
  ),
  // Guide page 1430.
  _SgdMutation(
    _set,
    'wlan.ip.dhcp.cid_type',
    KoiNativeArgument._choice('设置值', ['0', '1', '2'], '1', _sgdQuoted),
  ),
  // Guide page 1435.
  _SgdMutation(
    _set,
    'wlan.ip.dhcp.option12',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 1438.
  _SgdMutation(
    _set,
    'wlan.ip.dhcp.request_timeout',
    KoiNativeArgument._integer('设置值', 2, 30, '2', _sgdQuoted),
  ),
  // Guide page 1439.
  _SgdMutation(
    _set,
    'wlan.ip.dhcp.requests_per_session',
    KoiNativeArgument._integer('设置值', 1, 10, '2', _sgdQuoted),
  ),
  // Guide page 1440.
  _SgdMutation(
    _set,
    'wlan.ip.dhcp.session_interval',
    KoiNativeArgument._integer('设置值', 0, 60, '10', _sgdQuoted),
  ),
  // Guide page 1445.
  _SgdMutation(_set, 'wlan.ip.gateway', null, rule: _SgdRule.ipv4),
  // Guide page 1446.
  _SgdMutation(_set, 'wlan.ip.netmask', null, rule: _SgdRule.netmask),
  // Guide page 1448.
  _SgdMutation(
    _set,
    'wlan.ip.port_alternate',
    KoiNativeArgument._integer('设置值', 1, 65535, '1', _sgdQuoted),
  ),
  // Guide page 1450.
  _SgdMutation(
    _set,
    'wlan.ip.protocol',
    KoiNativeArgument._choice(
      '设置值',
      ['bootp', 'dhcp', 'rarp', 'glean only', 'permanent', 'all'],
      'all',
      _sgdQuoted,
    ),
  ),
  // Guide page 1452.
  _SgdMutation(
    _set,
    'wlan.ip.timeout.value',
    KoiNativeArgument._integer('设置值', 1, 3600, '300', _sgdQuoted),
  ),
  // Guide page 1453.
  _SgdMutation(_set, 'wlan.ip.wins.addr', null, rule: _SgdRule.ipv4),
  // Guide page 1456.
  _SgdMutation(
    _set,
    'wlan.ipv6.address_type',
    KoiNativeArgument._choice('设置值', ['static', 'auto'], 'auto', _sgdQuoted),
  ),
  // Guide page 1460.
  _SgdMutation(
    _set,
    'wlan.ipv6.dhcp.option39_enable',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'on', _sgdQuoted),
  ),
  // Guide page 1468.
  _SgdMutation(
    _set,
    'wlan.keep_alive.timeout',
    KoiNativeArgument._integer('设置值', 5, 300, '15', _sgdQuoted),
  ),
  // Guide page 1479.
  _SgdMutation(
    _set,
    'wlan.operating_mode',
    KoiNativeArgument._choice(
      '设置值',
      ['adhoc', 'infrastructure'],
      'infrastructure',
      _sgdQuoted,
    ),
  ),
  // Guide page 1483.
  _SgdMutation(
    _set,
    'wlan.poor_signal_threshold',
    KoiNativeArgument._integer('设置值', 0, 100, '0', _sgdQuoted),
  ),
  // Guide page 1487.
  _SgdMutation(
    _set,
    'wlan.roam.interchannel_delay',
    KoiNativeArgument._integer('设置值', 0, 30000, '400', _sgdQuoted),
  ),
  // Guide page 1489.
  _SgdMutation(
    _set,
    'wlan.roam.max_chan_scan_time',
    KoiNativeArgument._integer('设置值', 10, 500, '100', _sgdQuoted),
  ),
  // Guide page 1493.
  _SgdMutation(
    _set,
    'wlan.roam.rssi',
    KoiNativeArgument._integer('设置值', 60, 125, '74', _sgdQuoted),
  ),
  // Guide page 1495.
  _SgdMutation(
    _set,
    'wlan.rts_cts_enabled',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'off', _sgdQuoted),
  ),
  // Guide page 1511.
  _SgdMutation(
    _set,
    'wlan.tx_rate',
    KoiNativeArgument._choice(
      '设置值',
      ['1', '2', '5.5', '11', 'all'],
      'all',
      _sgdQuoted,
    ),
  ),
  // Guide page 1515.
  _SgdMutation(
    _set,
    'wlan.wep.index',
    KoiNativeArgument._choice('设置值', ['1', '2', '3', '4'], '1', _sgdQuoted),
  ),
  // Guide page 1521.
  _SgdMutation(
    _set,
    'wlan.wep.key_format',
    KoiNativeArgument._choice('设置值', ['ascii', 'hex'], 'hex', _sgdQuoted),
  ),
  // Guide page 1524.
  _SgdMutation(
    _set,
    'wlan.wpa.timecheck',
    KoiNativeArgument._choice('设置值', ['yes', 'no'], 'yes', _sgdQuoted),
  ),
  // Guide page 1527.
  _SgdMutation(
    _set,
    'rfid.antenna_sweep',
    KoiNativeArgument._choice('设置值', ['on', 'off'], 'off', _sgdQuoted),
  ),
  // Guide page 1541.
  _SgdMutation(
    _set,
    'rfid.reader_1.power.single_power',
    KoiNativeArgument._choice(
      '设置值',
      ['high', 'medium', 'low'],
      'low',
      _sgdQuoted,
    ),
  ),
  // Guide page 1547.
  _SgdMutation(
    _set,
    'rfid.tag.calibrate',
    KoiNativeArgument._choice('设置值', ['restore', 'run'], 'restore', _sgdQuoted),
  ),
  // Guide page 1549.
  _SgdMutation(
    _set,
    'rfid.tag.read.content',
    KoiNativeArgument._choice(
      '设置值',
      [
        'epc',
        'tid information',
        'password status',
        'protocol bits',
        'memory bank sizes',
        'up',
        'down',
      ],
      'epc',
      _sgdQuoted,
    ),
  ),
  // Guide page 1555.
  _SgdMutation(
    _set,
    'rfid.tag.test',
    KoiNativeArgument._choice('设置值', ['quick', 'slow'], 'quick', _sgdQuoted),
  ),
  // Guide page 1556.
  _SgdMutation(
    _set,
    'rfid.tag.test.content',
    KoiNativeArgument._choice(
      '设置值',
      ['quick', 'read', 'write', 'up', 'down'],
      'quick',
      _sgdQuoted,
    ),
  ),
  // Guide page 1564.
  _SgdMutation.fixed(_invoke, 'rfid.log.clear', ''),
  _SgdMutation.fixed(_set, 'rfid.log.clear', ''),
];
