import 'package:flutter/services.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/state/editor_state.dart';
import 'package:koi_printer_editor/widgets/element_inspector_registry.dart';
import 'package:koi_printer_editor/widgets/utils/data_binding_field.dart';
import 'package:koi_printer_editor/widgets/utils/synced_text_field.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class PositionedTextElementInspector
    extends ElementInspectorBuilder<KoiPositionedTextElement> {
  @override
  Widget build(
    BuildContext context,
    String elementId,
    KoiPositionedTextElement element,
  ) {
    final state = context.watch<EditorState>();
    final tspl = state.targetProtocol == KoiCommandProtocol.tspl;
    void save(KoiPositionedTextElement value) =>
        update(context, elementId, value);

    KoiTsplDeviceExpression? expression;
    String? problem;
    if (element.tsplDeviceExpression) {
      try {
        expression = KoiTsplDeviceExpression.parse(element.text);
      } on FormatException catch (error) {
        problem = error.message;
      }
    }
    return Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          const Text(
            '绝对定位文本 (Positioned Text)',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          if (tspl || element.tsplDeviceExpression)
            SwitchListTile(
              title: const Text('TSPL 设备变量'),
              subtitle: tspl ? null : const Text('请切换回 TSPL 或关闭设备变量模式'),
              value: element.tsplDeviceExpression,
              contentPadding: EdgeInsets.zero,
              onChanged: (value) =>
                  save(element.copyWith(tsplDeviceExpression: value)),
            ),
          if (element.tsplDeviceExpression) ...[
            SyncedTextField(
              initialValue: element.text,
              decoration: InputDecoration(
                labelText: '设备变量表达式',
                hintText: '"Label " + @1',
                helperText:
                    '计数器 @0 至 @60 依赖固件。TSPL2 时钟支持 '
                    '@YEAR、@MONTH、@DATE、@DAY、@HOUR、@MINUTE、@SECOND。'
                    r'设备信息可用 @LABEL、_MODEL$、_SERIAL$、_VERSION$。',
                helperMaxLines: 8,
                errorText: problem,
                errorMaxLines: 3,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (value) => save(element.copyWith(text: value)),
            ),
            if (tspl && expression != null)
              for (final index in expression.references)
                SyncedTextField(
                  key: ValueKey('tspl-preview-$index'),
                  initialValue: state.tsplPreviewValues[index],
                  decoration: InputDecoration(
                    labelText: '$index 模拟值',
                    helperText: '仅用于预览，留空表示未知',
                    errorText: KoiTsplDeviceExpression.simulationError(
                      index,
                      state.tsplPreviewValues[index],
                    ),
                    border: const OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: state.tsplPreviewValues.containsKey(index)
                        ? IconButton(
                            tooltip: '清除 $index 模拟值',
                            icon: const Icon(Icons.clear),
                            onPressed: () =>
                                state.setTsplPreviewValue(index, ''),
                          )
                        : null,
                  ),
                  onChanged: (value) => state.setTsplPreviewValue(index, value),
                ),
          ] else
            DataBindingField(
              text: element.text,
              onUpdate: (value) => save(element.copyWith(text: value)),
            ),
          if (tspl)
            SyncedTextField(
              initialValue: element.font,
              decoration: const InputDecoration(
                labelText: '字体名称',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (value) => save(element.copyWith(font: value)),
            ),
          Row(
            spacing: 12,
            children: [
              _number(
                'X 坐标 (dot)',
                element.x,
                (v) => save(element.copyWith(x: v)),
              ),
              _number(
                'Y 坐标 (dot)',
                element.y,
                (v) => save(element.copyWith(y: v)),
              ),
            ],
          ),
          Row(
            spacing: 12,
            children: [
              _number(
                '横向倍宽 (1-10)',
                element.xScale,
                (v) => save(element.copyWith(xScale: v)),
                scale: true,
              ),
              _number(
                '纵向倍高 (1-10)',
                element.yScale,
                (v) => save(element.copyWith(yScale: v)),
                scale: true,
              ),
            ],
          ),
          if (tspl)
            DropdownButtonFormField<int>(
              initialValue: const [0, 90, 180, 270].contains(element.rotation)
                  ? element.rotation
                  : null,
              decoration: const InputDecoration(
                labelText: '旋转角度',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: [
                for (final angle in [0, 90, 180, 270])
                  DropdownMenuItem(value: angle, child: Text('$angle°')),
              ],
              onChanged: (value) {
                if (value != null) save(element.copyWith(rotation: value));
              },
            ),
          if (tspl || element.tsplAlignment != null)
            DropdownButtonFormField<int>(
              initialValue:
                  const [null, 0, 1, 2, 3].contains(element.tsplAlignment)
                  ? element.tsplAlignment ?? -1
                  : null,
              decoration: InputDecoration(
                labelText: 'TSPL 文本对齐',
                helperText: tspl ? null : '请切换回 TSPL 或省略对齐',
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              items: const [
                DropdownMenuItem(value: -1, child: Text('省略对齐')),
                DropdownMenuItem(value: 0, child: Text('默认左对齐 (0)')),
                DropdownMenuItem(value: 1, child: Text('左对齐 (1)')),
                DropdownMenuItem(value: 2, child: Text('居中 (2)')),
                DropdownMenuItem(value: 3, child: Text('右对齐 (3)')),
              ],
              onChanged: (value) => save(
                element.copyWith(tsplAlignment: value == -1 ? null : value),
              ),
            ),
          SwitchListTile(
            title: const Text('加粗显示', style: TextStyle(fontSize: 14)),
            value: element.bold,
            contentPadding: EdgeInsets.zero,
            onChanged: (value) => save(element.copyWith(bold: value)),
          ),
        ],
      ),
    );
  }

  Widget _number(
    String label,
    int value,
    ValueChanged<int> onChanged, {
    bool scale = false,
  }) => Expanded(
    child: SyncedTextField(
      initialValue: '$value',
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
      onChanged: (val) {
        final n = int.tryParse(val);
        if (n != null && (!scale || n >= 1 && n <= 10)) onChanged(n);
      },
    ),
  );
}
