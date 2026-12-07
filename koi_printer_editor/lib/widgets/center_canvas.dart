import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/state/editor_command.dart';
import 'package:koi_printer_editor/state/editor_state.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class CenterCanvas extends StatelessWidget {
  const CenterCanvas({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<EditorState>();

    if (state.isPreviewMode) {
      final document = state.document;
      if (state.targetProtocol == KoiCommandProtocol.zpl &&
          document is KoiLabelDocument) {
        return _ZplLabelPreview(
          document: document,
          data: state.mockData,
          bindingDiagnostics: state.manifest.bindingErrors,
          paperWidthPx: state.paperWidthPx,
        );
      }
      try {
        const engine = KoiTemplateEngine(allowUnresolved: true);
        final expansion = engine.expand(document, state.mockData);
        final expanded = expansion.document;
        final result = KoiPrinterFactory.createRenderer(state.targetProtocol)
            .render(expanded);
        return _buildPreview(
          document: expanded,
          diagnostics: [
            ...state.manifest.bindingErrors,
            ...expansion.diagnostics,
            ...result.diagnostics,
          ],
          paperWidthPx: state.paperWidthPx,
          protocol: state.targetProtocol,
        );
      } on Object catch (error) {
        return Center(child: Text('预览错误: $error'));
      }
    }
    return Container(
      color: Colors.grey[200],
      alignment: Alignment.topCenter,
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: SingleChildScrollView(
        child: state.elements.isEmpty && !state.isModeExplicitlySet
            ? _buildEmptySelector(context, state)
            : (state.isTicketMode
                  ? _buildTicketContent(context, state)
                  : _buildLabelContent(context, state)),
      ),
    );
  }

  Widget _buildEmptySelector(BuildContext context, EditorState state) {
    return Container(
      width: 400,
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          const Icon(Icons.print, size: 64, color: Colors.blueGrey),
          const SizedBox(height: 24),
          const Text(
            '创建新打印模板',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            '请选择您要设计的打印布局模式。注意，模式一旦选择，在添加组件后不可随意更改。',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey),
          ),
          const SizedBox(height: 32),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () {
                    // 默认就是 ticket mode，这里不用做操作，或者直接加一个文本组件
                    state.setExplicitLabelMode(false);
                  },
                  icon: const Icon(Icons.receipt_long),
                  label: const Text(
                    '小票模式\n(流式排版)',
                    textAlign: TextAlign.center,
                  ),
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () {
                    state.setExplicitLabelMode(true);
                  },
                  icon: const Icon(Icons.label),
                  label: const Text(
                    '标签模式\n(绝对定位)',
                    textAlign: TextAlign.center,
                  ),
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    backgroundColor: Colors.blue.shade50,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTicketContent(BuildContext context, EditorState state) {
    final elements = state.elements;
    return Container(
      width: state.paperWidthPx + 24, // UI 增加留白，让物理纸张宽度不受影响
      constraints: const BoxConstraints(minHeight: 500),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      child: ReorderableListView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: elements.length,
        onReorderItem: (oldIndex, newIndex) {
          context.read<EditorState>().execute(
            ReorderElementsCommand(
              oldIndex: oldIndex,
              // ReorderElementsCommand 保留原有的原始索引约定。
              newIndex: newIndex > oldIndex ? newIndex + 1 : newIndex,
            ),
          );
        },
        itemBuilder: (context, index) {
          final editorElement = elements[index];
          return _EditableElementWrap(
            key: ValueKey(editorElement.id),
            element: editorElement,
            isSelected: state.selectedElementId == editorElement.id,
            onSelect: () =>
                context.read<EditorState>().selectElement(editorElement.id),
            onDelete: () {
              context.read<EditorState>().execute(
                RemoveElementCommand(editorElement.id),
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildLabelContent(BuildContext context, EditorState state) {
    final scale = state.labelScale; // 编辑器放大系数：1 dot = scale px，避免元素过小无法点击
    double labelWidth = 400;
    double labelHeight = 300;

    for (final e in state.elements) {
      if (e.element is KoiLabelSetupElement) {
        final setup = e.element as KoiLabelSetupElement;
        final dotsW = setup.widthMm / 25.4 * setup.dpi;
        final dotsH = setup.heightMm / 25.4 * setup.dpi;
        labelWidth = dotsW * scale;
        labelHeight = dotsH * scale;
        break;
      }
    }

    return Stack(
      children: [
        Container(
          width: labelWidth,
          height: labelHeight,
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: Colors.grey.shade300),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.1),
                blurRadius: 4,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: state.elements.map((editorElement) {
              return _EditableLabelElementWrap(
                key: ValueKey(editorElement.id),
                element: editorElement,
                isSelected: state.selectedElementId == editorElement.id,
                scale: scale,
                onSelect: () =>
                    context.read<EditorState>().selectElement(editorElement.id),
                onDelete: () {
                  context.read<EditorState>().execute(
                    RemoveElementCommand(editorElement.id),
                  );
                },
              );
            }).toList(),
          ),
        ),
        Positioned(
          right: 16,
          top: 16,
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.1),
                  blurRadius: 4,
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.zoom_out, size: 20),
                  onPressed: () => context.read<EditorState>().zoomOut(),
                  tooltip: '缩小',
                ),
                Text(
                  '${(scale * 100).toInt()}%',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.zoom_in, size: 20),
                  onPressed: () => context.read<EditorState>().zoomIn(),
                  tooltip: '放大',
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

Widget _buildPreview({
  required KoiPrintDocument? document,
  required List<KoiDiagnostic> diagnostics,
  required double paperWidthPx,
  required KoiCommandProtocol protocol,
}) => SingleChildScrollView(
  child: Column(
    children: [
      for (final diagnostic in diagnostics)
        Text(
          diagnostic.toString(),
          style: const TextStyle(color: Colors.red),
        ),
      if (document != null)
        IgnorePointer(
          child: KoiPreviewRenderer.build(
            document: document,
            paperWidthPx: paperWidthPx,
            fontFamily: koiPrintingFontFamily,
            labelProtocol: protocol,
          ),
        ),
    ],
  ),
);

typedef _ZplPreviewResult = ({
  KoiLabelDocument? document,
  List<KoiDiagnostic> diagnostics,
});

class _ZplLabelPreview extends StatefulWidget {
  const _ZplLabelPreview({
    required this.document,
    required this.data,
    required this.bindingDiagnostics,
    required this.paperWidthPx,
  });

  final KoiLabelDocument document;
  final Map<String, dynamic> data;
  final List<KoiDiagnostic> bindingDiagnostics;
  final double paperWidthPx;

  @override
  State<_ZplLabelPreview> createState() => _ZplLabelPreviewState();
}

class _ZplLabelPreviewState extends State<_ZplLabelPreview> {
  late Future<_ZplPreviewResult> _preview;

  @override
  void initState() {
    super.initState();
    _preview = _prepare();
  }

  @override
  void didUpdateWidget(_ZplLabelPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.document, widget.document) ||
        !identical(oldWidget.data, widget.data)) {
      _preview = _prepare();
    }
  }

  Future<_ZplPreviewResult> _prepare() async {
    const engine = KoiTemplateEngine(allowUnresolved: true);
    const renderer = KoiZplRenderer();
    final expansion = engine.expand(widget.document, widget.data);
    final diagnostics = [...expansion.diagnostics];
    if (diagnostics.any((diagnostic) => diagnostic.isError)) {
      return (document: null, diagnostics: diagnostics);
    }
    final expanded = expansion.document as KoiLabelDocument;
    diagnostics.addAll(renderer.validate(expanded, hostText: true));
    if (diagnostics.any((diagnostic) => diagnostic.isError)) {
      return (document: null, diagnostics: diagnostics);
    }
    try {
      final document = await koiPrepareZplLabel(expanded);
      final result = renderer.render(document);
      diagnostics.addAll(result.diagnostics);
      return (
        document: result.isValid ? document : null,
        diagnostics: diagnostics,
      );
    } on KoiZplPreparationException catch (error) {
      return (document: null, diagnostics: [...diagnostics, error.diagnostic]);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_ZplPreviewResult>(
    future: _preview,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.hasError) {
        return Center(child: Text('预览错误: ${snapshot.error}'));
      }
      final result = snapshot.requireData;
      return _buildPreview(
        document: result.document,
        diagnostics: [...widget.bindingDiagnostics, ...result.diagnostics],
        paperWidthPx: widget.paperWidthPx,
        protocol: KoiCommandProtocol.zpl,
      );
    },
  );
}

class _EditableElementWrap extends StatelessWidget {
  const _EditableElementWrap({
    required this.element,
    required this.isSelected,
    required this.onSelect,
    required this.onDelete,
    super.key,
  });

  final EditorElement element;
  final bool isSelected;
  final VoidCallback onSelect;
  final VoidCallback onDelete;

  KoiPrintElement _processEditMode(
    KoiPrintElement e,
    List<KoiTemplateField> fields,
  ) => e.mapText((text) {
    var value = text;
    for (final field in fields) {
      value = value.replaceAll('{{${field.key}}}', '<${field.label}>');
    }
    return value;
  });

  @override
  Widget build(BuildContext context) {
    final state = context.watch<EditorState>();

    final processed =
        _processEditMode(element.element, state.schema) as KoiTicketElement;
    final mockDoc = (state.document as KoiTicketDocument).copyWith(
      elements: [processed],
    );

    final renderWidget = KoiPreviewRenderer.build(
      document: mockDoc,
      paperWidthPx: state.paperWidthPx,
      fontFamily: koiPrintingFontFamily,
    );

    var child = renderWidget;

    if (element.element is KoiTicketForEachElement) {
      final forEachElement = element.element as KoiTicketForEachElement;
      child = DragTarget<KoiPrintElement>(
        onAcceptWithDetails: (details) {
          if (details.data is! KoiTicketElement) return;
          final ticketEl = details.data as KoiTicketElement;
          context.read<EditorState>().execute(
            AddElementCommand(
              EditorElement(
                id: DateTime.now().microsecondsSinceEpoch.toString(),
                element: ticketEl,
              ),
              parentId: element.id,
            ),
          );
        },
        builder: (context, candidateData, rejectedData) {
          final isHovering = candidateData.isNotEmpty;
          return Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              border: Border.all(
                color: isHovering ? Colors.blue : Colors.orange,
                width: isHovering ? 2 : 1,
              ),
              color: (isHovering ? Colors.blue : Colors.orange).withValues(
                alpha: 0.05,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '🔄 列表循环区域 (数组: ${forEachElement.listKey})',
                  style: TextStyle(
                    color: isHovering ? Colors.blue : Colors.orange,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Divider(color: isHovering ? Colors.blue : Colors.orange),
                ...forEachElement.templates.map((t) {
                  final mockInnerDoc = KoiTicketDocument(
                    elements: [
                      _processEditMode(t, state.schema) as KoiTicketElement,
                    ],
                  );
                  final innerRender = KoiPreviewRenderer.build(
                    document: mockInnerDoc,
                    paperWidthPx: state.paperWidthPx,
                    fontFamily: koiPrintingFontFamily,
                  );
                  if (innerRender is Container && innerRender.child is Column) {
                    final col = innerRender.child! as Column;
                    if (col.children.isNotEmpty) return col.children.first;
                  }
                  return innerRender;
                }),
                if (forEachElement.templates.isEmpty || isHovering)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Center(
                      child: Text(
                        isHovering ? '松开以添加到循环区域' : '选中此区域，从左侧组件库添加或拖拽组件到这里',
                        style: TextStyle(
                          color: isHovering ? Colors.blue : Colors.grey,
                          fontSize: 12,
                          fontWeight: isHovering ? FontWeight.bold : null,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      );
    }

    // 编辑模式下依赖 _processEditMode 将 {{变量}} 替换为 <中文标签> 做视觉提示，
    // 因为无法直接侵入 KoiPreviewRenderer 内部修改单个字的底色。

    return GestureDetector(
      onTap: onSelect,
      child: Container(
        decoration: BoxDecoration(
          border: Border.all(
            color: isSelected ? Colors.blue : Colors.transparent,
            width: 2,
          ),
        ),
        child: Stack(
          children: [
            Padding(padding: const EdgeInsets.all(4), child: child),
            if (isSelected)
              Positioned(
                top: 0,
                right: 0,
                child: IconButton(
                  icon: const Icon(
                    Icons.delete_forever,
                    color: Colors.red,
                    size: 20,
                  ),
                  onPressed: onDelete,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _EditableLabelElementWrap extends StatefulWidget {
  const _EditableLabelElementWrap({
    required this.element,
    required this.isSelected,
    required this.scale,
    required this.onSelect,
    required this.onDelete,
    super.key,
  });

  final EditorElement element;
  final bool isSelected;
  final double scale;
  final VoidCallback onSelect;
  final VoidCallback onDelete;

  @override
  State<_EditableLabelElementWrap> createState() =>
      _EditableLabelElementWrapState();
}

class _EditableLabelElementWrapState extends State<_EditableLabelElementWrap> {
  KoiPrintElement? _dragStartElement;
  Offset _dragDelta = Offset.zero;

  KoiPrintElement _processEditMode(
    KoiPrintElement e,
    List<KoiTemplateField> fields,
  ) => e.mapText((text) {
    var value = text;
    for (final field in fields) {
      value = value.replaceAll('{{${field.key}}}', '<${field.label}>');
    }
    return value;
  });

  KoiLabelElement _moveElement(KoiLabelElement el, int dx, int dy) =>
      el.translated(dx, dy) as KoiLabelElement;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<EditorState>();
    final el = widget.element.element as KoiLabelElement;

    // 将文本占位符替换为 Schema 标签或模拟数据
    final processed = _processEditMode(el, state.schema) as KoiLabelElement;

    // 使用 KoiPreviewRenderer 的公共渲染方法
    final innerPositioned = KoiPreviewRenderer.renderPositionedElement(
      processed,
      Colors.black,
      widget.scale,
      document: state.document as KoiLabelDocument,
    );

    if (innerPositioned is! Positioned) {
      return const SizedBox.shrink();
    }

    return Positioned(
      left: innerPositioned.left,
      top: innerPositioned.top,
      width: innerPositioned.width,
      height: innerPositioned.height,
      child: GestureDetector(
        onTap: widget.onSelect,
        onPanStart: (details) {
          if (!widget.isSelected) widget.onSelect();
          _dragStartElement = widget.element.element;
          _dragDelta = Offset.zero;
        },
        onPanUpdate: (details) {
          if (_dragStartElement == null) return;
          _dragDelta += details.delta / widget.scale;
          final moved = _moveElement(
            _dragStartElement! as KoiLabelElement,
            _dragDelta.dx.round(),
            _dragDelta.dy.round(),
          );
          state.updateElementNoHistory(widget.element.id, moved);
        },
        onPanEnd: (details) {
          if (_dragStartElement != null) {
            final current = state.elements
                .firstWhere((e) => e.id == widget.element.id)
                .element;
            if (current != _dragStartElement) {
              // 仅在拖拽结束时创建历史撤销指令
              state.updateElementNoHistory(
                widget.element.id,
                _dragStartElement!,
              );
              state.execute(
                UpdateElementCommand(
                  elementId: widget.element.id,
                  oldElement: _dragStartElement!,
                  newElement: current,
                ),
              );
            }
            _dragStartElement = null;
          }
        },
        behavior: HitTestBehavior.opaque,
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(
              color: widget.isSelected ? Colors.blue : Colors.transparent,
              width: 2,
            ),
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              innerPositioned.child,

              if (widget.isSelected)
                Positioned(
                  top: 0,
                  right: 0,
                  child: Container(
                    decoration: const BoxDecoration(
                      color: Colors.white70,
                      shape: BoxShape.circle,
                    ),
                    child: IconButton(
                      icon: const Icon(
                        Icons.delete_forever,
                        color: Colors.red,
                        size: 20,
                      ),
                      onPressed: widget.onDelete,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
