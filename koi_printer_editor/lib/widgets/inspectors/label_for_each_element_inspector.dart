import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/state/editor_state.dart';
import 'package:koi_printer_editor/widgets/element_inspector_registry.dart';
import 'package:koi_printer_editor/widgets/utils/synced_text_field.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class LabelForEachElementInspector
    extends ElementInspectorBuilder<KoiLabelForEachElement> {
  @override
  Widget build(
    BuildContext context,
    String elementId,
    KoiLabelForEachElement element,
  ) {
    void updateChild(int index, KoiLabelElement? value) {
      final children = List.of(element.templates);
      if (value == null) {
        children.removeAt(index);
      } else {
        children[index] = value;
      }
      update(context, elementId, element.copyWith(templates: children));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                '数据循环 (Data Loop)',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: Colors.blue,
                ),
              ),
              const SizedBox(height: 12),
              SyncedTextField(
                key: ValueKey(elementId),
                initialValue: element.listKey,
                decoration: const InputDecoration(
                  labelText: '绑定的数组变量 (List Key)',
                  border: OutlineInputBorder(),
                ),
                onChanged: (val) =>
                    update(context, elementId, element.copyWith(listKey: val)),
              ),
              const SizedBox(height: 12),
              const Text(
                '从组件库添加循环内容。每一行使用相同坐标，如需逐张打印，请在循环末尾添加“触发打印”。',
                style: TextStyle(fontSize: 12),
              ),
              TextButton(
                onPressed: () =>
                    context.read<EditorState>().selectElement(null),
                child: const Text('退出循环，添加顶层组件'),
              ),
              for (var i = 0; i < element.templates.length; i++)
                Material(
                  type: MaterialType.transparency,
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text(
                      '${i + 1}. ${element.templates[i].runtimeType.toString().replaceAll('Koi', '').replaceAll('Element', '')}',
                    ),
                    children: [
                      InspectorRegistry.instance.buildInspector(
                        context,
                        elementId,
                        element.templates[i],
                        onUpdate: (child) =>
                            updateChild(i, child as KoiLabelElement),
                      ),
                      TextButton(
                        onPressed: () => updateChild(i, null),
                        child: const Text('删除循环子项'),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
