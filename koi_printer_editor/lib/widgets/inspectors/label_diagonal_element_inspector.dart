import 'package:flutter/services.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/widgets/element_inspector_registry.dart';
import 'package:koi_printer_editor/widgets/utils/synced_text_field.dart';
import 'package:material_ui/material_ui.dart';

class LabelDiagonalElementInspector
    extends ElementInspectorBuilder<KoiLabelDiagonalElement> {
  @override
  Widget build(
    BuildContext context,
    String elementId,
    KoiLabelDiagonalElement element,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: _buildNumberField(
                label: '起点 X',
                value: element.x,
                onChanged: (v) =>
                    update(context, elementId, element.copyWith(x: v)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _buildNumberField(
                label: '起点 Y',
                value: element.y,
                onChanged: (v) =>
                    update(context, elementId, element.copyWith(y: v)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: _buildNumberField(
                label: '终点 X',
                value: element.xEnd,
                onChanged: (v) =>
                    update(context, elementId, element.copyWith(xEnd: v)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _buildNumberField(
                label: '终点 Y',
                value: element.yEnd,
                onChanged: (v) =>
                    update(context, elementId, element.copyWith(yEnd: v)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _buildNumberField(
          label: '线条粗细',
          value: element.thickness,
          onChanged: (v) =>
              update(context, elementId, element.copyWith(thickness: v)),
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
