import 'package:flutter/foundation.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/services/template_repository.dart';
import 'package:koi_printer_editor/state/editor_command.dart';
import 'package:koi_printer_editor/state/mixins/editor_schema_mixin.dart';

class _EditorSnapshot {
  _EditorSnapshot(this.manifest, this.selection);
  final KoiTemplateManifest manifest;
  final String? selection;
}

class EditorElement {
  EditorElement({required this.id, required this.element});
  final String id;
  final KoiPrintElement element;
  EditorElement copyWith({String? id, KoiPrintElement? element}) =>
      EditorElement(id: id ?? this.id, element: element ?? this.element);
}

/// A complete manifest is the only persisted state. View state is separate.
class EditorState extends ChangeNotifier with EditorSchemaMixin {
  EditorState({
    List<EditorElement>? initialElements,
    KoiTemplateRepository? repository,
  }) : repository = repository ?? KoiLocalTemplateRepository() {
    final initial = initialElements ?? [];
    _manifest = KoiTemplateManifest(
      id: '',
      name: '',
      document: koiSnapshotDocument(_documentFor(initial, false)),
      elementIds: initial.map((e) => e.id).toList(),
    );
  }
  final KoiTemplateRepository repository;
  late KoiTemplateManifest _manifest;
  String? _selectedElementId;
  bool _explicitMode = false;
  KoiCommandProtocol _labelProtocol = KoiCommandProtocol.tspl;
  KoiPrinterProfile? _previewProfile;
  bool _rasterizeLabelChinese = false;

  // Ephemeral view state. Kept out of schema bindings, manifests and print jobs.
  Map<String, String> _tsplPreviewValues = const {};
  Map<String, String> get tsplPreviewValues => _tsplPreviewValues;

  void setTsplPreviewValue(String register, String value) {
    final next = {..._tsplPreviewValues};
    if (value.isEmpty) {
      next.remove(register);
    } else {
      next[register] = value;
    }
    _tsplPreviewValues = Map.unmodifiable(next);
    notifyListeners();
  }

  KoiCommandProtocol get targetProtocol =>
      isTicketMode ? KoiCommandProtocol.escPos : _labelProtocol;
  KoiPrinterProfile? get previewProfile {
    final profile = _previewProfile;
    return profile != null && profile.protocols.contains(targetProtocol)
        ? profile
        : null;
  }

  void setPreviewProfile(KoiPrinterProfile? profile) {
    if (identical(_previewProfile, profile)) return;
    if (profile?.id != _previewProfile?.id) _tsplPreviewValues = const {};
    _previewProfile = profile;
    notifyListeners();
  }

  bool get rasterizeLabelChinese =>
      _rasterizeLabelChinese &&
      (targetProtocol == KoiCommandProtocol.tspl ||
          targetProtocol == KoiCommandProtocol.cpcl);

  void setRasterizeLabelChinese(bool value) {
    if (_rasterizeLabelChinese == value) return;
    _rasterizeLabelChinese = value;
    notifyListeners();
  }

  void setTargetProtocol(KoiCommandProtocol value) {
    if (value == KoiCommandProtocol.escPos) return;
    if (value != _labelProtocol) _tsplPreviewValues = const {};
    _labelProtocol = value;
    notifyListeners();
  }

  double _labelScale = 1.5;
  double _ticketZoom = 1;
  final _undoStack = <_EditorSnapshot>[];
  final _redoStack = <_EditorSnapshot>[];

  static KoiPrintDocument _documentFor(List<EditorElement> items, bool label) {
    final effectiveLabel = items.isNotEmpty
        ? items.first.element is KoiLabelElement
        : label;
    if (items.any(
      (e) => effectiveLabel
          ? e.element is! KoiLabelElement
          : e.element is! KoiTicketElement,
    )) {
      throw const FormatException('Mixed ticket and label elements');
    }
    return effectiveLabel
        ? KoiLabelDocument(
            elements: items.map((e) => e.element as KoiLabelElement).toList(),
          )
        : KoiTicketDocument(
            elements: items.map((e) => e.element as KoiTicketElement).toList(),
          );
  }

  List<EditorElement> get elements {
    final source = switch (document) {
      final KoiTicketDocument d => d.elements,
      final KoiLabelDocument d => d.elements,
    };
    final ids = _manifest.resolvedElementIds;
    return List.unmodifiable([
      for (var i = 0; i < source.length; i++)
        EditorElement(id: ids[i], element: source[i]),
    ]);
  }

