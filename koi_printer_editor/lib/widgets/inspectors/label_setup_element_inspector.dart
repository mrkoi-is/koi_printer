import 'package:flutter/services.dart' show TextInputFormatter;
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/state/editor_state.dart';
import 'package:koi_printer_editor/widgets/element_inspector_registry.dart';
import 'package:koi_printer_editor/widgets/utils/synced_text_field.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class LabelSetupElementInspector
    extends ElementInspectorBuilder<KoiLabelSetupElement> {
  @override
  Widget build(
    BuildContext context,
    String elementId,
    KoiLabelSetupElement element,
  ) {
    final protocol = context.select<EditorState, KoiCommandProtocol>(
      (state) => state.targetProtocol,
    );
    final tspl = protocol == KoiCommandProtocol.tspl;
    final cpcl = protocol == KoiCommandProtocol.cpcl;
    void change(KoiLabelSetupElement next) => update(context, elementId, next);
    final codePages = <String, String>{
      '': '默认（GBK）',
      'ASCII': 'ASCII',
      'GB18030': 'GB18030',
      'UTF-8': 'UTF-8',
      '850': 'CP850',
      if (tspl) ...const {
        '437': 'CP437',
        '852': 'CP852',
        '860': 'CP860',
        '863': 'CP863',
        '865': 'CP865',
        '866': 'CP866',
        '1252': 'Windows-1252',
        '8859-1': 'ISO-8859-1',
      },
    };
    final selectedPage = element.codepage ?? '';
    codePages.putIfAbsent(selectedPage, () => selectedPage);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          const Text(
            '纸张设置 (Setup)',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          Row(
            children: [
              Expanded(
                child: _integer(
                  '纸张宽度 (mm)',
                  element.widthMm,
                  (value) => change(element.copyWith(widthMm: value)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _integer(
                  '纸张高度 (mm)',
                  element.heightMm,
                  (value) => change(element.copyWith(heightMm: value)),
                ),
              ),
            ],
          ),
          _integer(
            '打印分辨率 (DPI)',
            element.dpi,
            (value) => change(element.copyWith(dpi: value)),
          ),
          if (protocol == KoiCommandProtocol.zpl) ...[
            _zplSpeed(
              'ZPL 打印速度',
              element.zplPrintSpeed,
              koiZplPrintSpeeds,
              (value) => change(element.copyWith(zplPrintSpeed: value)),
            ),
            _zplSpeed(
              'ZPL 空白走纸速度',
              element.zplSlewSpeed,
              koiZplFeedSpeeds,
              (value) => change(element.copyWith(zplSlewSpeed: value)),
            ),
            _zplSpeed(
              'ZPL 回退速度',
              element.zplBackfeedSpeed,
              koiZplFeedSpeeds,
              (value) => change(element.copyWith(zplBackfeedSpeed: value)),
            ),
            if (element.hasZplPrintRate) const Text('^PR 会影响后续标签，支持的速度取决于机型。'),
            _number(
              'ZPL 默认条码高度 (点)',
              element.zplBarcodeHeight?.toString(),
              (text) {
                final height = int.tryParse(text);
                if (text.isEmpty || height != null) {
                  change(element.copyWith(zplBarcodeHeight: height));
                }
              },
            ),
          ],
          if (cpcl) ...[
            if (element.gapMm != 2 || element.blackMarkMm != 0)
              const Text('CPCL 不使用 TSPL 的间隙或黑标高度，实际定位取决于设备传感器。'),
            _select(
              'CPCL 介质传感器',
              element.cpclSensor?.name ?? '',
              const {'': '沿用设备设置', 'gap': '透射式 · 间隙', 'bar': '反射式 · 黑标'},
              (name) => change(
                element.copyWith(
                  cpclSensor: name.isEmpty
                      ? null
                      : KoiCpclSensor.values.byName(name),
                  cpclSensorThreshold: null,
                ),
              ),
            ),
            if (element.cpclSensor != null) ...[
              _number(
                '传感器阈值 (0–255，可留空)',
                element.cpclSensorThreshold?.toString(),
                (text) {
                  final value = int.tryParse(text);
                  if (text.isEmpty || value != null) {
                    change(element.copyWith(cpclSensorThreshold: value));
                  }
                },
              ),
              const Text('发送后会影响后续标签，直到再次设置或设备断电。'),
            ],
          ],
          if (tspl)
            _select(
              '纸张类型',
              element.paperType,
              const {
                KoiLabelPaperType.gap: '间隙纸',
                KoiLabelPaperType.blackMark: '黑标纸',
                KoiLabelPaperType.continuous: '连续纸',
              },
              (value) => change(element.copyWith(paperType: value)),
            ),
          if (tspl && element.paperType == KoiLabelPaperType.gap)
            _integer(
              '间隙 (mm)',
              element.gapMm,
              (value) => change(element.copyWith(gapMm: value)),
            ),
          if (tspl && element.paperType == KoiLabelPaperType.blackMark)
            _integer(
              '黑标高度 (mm)',
              element.blackMarkMm,
              (value) => change(element.copyWith(blackMarkMm: value)),
            ),
          if (!cpcl) ...[
            _select(
              '打印方向',
              element.direction,
              const {
                KoiLabelDirection.forward: '正向',
                KoiLabelDirection.backward: '反向',
              },
              (value) => change(element.copyWith(direction: value)),
            ),
            Row(
              children: [
                Expanded(
                  child: _integer(
                    '原点 X (点)',
                    element.referenceX,
                    (value) => change(element.copyWith(referenceX: value)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _integer(
                    '原点 Y (点)',
                    element.referenceY,
                    (value) => change(element.copyWith(referenceY: value)),
                  ),
                ),
              ],
            ),
          ],
          if (tspl || cpcl) ...[
            _select(
              '字符代码页',
              selectedPage,
              codePages,
              (value) => change(
                element.copyWith(codepage: value.isEmpty ? null : value),
              ),
            ),
            _number(
              cpcl ? '速度等级 (0–5)' : '速度 (英寸/秒)',
              element.speed?.toString().replaceFirst(RegExp(r'\.0$'), ''),
              (text) {
                if (text.endsWith('.')) return;
                final speed = double.tryParse(text);
                if (text.isEmpty || speed?.isFinite == true) {
                  change(element.copyWith(speed: speed));
                }
              },
              decimal: tspl,
            ),
            _number(
              cpcl ? '浓度调整 (−100–200)' : '打印浓度 (0–15)',
              element.density?.toString(),
              (text) {
                final density = int.tryParse(text);
                if (text.isEmpty || density != null) {
                  change(element.copyWith(density: density));
                }
              },
              signed: cpcl,
            ),
          ],
        ],
      ),
    );
  }

  Widget _integer(String label, int value, ValueChanged<int> onChanged) =>
      _number(label, '$value', (text) {
        final next = int.tryParse(text);
        if (next != null) onChanged(next);
      });

  Widget _number(
    String label,
    String? initialValue,
    ValueChanged<String> onChanged, {
    bool decimal = false,
    bool signed = false,
  }) => SyncedTextField(
    initialValue: initialValue,
    // Reject the entire paste. Stripping non-digits would turn 1.5 into 15.
    inputFormatters: [
      if (!signed && !decimal)
        TextInputFormatter.withFunction((previous, next) {
          final value = next.text;
          if (value.isEmpty) return next;
          return RegExp(r'^[0-9]+$').hasMatch(value) &&
                  int.tryParse(value) != null
              ? next
              : previous;
        }),
    ],
    keyboardType: TextInputType.numberWithOptions(
      signed: signed,
      decimal: decimal,
    ),
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
      isDense: true,
    ),
    onChanged: onChanged,
  );

  Widget _zplSpeed(
    String label,
    String? current,
    List<String> codes,
    ValueChanged<String?> change,
  ) {
    const aliases = {'A': 2, 'B': 3, 'C': 4, 'D': 6, 'E': 8};
    return _select(label, current ?? '', {
      '': '省略',
      for (final code in codes)
        code: aliases.containsKey(code)
            ? '$code（${aliases[code]} 英寸/秒）'
            : '$code 英寸/秒',
      if (current != null && current.isNotEmpty && !codes.contains(current))
        current: '无效代号 $current',
    }, (value) => change(value.isEmpty ? null : value));
  }

  Widget _select<T>(
    String label,
    T value,
    Map<T, String> choices,
    ValueChanged<T> onChanged,
  ) => DropdownButtonFormField<T>(
    key: ValueKey((label, value)),
    initialValue: value,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final item in choices.entries)
        DropdownMenuItem(value: item.key, child: Text(item.value)),
    ],
    onChanged: (choice) {
      if (choice != null) onChanged(choice);
    },
  );
}
