import 'dart:convert';

import 'package:koi_printer_command/koi_printer_command.dart';

/// 模板字段 Schema — 声明模板期望接收的变量。
///
/// 使用示例:
/// ```dart
/// KoiTemplateField(key: 'ticketSn', label: '运单号', type: KoiFieldType.string)
/// ```
class KoiTemplateField {
  /// 创建一个模板字段。
  const KoiTemplateField({
    required this.key,
    required this.label,
    this.type = KoiFieldType.string,
  });

  /// 变量 key (对应 {{key}} 占位符)。
  final String key;

  /// 人类可读标签 (用于编辑器 UI 展示)。
  final String label;

  /// 字段类型。
  final KoiFieldType type;
}

/// 字段类型枚举。
enum KoiFieldType {
  /// 普通文本。
  string,

  /// 数字。
  number,

  /// 数组 (用于 ForEach 循环)。
  array,
}

/// 元素分组 — 为编辑器提供业务语义化分区。
///
/// 例如: "收发件人信息" 包含索引 [8, 9, 10] 的三个元素。
class KoiTemplateGroup {
  /// 创建一个模板元素分组。
  const KoiTemplateGroup({
    required this.label,
    this.startIndex = 0,
    this.endIndex = 0,
    List<String>? elementIds,
  }) : elementIds = elementIds ?? const [],
       usesLegacyIndices = elementIds == null;

  /// 分组名称 (如 "收发件人信息", "费用明细")。
  final String label;

  /// 在 document.elements 中的起始索引 (含)。
  final int startIndex;

  /// 在 document.elements 中的结束索引 (含)。
  final int endIndex;

  /// Stable membership, independent of document ordering.
  final List<String> elementIds;

  /// True only for legacy index-based group constructors and JSON.
  final bool usesLegacyIndices;
}

/// 模板清单 — 包装 [KoiPrintDocument] + 元数据 + Schema + 分组。
///
/// 这是编辑器导出和加载的 **信封格式 (Envelope Format)**:
/// - `document` 字段是标准的 [KoiPrintDocument], 底层完全不变
/// - 外层增加了业务语义 (名称、分类、Schema、分组)
///
/// 使用示例:
/// ```dart
/// final manifest = KoiTemplateManifest(
///   id: 'tms_sender_v1',
///   name: '寄件客户联',
///   category: 'tms',
///   document: myTicketDocument,
///   schema: [
///     KoiTemplateField(key: 'ticketSn', label: '运单号'),
///     KoiTemplateField(key: 'items', label: '费用列表', type: KoiFieldType.array),
///   ],
///   groups: [
///     KoiTemplateGroup(label: '标题区', startIndex: 0, endIndex: 3),
///   ],
/// );
///
/// // 序列化
/// final jsonStr = manifest.toJsonString();
///
/// // 反序列化
/// final restored = KoiTemplateManifest.fromJsonString(jsonStr);
/// ```
class KoiTemplateManifest {
  /// 创建一个模板清单。
  const KoiTemplateManifest({
    required this.id,
    required this.name,
    required this.document,
    this.version = 1,
    this.category = '',
    this.description = '',
    this.schema = const [],
    this.groups = const [],
    this.mockData = const {},
    this.elementIds = const [],
    this.migrationDiagnostics = const [],
  });