  KoiPrintDocument get document => _manifest.document;
  String get currentManifestId => _manifest.id;
  String get currentManifestName => _manifest.name;
  String get currentManifestCategory => _manifest.category;
  String get currentManifestDescription => _manifest.description;
  String get schemaEntity => _manifest.name;
  double get labelScale => _labelScale;
  bool get isTicketMode => document is KoiTicketDocument;
  bool get isModeExplicitlySet => _explicitMode;
  double get paperWidthPx => paperWidthFor(document);
  double paperWidthFor(KoiPrintDocument page) =>
      (page is KoiTicketDocument ? page.paperSize.widthMm : 80) *
      4.75 *
      _ticketZoom;
  String? get selectedElementId => _selectedElementId;
  EditorElement? get selectedElement =>
      elements.where((e) => e.id == _selectedElementId).firstOrNull;
  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;
  KoiTemplateManifest get manifest =>
      _manifest.copyWith(schema: schema, mockData: mockData);

  bool _isChanging = false;

  @override
  void notifyListeners() {
    if (!_isChanging) super.notifyListeners();
  }

  void _change(VoidCallback action) {
    if (isPreviewMode) return;
    if (_isChanging) {
      action();
      return;
    }
    final before = _EditorSnapshot(manifest, _selectedElementId);
    _isChanging = true;
    try {
      action();
    } on Object {
      _restore(before.manifest);
      _selectedElementId = before.selection;
      rethrow;
    } finally {
      _isChanging = false;
    }
    _undoStack.add(before);
    _redoStack.clear();
    notifyListeners();
  }

  void _restore(KoiTemplateManifest value) {
    if (isTicketMode != (value.document is KoiTicketDocument)) {
      _tsplPreviewValues = const {};
    }
    _manifest = value.copyWith(
      document: koiSnapshotDocument(value.document),
      elementIds: List.unmodifiable(value.resolvedElementIds),
      groups: List.unmodifiable(value.resolvedGroups),
    );
    initSchemaAndMock(value.schema, Map<String, dynamic>.from(value.mockData));
  }

  void zoomIn() {
    _labelScale = (_labelScale + .25).clamp(.5, 3);
    notifyListeners();
  }

  void zoomOut() {
    _labelScale = (_labelScale - .25).clamp(.5, 3);
    notifyListeners();
  }

  void setExplicitLabelMode(bool label) {
    if (elements.isNotEmpty || isPreviewMode) return;
    _change(() {
      _explicitMode = true;
      _tsplPreviewValues = const {};
      final items = label
          ? [
              EditorElement(
                id: 'setup',
                element: const KoiLabelSetupElement(widthMm: 40, heightMm: 30),
              ),
            ]
          : <EditorElement>[];
      _manifest = _manifest.copyWith(
        document: koiSnapshotDocument(_documentFor(items, label)),
        elementIds: items.map((e) => e.id).toList(),
      );
    });
  }

  /// Legacy view zoom API; physical paper is changed only by updatePaperSize.
  void updatePaperWidthPx(double value) {
    if (value <= 0) return;
    final width = document is KoiTicketDocument
        ? (document as KoiTicketDocument).paperSize.widthMm
        : 80;
    _ticketZoom = value / (width * 4.75);
    notifyListeners();
  }

  void updatePaperSize(KoiPaperSize size) {
    if (document case final KoiTicketDocument d) {
      _change(
        () => _manifest = _manifest.copyWith(
          document: d.copyWith(paperSize: size),
        ),
      );
    }
  }

  void initManifestIdentity(
    String id,
    String name,
    String category,
    String description,
  ) => _manifest = _manifest.copyWith(
    id: id,
    name: name,
    category: category,
    description: description,
  );
  void updateManifestMetadata({
    String? id,
    String? name,
    String? category,
    String? description,
    KoiCodePage? ticketCodePage,
  }) => _change(
    () => _manifest = _manifest.copyWith(
      id: id,
      name: name,
      category: category,
      description: description,
      document: switch (document) {
        final KoiTicketDocument ticket when ticketCodePage != null =>
          ticket.copyWith(codePage: ticketCodePage),
        final current => current,
      },
    ),
  );
  void loadTemplate(List<EditorElement> items) {
    final doc = _documentFor(items, !isTicketMode);
    _restore(
      _manifest.copyWith(
        document: doc,
        elementIds: items.map((e) => e.id).toList(),
        groups: [],
      ),
    );
    _tsplPreviewValues = const {};
    _undoStack.clear();
    _redoStack.clear();
    _selectedElementId = null;
    notifyListeners();
  }

