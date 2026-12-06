import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/state/editor_command.dart';
import 'package:koi_printer_editor/state/editor_state.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

abstract class ElementInspectorBuilder<T extends KoiPrintElement> {
  Widget build(BuildContext context, String elementId, T element);

  /// 封装便捷的更新钩子。从 EditorState 获取最新元素作为 oldElement，
  /// 避免闭包捕获的过期引用导致 Undo 链断裂。
  void update(BuildContext context, String elementId, T newElement) {
    final nested = context.getInheritedWidgetOfExactType<_NestedInspector>();
    if (nested != null) {
      nested.onUpdate(newElement);
      return;
    }
    final state = context.read<EditorState>();
    final current = state.elements.where((e) => e.id == elementId).firstOrNull;
    if (current == null) return;
    state.execute(
      UpdateElementCommand(
        elementId: elementId,
        oldElement: current.element,
        newElement: newElement,
      ),
    );
  }
}

// A loop child has no independent manifest ID. Write changes through the
// parent's inspector so the whole loop is one undoable document element.
class _NestedInspector extends InheritedWidget {
  const _NestedInspector({required this.onUpdate, required super.child});
  final ValueChanged<KoiPrintElement> onUpdate;

  @override
  bool updateShouldNotify(_NestedInspector oldWidget) => false;
}

class InspectorRegistry {
  InspectorRegistry._();

  static final InspectorRegistry instance = InspectorRegistry._();

  final Map<Type, Widget Function(BuildContext, String, KoiPrintElement)>
  _builders = {};
  bool _initialized = false;

  void register<T extends KoiPrintElement>(ElementInspectorBuilder<T> builder) {
    _builders[T] = (context, elementId, element) =>
        builder.build(context, elementId, element as T);
  }

  /// 确保注册只执行一次，防止热重载时重复创建 Builder 实例。
  void ensureInitialized(void Function(InspectorRegistry r) registerFn) {
    if (_initialized) return;
    _initialized = true;
    registerFn(this);
  }

  Widget buildInspector(
    BuildContext context,
    String elementId,
    KoiPrintElement element, {
    ValueChanged<KoiPrintElement>? onUpdate,
  }) {
    final builder = _builders[element.runtimeType];
    if (builder != null) {
      if (onUpdate != null) {
        return _NestedInspector(
          onUpdate: onUpdate,
          child: Builder(builder: (ctx) => builder(ctx, elementId, element)),
        );
      }
      return builder(context, elementId, element);
    }
    return const Padding(
      padding: EdgeInsets.all(16),
      child: Text('暂无可用属性配置', style: TextStyle(color: Colors.grey)),
    );
  }
}