  /// 从 JSON Map 反序列化。
  factory KoiTemplateManifest.fromJson(Map<String, dynamic> json) {
    final format = json['manifestVersion'] ?? 1;
    if (format != 1 && format != 2) {
      throw FormatException('manifestVersion: unsupported $format');
    }
    final rawDocument = json['document'];
    if (rawDocument is! Map<String, dynamic>) {
      throw const FormatException('manifest.document: expected object');
    }
    final parsed = koiReadPrintDocument(rawDocument);
    if (format == 2) {
      final ids = json['elementIds'];
      final count = switch (parsed.document) {
        final KoiTicketDocument d => d.elements.length,
        final KoiLabelDocument d => d.elements.length,
      };
      if (ids is! List ||
          ids.length != count ||
          ids.toSet().length != count ||
          ids.any((id) => id is! String || id.isEmpty)) {
        throw const FormatException(
          'manifest.elementIds: expected unique nonempty IDs for all elements',
        );
      }
    }
    return KoiTemplateManifest(
      migrationDiagnostics: parsed.diagnostics,
      elementIds: (json['elementIds'] as List?)?.cast<String>() ?? const [],
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      version: json['version'] as int? ?? 1,
      category: json['category'] as String? ?? '',
      description: json['description'] as String? ?? '',
      document: parsed.document,
      schema:
          (json['schema'] as List?)
              ?.map((e) => _fieldFromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      groups:
          (json['groups'] as List?)
              ?.map((e) => _groupFromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      mockData: (json['mockData'] as Map<String, dynamic>?) ?? {},
    );
  }

  /// 从 JSON 字符串反序列化。
  factory KoiTemplateManifest.fromJsonString(String source) {
    return KoiTemplateManifest.fromJson(
      jsonDecode(source) as Map<String, dynamic>,
    );
  }

  /// 模板唯一标识符。
  final String id;

  /// 模板名称 (人类可读)。
  final String name;

  /// 版本号。
  final int version;

  /// 分类标签 (如 'tms_sender', 'finance', 'payment')。
  final String category;

  /// 模板描述。
  final String description;

  /// 底层打印文档 (标准 KoiPrintDocument, 不做任何修改)。
  final KoiPrintDocument document;

  /// 模板期望的变量 Schema。
  final List<KoiTemplateField> schema;

  /// 元素的业务分组 (纯 UI 层, 不影响底层打印逻辑)。
  final List<KoiTemplateGroup> groups;

  /// 示例数据 (用于编辑器预览模式)。
  final Map<String, dynamic> mockData;

  /// Non-persisted migration warnings from legacy document decoding.
  final List<KoiDiagnostic> migrationDiagnostics;

  /// IDs correspond to top-level elements in document order.
  final List<String> elementIds;

  /// Controls resolved element ids.
  List<String> get resolvedElementIds {
    final count = switch (document) {
      KoiTicketDocument() => (document as KoiTicketDocument).elements.length,
      KoiLabelDocument() => (document as KoiLabelDocument).elements.length,
    };
    if (elementIds.length == count && elementIds.toSet().length == count) {
      return elementIds;
    }
    return List.generate(count, (i) => '${id}_e$i');
  }

  /// Controls resolved groups.
  List<KoiTemplateGroup> get resolvedGroups => groups
      .map(
        (g) => KoiTemplateGroup(
          label: g.label,
          startIndex: g.startIndex,
          endIndex: g.endIndex,
          elementIds: !g.usesLegacyIndices
              ? List.unmodifiable(g.elementIds)
              : [
                  for (
                    var i = g.startIndex;
                    i <= g.endIndex && i < resolvedElementIds.length;
                    i++
                  )
                    if (i >= 0) resolvedElementIds[i],
                ],
        ),
      )
      .toList();

  /// Controls copy with.
  KoiTemplateManifest copyWith({
    String? id,
    String? name,
    int? version,
    String? category,
    String? description,
    KoiPrintDocument? document,
    List<KoiTemplateField>? schema,
    List<KoiTemplateGroup>? groups,
    Map<String, dynamic>? mockData,
    List<String>? elementIds,
  }) => KoiTemplateManifest(
    id: id ?? this.id,
    name: name ?? this.name,
    version: version ?? this.version,
    category: category ?? this.category,
    description: description ?? this.description,
    document: document ?? this.document,
    schema: schema ?? this.schema,
    groups: groups ?? this.groups,
    mockData: mockData ?? this.mockData,
    migrationDiagnostics: migrationDiagnostics,
    elementIds: elementIds ?? this.elementIds,
  );

  /// Unresolved root schema references; local loop item fields resolve from
  /// data.
  List<KoiDiagnostic> get bindingErrors {
    final keys = schema.map((f) => f.key).toSet();
    final errors = <KoiDiagnostic>[];
    if (keys.length != schema.length || keys.any((key) => key.trim().isEmpty)) {
      errors.add(
        const KoiDiagnostic(
          'invalidSchema',
          'Schema keys must be unique and nonempty',
          path: 'schema',
        ),
      );
    }
    for (final field in schema) {
      final value = KoiTemplateScope.lookup(mockData, field.key.split('.'));
      if (value == null) continue;
      if (field.type == KoiFieldType.number && value is! num ||
          field.type == KoiFieldType.array && value is! List) {
        errors.add(
          KoiDiagnostic(
            'schemaType',
            'Value does not match ${field.type.name}',
            path: 'mockData',
            property: field.key,
          ),
        );
      }
    }
    void check(
      String raw,
      List<Map<String, dynamic>> scopes,
      String path, {
      required bool unknownLocal,
    }) {
      var key = raw.trim();
      final resolved = KoiTemplateScope.resolve(key, scopes);
      if (key.startsWith(r'$root.')) {
        key = key.substring(6);
      } else if (key.startsWith(r'$parent.')) {
        if (scopes.length < 2) {
          errors.add(
            KoiDiagnostic(
              'unresolvedBinding',
              'No parent scope',
              path: path,
              property: key,
            ),
          );
          return;
        }
        key = key.substring(8);
      } else if (resolved.scopeIndex == null && unknownLocal) {
        return; // Empty lists have no item sample to inspect.
      }
      if (resolved.scopeIndex != null && resolved.scopeIndex! > 0) return;
      final root = key.split('.').first;
      if (!keys.contains(key) && !keys.contains(root)) {
        if (!errors.any(
          (e) =>
              e.code == 'unresolvedBinding' &&
              e.path == path &&
              e.property == root,
        )) {
          errors.add(
            KoiDiagnostic(
              'unresolvedBinding',
              'Field $root is not declared in schema',
              path: path,
              property: root,
            ),
          );
        }
      }
    }

    void visit(
      List<KoiPrintElement> elements,
      List<Map<String, dynamic>> scopes,
      String path, {
      required bool unknownLocal,
    }) {
      for (var i = 0; i < elements.length; i++) {
        final element = elements[i];
        final location = '$path[$i]';
        final (key, templates) = switch (element) {
          KoiTicketForEachElement() => (element.listKey, element.templates),
          KoiLabelForEachElement() => (element.listKey, element.templates),
          _ => (null, null),
        };
        if (key != null) {
          check(key, scopes, location, unknownLocal: unknownLocal);
          final rows = KoiTemplateScope.resolve(key, scopes).value;
          final items = rows is List
              ? rows.whereType<Map<String, dynamic>>().toList()
              : <Map<String, dynamic>>[];
          if (items.isEmpty) {
            visit(
              templates!,
              [...scopes, <String, dynamic>{}],
              '$location.templates',
              unknownLocal: true,
            );
          } else {
            for (final row in items) {
              visit(
                templates!,
                [...scopes, row],
                '$location.templates',
                unknownLocal: unknownLocal,
              );
            }
          }
        } else {
          element.mapText((text) {
            for (final match in RegExp(r'\{\{([^}]+)\}\}').allMatches(text)) {
              check(match[1]!, scopes, location, unknownLocal: unknownLocal);
            }
            return text;
          });
        }
      }
    }

    visit(
      switch (document) {
        final KoiTicketDocument d => d.elements,
        final KoiLabelDocument d => d.elements,
      },
      [mockData],
      'elements',
      unknownLocal: false,
    );
    return List.unmodifiable(errors);
  }

  // ═══════════════════════════════════════════════════════════
  // 序列化
  // ═══════════════════════════════════════════════════════════

  /// 序列化为 Map。
  Map<String, dynamic> toJson() => {
    'manifestVersion': 2,
    'elementIds': resolvedElementIds,
    'id': id,
    'name': name,
    'version': version,
    if (category.isNotEmpty) 'category': category,
    if (description.isNotEmpty) 'description': description,
    'schema': schema.map(_fieldToJson).toList(),
    if (groups.isNotEmpty) 'groups': resolvedGroups.map(_groupToJson).toList(),
    if (mockData.isNotEmpty) 'mockData': mockData,
    'document': document.toJson(),
  };

  /// 序列化为格式化的 JSON 字符串。
  String toJsonString() => const JsonEncoder.withIndent('  ').convert(toJson());

  // ═══════════════════════════════════════════════════════════
  // 内部: Schema 字段序列化
  // ═══════════════════════════════════════════════════════════

  static Map<String, dynamic> _fieldToJson(KoiTemplateField f) => {
    'key': f.key,
    'label': f.label,
    if (f.type != KoiFieldType.string) 'type': f.type.name,
  };

  static KoiTemplateField _fieldFromJson(Map<String, dynamic> j) =>
      KoiTemplateField(
        key: j['key'] as String,
        label: j['label'] as String? ?? j['key'] as String,
        type: _parseFieldType(j['type'] as String?),
      );

  static KoiFieldType _parseFieldType(String? value) {
    if (value == null) return KoiFieldType.string;
    for (final t in KoiFieldType.values) {
      if (t.name == value) return t;
    }
    throw FormatException('schema.type: unsupported $value');
  }

  // ═══════════════════════════════════════════════════════════
  // 内部: 分组序列化
  // ═══════════════════════════════════════════════════════════

  static Map<String, dynamic> _groupToJson(KoiTemplateGroup g) => {
    'label': g.label,
    'elementIds': g.elementIds,
  };

  static KoiTemplateGroup _groupFromJson(Map<String, dynamic> j) =>
      KoiTemplateGroup(
        label: j['label'] as String,
        startIndex: j['startIndex'] as int? ?? 0,
        elementIds: (j['elementIds'] as List?)?.cast<String>(),
        endIndex: j['endIndex'] as int? ?? 0,
      );
}
