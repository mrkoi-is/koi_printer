import 'package:flutter/services.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/state/editor_state.dart';
import 'package:koi_printer_editor/widgets/element_inspector_registry.dart';
import 'package:koi_printer_editor/widgets/utils/data_binding_field.dart';
import 'package:koi_printer_editor/widgets/utils/synced_text_field.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class PositionedQrCodeElementInspector
    extends ElementInspectorBuilder<KoiPositionedQrCodeElement> {
  @override
  Widget build(
    BuildContext context,
    String elementId,
    KoiPositionedQrCodeElement element,
  ) {
    final protocol = context.select<EditorState, KoiCommandProtocol>(
      (state) => state.targetProtocol,
    );
    final rotations = protocol == KoiCommandProtocol.cpcl
        ? const [0, 90]
        : const [0, 90, 180, 270];
    const corrections = ['L', 'M', 'Q', 'H'];
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            '绝对定位二维码 (Positioned QR Code)',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          const SizedBox(height: 16),

          DataBindingField(
            text: element.data,
            allowExpression: false,
            staticMaxLines: protocol == KoiCommandProtocol.tspl ? 3 : 1,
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

          _buildNumberField(
            label: '单元格大小 (模块宽度)',
            value: element.cellSize,
            onChanged: (v) =>
                update(context, elementId, element.copyWith(cellSize: v)),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            key: ValueKey(element.eccLevel),
            initialValue: corrections.contains(element.eccLevel)
                ? element.eccLevel
                : null,
            decoration: const InputDecoration(labelText: '纠错等级'),
            items: [
              for (final correction in corrections)
                DropdownMenuItem(value: correction, child: Text(correction)),
            ],
            onChanged: (value) {
              if (value != null) {
                update(context, elementId, element.copyWith(eccLevel: value));
              }
            },
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<int>(
            key: ValueKey((protocol, element.rotation)),
            initialValue: rotations.contains(element.rotation)
                ? element.rotation
                : null,
            decoration: const InputDecoration(labelText: '旋转角度'),
            items: [
              for (final rotation in rotations)
                DropdownMenuItem(value: rotation, child: Text('$rotation°')),
            ],
            onChanged: (value) {
              if (value != null) {
                update(context, elementId, element.copyWith(rotation: value));
              }
            },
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
