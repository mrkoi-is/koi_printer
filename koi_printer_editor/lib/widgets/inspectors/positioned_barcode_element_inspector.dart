import 'package:flutter/services.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/state/editor_state.dart';
import 'package:koi_printer_editor/widgets/element_inspector_registry.dart';
import 'package:koi_printer_editor/widgets/utils/data_binding_field.dart';
import 'package:koi_printer_editor/widgets/utils/synced_text_field.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

const _barcodeTypes = {
  '128': 'Code 128',
  '39': 'Code 39',
  '93': 'Code 93',
  'EAN13': 'EAN-13',
  'EAN8': 'EAN-8',
  'UPCA': 'UPC-A',
  'UPCE': 'UPC-E',
  'ITF': 'Interleaved 2 of 5',
  'CODABAR': 'Codabar',
};

class PositionedBarcodeElementInspector
    extends ElementInspectorBuilder<KoiPositionedBarcodeElement> {
  @override
  Widget build(
    BuildContext context,
    String elementId,
    KoiPositionedBarcodeElement element,
  ) {
    final protocol = context.select<EditorState, KoiCommandProtocol>(
      (state) => state.targetProtocol,
    );
    final type = switch (element.type.toUpperCase()) {
      'CODE128' => '128',
      'CODE39' => '39',
      'CODE93' => '93',
      'JAN13' => 'EAN13',
      'JAN8' => 'EAN8',
      '25' || 'I2OF5' => 'ITF',
      'CODA' => 'CODABAR',
      final value => value,
    };
    final rotationChoices = protocol == KoiCommandProtocol.cpcl
        ? const [0, 90]
        : const [0, 90, 180, 270];
    final showWide =
        protocol == KoiCommandProtocol.tspl ||
        const {'39', 'ITF', 'CODABAR'}.contains(type);
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            '绝对定位条形码 (Positioned Barcode)',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          const SizedBox(height: 16),

          DropdownButtonFormField<String>(
            key: ValueKey(type),
            isExpanded: true,
            initialValue: _barcodeTypes.containsKey(type) ? type : null,
            decoration: const InputDecoration(labelText: '定位条码格式'),
            items: [
              for (final entry in _barcodeTypes.entries)
                DropdownMenuItem(
                  value: entry.key,
                  child: Text(entry.value, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (value) {
              if (value != null) {
                update(context, elementId, element.copyWith(type: value));
              }
            },
          ),
          const SizedBox(height: 8),
          DataBindingField(
            text: element.data,
            allowExpression: false,
            onUpdate: (val) {
              update(context, elementId, element.copyWith(data: val));
            },
          ),
          const SizedBox(height: 16),

          Row(
            children: [
              Expanded(
                child: _buildNumberField(
                  label: 'X 坐标',
                  value: element.x,
                  onChanged: (v) =>
                      update(context, elementId, element.copyWith(x: v)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildNumberField(
                  label: 'Y 坐标',
                  value: element.y,
                  onChanged: (v) =>
                      update(context, elementId, element.copyWith(y: v)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          if (protocol == KoiCommandProtocol.zpl)
            Material(
              type: MaterialType.transparency,
              child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('继承标签默认条码高度'),
                value: element.inheritZplHeight,
                onChanged: (enabled) => update(
                  context,
                  elementId,
                  element.copyWith(inheritZplHeight: enabled),
                ),
              ),
            ),
          if (protocol != KoiCommandProtocol.zpl || !element.inheritZplHeight)
            _buildNumberField(
              label: '高度 (点数)',
              value: element.height,
              onChanged: (v) =>
                  update(context, elementId, element.copyWith(height: v)),
            ),
          const SizedBox(height: 8),
          DropdownButtonFormField<int>(
            key: ValueKey((protocol, element.rotation)),
            isExpanded: true,
            initialValue: rotationChoices.contains(element.rotation)
                ? element.rotation
                : null,
            decoration: const InputDecoration(labelText: '定位条码旋转角度'),
            items: [
              for (final angle in rotationChoices)
                DropdownMenuItem(value: angle, child: Text('$angle°')),
            ],
            onChanged: (value) {
              if (value != null) {
                update(context, elementId, element.copyWith(rotation: value));
              }
            },
          ),
          const SizedBox(height: 8),
          _buildNumberField(
            label: '窄条宽度（点）',
            value: element.narrow,
            onChanged: (value) =>
                update(context, elementId, element.copyWith(narrow: value)),
          ),
          if (protocol == KoiCommandProtocol.tspl)
            if (KoiTsplRenderer.barcodeNarrowLimit(type) case final int limit)
              Text(
                '$type 窄条宽度范围为 1–$limit 点',
                style: element.narrow > limit || element.narrow < 1
                    ? TextStyle(color: Theme.of(context).colorScheme.error)
                    : null,
              ),
          if (showWide) ...[
            const SizedBox(height: 8),
            _buildNumberField(
              label: '宽条宽度（点）',
              value: protocol == KoiCommandProtocol.tspl
                  ? KoiTsplRenderer.barcodeWideDots(element)
                  : element.wide,
              onChanged: (value) =>
                  update(context, elementId, element.copyWith(wide: value)),
            ),
          ],
          if (protocol == KoiCommandProtocol.tspl)
            DropdownButtonFormField<int>(
              key: ValueKey(('hri', element.readable)),
              isExpanded: true,
              initialValue: element.readable >= 0 && element.readable <= 3
                  ? element.readable
                  : null,
              decoration: const InputDecoration(labelText: '定位条码可读文字'),
              items: const [
                DropdownMenuItem(value: 0, child: Text('隐藏')),
                DropdownMenuItem(value: 1, child: Text('靠左')),
                DropdownMenuItem(value: 2, child: Text('居中')),
                DropdownMenuItem(value: 3, child: Text('靠右')),
              ],
              onChanged: (value) {
                if (value != null) {
                  update(context, elementId, element.copyWith(readable: value));
                }
              },
            )
          else
            Material(
              type: MaterialType.transparency,
              child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('显示可读文字'),
                value: element.readable != 0,
                onChanged: (enabled) => update(
                  context,
                  elementId,
                  element.copyWith(readable: enabled ? 1 : 0),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildNumberField({
    required String label,
    required int value,
    required void Function(int) onChanged,
  }) {
    return SyncedTextField(
      initialValue: value.toString(),
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      onChanged: (v) {
        final parsed = int.tryParse(v);
        if (parsed != null) {
          onChanged(parsed);
        }
      },
    );
  }
}