  void loadManifest(KoiTemplateManifest value, [List<EditorElement>? ignored]) {
    // Normalize legacy indexed groups exactly once, before reordering.
    _restore(
      value.copyWith(
        elementIds: value.resolvedElementIds,
        groups: value.resolvedGroups,
      ),
    );
    _explicitMode = true;
    _tsplPreviewValues = const {};
    _undoStack.clear();
    _redoStack.clear();
    _selectedElementId = null;
    notifyListeners();
  }

  void updateElements(List<EditorElement> value) {
    _documentFor(value, !isTicketMode); // validate before changing any state
    final source = document;
    final next = switch (source) {
      KoiTicketDocument() => source.copyWith(
        elements: value.map((e) => e.element as KoiTicketElement).toList(),
      ),
      KoiLabelDocument() => source.copyWith(
        elements: value.map((e) => e.element as KoiLabelElement).toList(),
      ),
    };
    final ids = value.map((e) => e.id).toList();
    _manifest = _manifest.copyWith(
      document: koiSnapshotDocument(next),
      elementIds: List.unmodifiable(ids),
      groups: _manifest.resolvedGroups
          .map(
            (g) => KoiTemplateGroup(
              label: g.label,
              elementIds: g.elementIds.where(ids.contains).toList(),
            ),
          )
          .toList(),
    );
    notifyListeners();
  }

  void updateElementNoHistory(String id, KoiPrintElement value) =>
      updateElements(
        elements
            .map((e) => e.id == id ? e.copyWith(element: value) : e)
            .toList(),
      );
  void selectElement(String? id) {
    _selectedElementId = id;
    notifyListeners();
  }

  void execute(EditorCommand command) {
    if (!isPreviewMode) _change(() => command.execute(this));
  }

  void undo() {
    if (!canUndo || isPreviewMode) return;
    _redoStack.add(_EditorSnapshot(manifest, _selectedElementId));
    final value = _undoStack.removeLast();
    _restore(value.manifest);
    _selectedElementId = value.selection;
    notifyListeners();
  }

  void redo() {
    if (!canRedo || isPreviewMode) return;
    _undoStack.add(_EditorSnapshot(manifest, _selectedElementId));
    final value = _redoStack.removeLast();
    _restore(value.manifest);
    _selectedElementId = value.selection;
    notifyListeners();
  }

  @override
  void updateMockData(Map<String, dynamic> data) =>
      _change(() => super.updateMockData(data));
  @override
  void updateSchema(List<KoiTemplateField> schema) =>
      _change(() => super.updateSchema(schema));
  @override
  void addSchemaField(KoiTemplateField field) =>
      _change(() => super.addSchemaField(field));
  @override
  void updateSchemaField(int index, KoiTemplateField field) {
    if (index < 0 || index >= schema.length) return;
    _change(() {
      final old = schema[index].key;
      super.updateSchemaField(index, field);
      if (old != field.key) {
        updateElements(
          elements
              .map(
                (e) => e.copyWith(
                  element: e.element.renameBinding(
                    old,
                    field.key,
                    rootData: mockData,
                  ),
                ),
              )
              .toList(),
        );
        super.updateMockData(_renameDataPath(mockData, old, field.key));
      }
    });
  }

  @override
  void removeSchemaField(int index) =>
      _change(() => super.removeSchemaField(index));
}

Map<String, dynamic> _renameDataPath(
  Map<String, dynamic> source,
  String oldKey,
  String newKey,
) {
  Object? clone(Object? value) => switch (value) {
    Map() => value.map((key, value) => MapEntry(key as String, clone(value))),
    List() => value.map(clone).toList(),
    _ => value,
  };
  final data = clone(source)! as Map<String, dynamic>;
  final oldParts = oldKey.split('.');
  final newParts = newKey.split('.');
  Map<String, dynamic>? parent(List<String> parts, {bool create = false}) {
    var node = data;
    for (final part in parts.take(parts.length - 1)) {
      if (!node.containsKey(part)) {
        if (!create) return null;
        node[part] = <String, dynamic>{};
      }
      if (node[part] is! Map<String, dynamic>) {
        if (!create) return null;
        throw FormatException('Cannot rename into non-object path: $newKey');
      }
      node = node[part] as Map<String, dynamic>;
    }
    return node;
  }

  final from = parent(oldParts);
  if (from == null || !from.containsKey(oldParts.last)) return data;
  if (oldKey.startsWith('$newKey.') || newKey.startsWith('$oldKey.')) {
    throw const FormatException('Overlapping field paths cannot be renamed');
  }
  final to = parent(newParts, create: true)!;
  if (to.containsKey(newParts.last)) {
    throw FormatException('Data already exists at $newKey');
  }
  to[newParts.last] = from.remove(oldParts.last);
  return data;
}
