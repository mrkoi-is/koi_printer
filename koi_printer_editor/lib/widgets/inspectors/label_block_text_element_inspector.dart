import 'package:flutter/services.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/state/editor_state.dart';
import 'package:koi_printer_editor/widgets/element_inspector_registry.dart';
import 'package:koi_printer_editor/widgets/utils/data_binding_field.dart';
import 'package:koi_printer_editor/widgets/utils/synced_text_field.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class LabelBlockTextElementInspector
    extends ElementInspectorBuilder<KoiLabelBlockTextElement> {
  @override
  Widget build(
    BuildContext context,
    String elementId,
    KoiLabelBlockTextElement element,
  ) {
    final protocol = context.select<EditorState, KoiCommandProtocol>(
      (state) => state.targetProtocol,
    );
    final usesHostFont = protocol == KoiCommandProtocol.zpl;
    final supportsAlignment =
        protocol == KoiCommandProtocol.tspl || usesHostFont;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DataBindingField(
          text: element.text,
          onUpdate: (v) =>
              update(context, elementId, element.copyWith(text: v)),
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
        Row(
          children: [
            Expanded(
              child: _buildNumberField(
                label: '宽度',
                value: element.width,
                onChanged: (v) =>
                    update(context, elementId, element.copyWith(width: v)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _buildNumberField(
                label: '高度',
                value: element.height,
                onChanged: (v) =>
                    update(context, elementId, element.copyWith(height: v)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (!usesHostFont) ...[
          SyncedTextField(
            initialValue: element.font,
            decoration: const InputDecoration(
              labelText: '字体名称',
              border: OutlineInputBorder(),
            ),
            onChanged: (font) =>
                update(context, elementId, element.copyWith(font: font)),
          ),
          const SizedBox(height: 8),
        ],
        _choice(
          label: '段落旋转角度',
          value: element.rotation,
          options: const {0: '0°', 90: '90°', 180: '180°', 270: '270°'},
          onChanged: (rotation) =>
              update(context, elementId, element.copyWith(rotation: rotation)),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _buildNumberField(
                label: '横向倍率 (1–10)',
                value: element.xScale,
                minimum: 1,
                maximum: 10,
                onChanged: (scale) =>
                    update(context, elementId, element.copyWith(xScale: scale)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _buildNumberField(
                label: '纵向倍率 (1–10)',
                value: element.yScale,
                minimum: 1,
                maximum: 10,
                onChanged: (scale) =>
                    update(context, elementId, element.copyWith(yScale: scale)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _buildNumberField(
          label: '行距增量 (点)',
          value: element.space,
          minimum: usesHostFont ? 0 : -65535,
          maximum: usesHostFont ? 9999 : 65535,
          onChanged: (space) =>
              update(context, elementId, element.copyWith(space: space)),
        ),
        if (supportsAlignment) ...[
          const SizedBox(height: 8),
          _choice(
            label: '段落对齐',
            value: element.align,
            options: const {0: '左对齐', 1: '居中', 2: '右对齐', 3: '两端对齐'},
            onChanged: (align) =>
                update(context, elementId, element.copyWith(align: align)),
          ),
          Material(
            type: MaterialType.transparency,
            child: CheckboxListTile(
              title: const Text('缩小字号以适应区域'),
              contentPadding: EdgeInsets.zero,
              value: element.fit == 1,
              onChanged: (fit) => update(
                context,
                elementId,
                element.copyWith(fit: fit == true ? 1 : 0),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _choice({
    required String label,
    required int value,
    required Map<int, String> options,
    required ValueChanged<int> onChanged,
  }) => DropdownButtonFormField<int>(
    key: ValueKey((label, value)),
    initialValue: options.containsKey(value) ? value : null,
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
    ),
    items: [
      for (final entry in options.entries)
        DropdownMenuItem(value: entry.key, child: Text(entry.value)),
    ],
    onChanged: (choice) {
      if (choice != null) onChanged(choice);
    },
  );

  Widget _buildNumberField({
    required String label,
    required int value,
    required void Function(int) onChanged,
    int minimum = 0,
    int? maximum,
  }) {
    return SyncedTextField(
      initialValue: value.toString(),
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      keyboardType: TextInputType.numberWithOptions(signed: minimum < 0),
      inputFormatters: minimum < 0
          ? null
          : [FilteringTextInputFormatter.digitsOnly],
      onChanged: (v) {
        final parsed = int.tryParse(v);
        if (parsed != null &&
            parsed >= minimum &&
            (maximum == null || parsed <= maximum)) {
          onChanged(parsed);
        }
      },
    );
  }
}
