import 'package:flutter/services.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/state/editor_state.dart';
import 'package:koi_printer_editor/widgets/element_inspector_registry.dart';
import 'package:koi_printer_editor/widgets/utils/data_binding_field.dart';
import 'package:koi_printer_editor/widgets/utils/synced_text_field.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// PDF417 条码属性编辑面板。
class LabelPdf417ElementInspector
    extends ElementInspectorBuilder<KoiLabelPdf417Element> {
  @override
  Widget build(
    BuildContext context,
    String elementId,
    KoiLabelPdf417Element element,
  ) {
    final protocol = context.select<EditorState, KoiCommandProtocol>(
      (state) => state.targetProtocol,
    );
    final rotations = protocol == KoiCommandProtocol.cpcl
        ? const [0, 90]
        : const [0, 90, 180, 270];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildNumberField(
          label: 'X 坐标',
          value: element.x,
          onChanged: (v) => update(context, elementId, element.copyWith(x: v)),
        ),
        const SizedBox(height: 8),
        _buildNumberField(
          label: 'Y 坐标',
          value: element.y,
          onChanged: (v) => update(context, elementId, element.copyWith(y: v)),
        ),
        const SizedBox(height: 8),
        if (protocol != KoiCommandProtocol.cpcl) ...[
          _buildNumberField(
            label: '宽度',
            value: element.width,
            onChanged: (v) =>
                update(context, elementId, element.copyWith(width: v)),
          ),
          const SizedBox(height: 8),
          _buildNumberField(
            label: '高度',
            value: element.height,
            onChanged: (v) =>
                update(context, elementId, element.copyWith(height: v)),
          ),
          const SizedBox(height: 8),
        ],
        DropdownButtonFormField<int>(
          key: ValueKey((protocol, element.rotation)),
          initialValue: rotations.contains(element.rotation)
              ? element.rotation
              : null,
          decoration: const InputDecoration(labelText: 'PDF417 旋转角度'),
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
        const SizedBox(height: 8),
        _buildNumberField(
          label: '纠错等级 (0-8)',
          value: element.errorLevel,
          onChanged: (v) =>
              update(context, elementId, element.copyWith(errorLevel: v)),
        ),
        const SizedBox(height: 8),
        _buildNumberField(
          label: '列数 (1-30)',
          value: element.columns,
          onChanged: (v) =>
              update(context, elementId, element.copyWith(columns: v)),
        ),
        const SizedBox(height: 8),
        _buildNumberField(
          label: '行数 (0 为自动)',
          value: element.rows,
          onChanged: (v) =>
              update(context, elementId, element.copyWith(rows: v)),
        ),
        const SizedBox(height: 8),
        if (protocol == KoiCommandProtocol.tspl ||
            protocol == KoiCommandProtocol.cpcl) ...[
          SyncedTextField(
            initialValue: element.option,
            decoration: InputDecoration(
              labelText: protocol == KoiCommandProtocol.cpcl
                  ? 'CPCL PDF417 选项'
                  : 'TSPL PDF417 选项',
              hintText: protocol == KoiCommandProtocol.cpcl
                  ? 'XD3,YD7,B1'
                  : null,
              border: const OutlineInputBorder(),
            ),
            onChanged: (value) => update(
              context,
              elementId,
              element.copyWith(option: value),
            ),
          ),
          const SizedBox(height: 8),
        ],
        DataBindingField(
          text: element.data,
          allowExpression: false,
          staticMaxLines: protocol == KoiCommandProtocol.zpl ? 1 : 3,
          onUpdate: (v) =>
              update(context, elementId, element.copyWith(data: v)),
        ),
      ],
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
      ),
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      onChanged: (v) {
        final parsed = int.tryParse(v);
        if (parsed != null) onChanged(parsed);
      },
    );
  }
}
