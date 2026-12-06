import 'package:koi_printer_command/koi_printer_command.dart';

/// Expanded document with source paths for generated loop elements.
class KoiTemplateExpansion {
  /// Freezes the expansion's source map and diagnostics.
  KoiTemplateExpansion(
    this.document,
    List<String> sources,
    List<KoiDiagnostic> diagnostics,
  ) : sourcePaths = List.unmodifiable(sources),
      diagnostics = List.unmodifiable(diagnostics);

  /// Document containing all generated elements, including empty loop results.
  final KoiPrintDocument document;

  /// Original template path corresponding to each generated element index.
  final List<String> sourcePaths;

  /// Missing or incorrectly typed values, with template source locations.
  final List<KoiDiagnostic> diagnostics;

  /// Rejects invalid data before compilation or transmission.
  void throwIfInvalid() {
    if (diagnostics.any((d) => d.isError)) {
      throw FormatException(diagnostics.join('\n'));
    }
  }
}

/// Expands recursive object scopes; design previews may retain placeholders.
class KoiTemplateEngine {
  /// Creates a template engine with strict printing defaults.
  const KoiTemplateEngine({this.allowUnresolved = false});

  /// Keeps missing scalar placeholders visible and reports preview warnings.
  final bool allowUnresolved;

  /// Expands a ticket without changing unrelated element properties.
  KoiTicketDocument expandTicket(
    KoiTicketDocument document,
    Map<String, dynamic> data,
  ) {
    final result = expand(document, data)..throwIfInvalid();
    return result.document as KoiTicketDocument;
  }

  /// Expands a label without changing unrelated element properties.
  KoiLabelDocument expandLabel(
    KoiLabelDocument document,
    Map<String, dynamic> data,
  ) {
    final result = expand(document, data)..throwIfInvalid();
    return result.document as KoiLabelDocument;
  }

  /// Expands every element and records diagnostics and generated source paths.
  KoiTemplateExpansion expand(
    KoiPrintDocument document,
    Map<String, dynamic> data,
  ) {
    final sources = <String>[];
    final diagnostics = <KoiDiagnostic>[];
    final original = switch (document) {
      KoiTicketDocument() => document.elements,
      KoiLabelDocument() => document.elements,
    };
    final elements = _expand(
      original,
      [data],
      'elements',
      sources,
      diagnostics,
    );
    return KoiTemplateExpansion(
      switch (document) {
        KoiTicketDocument() => document.copyWith(
          elements: elements.cast<KoiTicketElement>(),
        ),
        KoiLabelDocument() => document.copyWith(
          elements: elements.cast<KoiLabelElement>(),
        ),
      },
      sources,
      diagnostics,
    );
  }

  List<KoiPrintElement> _expand(
    List<KoiPrintElement> elements,
    List<Map<String, dynamic>> scopes,
    String prefix,
    List<String> sources,
    List<KoiDiagnostic> diagnostics,
  ) {
    final result = <KoiPrintElement>[];
    void diagnose(String code, String message, String path, String property) {
      diagnostics.add(
        KoiDiagnostic(
          code,
          message,
          path: path,
          property: property,
          isError: !allowUnresolved,
        ),
      );
    }

    for (var index = 0; index < elements.length; index++) {
      final element = elements[index];
      final path = '$prefix[$index]';
      final (key, templates) = switch (element) {
        KoiTicketForEachElement() => (element.listKey, element.templates),
        KoiLabelForEachElement() => (element.listKey, element.templates),
        _ => (null, null),
      };
      if (key != null) {
        final value = KoiTemplateScope.resolve(key, scopes).value;
        if (value is! List) {
          diagnose('templateList', 'Expected list: $key', path, 'listKey');
          continue;
        }
        for (var row = 0; row < value.length; row++) {
          final item = value[row];
          if (item is! Map<String, dynamic>) {
            diagnose(
              'templateItem',
              'Expected object at $key[$row]',
              path,
              'listKey',
            );
            continue;
          }
          result.addAll(
            _expand(
              templates!,
              [...scopes, item],
              '$path.items[$row].templates',
              sources,
              diagnostics,
            ),
          );
        }
      } else {
        result.add(
          element.mapText(
            (text) => text.replaceAllMapped(RegExp(r'\{\{\s*([^}]+?)\s*\}\}'), (
              match,
            ) {
              final key = match[1]!;
              final value = KoiTemplateScope.resolve(key, scopes).value;
              if (value == null || value is Map || value is List) {
                diagnose('templateValue', 'Missing scalar: $key', path, key);
                return match[0]!;
              }
              return value.toString();
            }),
          ),
        );
        sources.add(path);
      }
    }
    return result;
  }
}
