import 'package:flutter/foundation.dart';
import 'package:koi_printer/koi_printer.dart';

mixin EditorSchemaMixin on ChangeNotifier {
  List<KoiTemplateField> _schema = const [];
  Map<String, dynamic> _mockData = {};
  bool _isPreviewMode = false;

  List<KoiTemplateField> get schema => List.unmodifiable(_schema);
  Map<String, dynamic> get mockData => _mockData;
  bool get isPreviewMode => _isPreviewMode;

  void initSchemaAndMock(
    List<KoiTemplateField> newSchema,
    Map<String, dynamic> newMockData,
  ) {
    _validate(newSchema);
    final data = koiSnapshotValue(newMockData)! as Map<String, dynamic>;
    _schema = List.unmodifiable(newSchema);
    _mockData = data;
  }

  void togglePreviewMode() {
    _isPreviewMode = !_isPreviewMode;
    notifyListeners();
  }

  void updateMockData(Map<String, dynamic> data) {
    _mockData = koiSnapshotValue(data)! as Map<String, dynamic>;
    notifyListeners();
  }

  void _validate(List<KoiTemplateField> fields) {
    if (fields.any((f) => f.key.trim().isEmpty) ||
        fields.map((f) => f.key).toSet().length != fields.length) {
      throw const FormatException('Schema keys must be nonempty and unique');
    }
  }

  void updateSchema(List<KoiTemplateField> schema) {
    _validate(schema);
    _schema = List.unmodifiable(schema);
    notifyListeners();
  }

  void addSchemaField(KoiTemplateField field) {
    if (_schema.any((e) => e.key == field.key)) {
      throw Exception('字段 Key "${field.key}" 已存在');
    }
    final next = [..._schema, field];
    _validate(next);
    _schema = List.unmodifiable(next);
    notifyListeners();
  }

  void updateSchemaField(int index, KoiTemplateField field) {
    if (index >= 0 && index < _schema.length) {
      final newList = List<KoiTemplateField>.from(_schema);
      newList[index] = field;
      _validate(newList);
      _schema = newList;
      notifyListeners();
    }
  }

  void removeSchemaField(int index) {
    if (index >= 0 && index < _schema.length) {
      final newList = List<KoiTemplateField>.from(_schema);
      newList.removeAt(index);
      _validate(newList);
      _schema = newList;
      notifyListeners();
    }
  }
}
