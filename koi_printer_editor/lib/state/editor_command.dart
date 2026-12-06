import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:koi_printer_editor/state/editor_state.dart';

sealed class EditorCommand {
  void execute(EditorState state);
}

class AddElementCommand extends EditorCommand {
  AddElementCommand(this.element, {this.index, this.parentId});

  final EditorElement element;
  final int? index;
  final String? parentId;

  @override
  void execute(EditorState state) {
    final elements = List<EditorElement>.from(state.elements);

    void insert<T>(List<T> items, T child) {
      final at = index;
      items.insert(
        at != null && at >= 0 && at <= items.length ? at : items.length,
        child,
      );
    }

    if (parentId == null) {
      insert(elements, element);
    } else {
      final at = elements.indexWhere((e) => e.id == parentId);
      if (at < 0) return;
      final parent = elements[at].element;
      final child = element.element;
      if (parent is KoiTicketForEachElement && child is KoiTicketElement) {
        final templates = List.of(parent.templates);
        insert(templates, child);
        elements[at] = elements[at].copyWith(
          element: parent.copyWith(templates: templates),
        );
      } else if (parent is KoiLabelForEachElement && child is KoiLabelElement) {
        final templates = List.of(parent.templates);
        insert(templates, child);
        elements[at] = elements[at].copyWith(
          element: parent.copyWith(templates: templates),
        );
      } else {
        return;
      }
    }

    state.updateElements(elements);
    // 选中仍然保留到容器（因为子元素没有 ID 追踪，这是一个简化版实现）
    state.selectElement(parentId ?? element.id);
  }
}

class RemoveElementCommand extends EditorCommand {
  RemoveElementCommand(this.elementId);

  final String elementId;

  @override
  void execute(EditorState state) {
    final elements = List<EditorElement>.from(state.elements);
    final removedIndex = elements.indexWhere((e) => e.id == elementId);
    if (removedIndex != -1) {
      elements.removeAt(removedIndex);
      state.updateElements(elements);
      if (state.selectedElementId == elementId) {
        state.selectElement(null);
      }
    }
  }
}

class UpdateElementCommand extends EditorCommand {
  UpdateElementCommand({
    required this.elementId,
    required this.oldElement,
    required this.newElement,
  });

  final String elementId;
  final KoiPrintElement oldElement;
  final KoiPrintElement newElement;

  @override
  void execute(EditorState state) {
    _replace(state, newElement);
  }

  void _replace(EditorState state, KoiPrintElement replacement) {
    final elements = List<EditorElement>.from(state.elements);
    final index = elements.indexWhere((e) => e.id == elementId);
    if (index != -1) {
      elements[index] = elements[index].copyWith(element: replacement);
      state.updateElements(elements);
    }
  }
}

class ReorderElementsCommand extends EditorCommand {
  ReorderElementsCommand({required this.oldIndex, required this.newIndex});

  final int oldIndex;
  final int newIndex;

  @override
  void execute(EditorState state) {
    _move(state, oldIndex, newIndex);
  }

  void _move(EditorState state, int from, int to) {
    final elements = List<EditorElement>.from(state.elements);
    final element = elements.removeAt(from);
    var target = to;
    if (from < to) target -= 1;
    elements.insert(target, element);
    state.updateElements(elements);
  }
}
