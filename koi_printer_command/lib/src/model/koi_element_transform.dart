import 'package:koi_printer_command/src/model/koi_print_element.dart';
import 'package:koi_printer_command/src/model/koi_template_scope.dart';

/// Lossless text and coordinate transformations shared by SDK and editor.
extension KoiElementTransform on KoiPrintElement {
  /// Transforms payload strings while preserving every formatting property.
  KoiPrintElement mapText(String Function(String) transform) => switch (this) {
    final KoiTextElement e => e.copyWith(text: transform(e.text)),
    final KoiTextRowElement e => e.copyWith(
      columns: e.columns
          .map((c) => c.copyWith(text: transform(c.text)))
          .toList(),
    ),
    final KoiQrCodeElement e => e.copyWith(data: transform(e.data)),
    final KoiBarcodeElement e => e.copyWith(data: transform(e.data)),
    // Treat printer-side expressions as syntax, never as template data.
    final KoiPositionedTextElement e when e.tsplDeviceExpression => e,
    final KoiPositionedTextElement e => e.copyWith(text: transform(e.text)),
    final KoiPositionedBarcodeElement e => e.copyWith(data: transform(e.data)),
    final KoiPositionedQrCodeElement e => e.copyWith(data: transform(e.data)),
    final KoiLabelBlockTextElement e => e.copyWith(text: transform(e.text)),
    final KoiLabelPdf417Element e => e.copyWith(data: transform(e.data)),
    KoiTicketImageElement() ||
    KoiDividerElement() ||
    KoiSpacerElement() ||
    KoiCutElement() ||
    KoiBeepElement() ||
    KoiCashDrawerElement() ||
    KoiLeftMarginElement() ||
    KoiRawBytesElement() ||
    KoiTicketForEachElement() ||
    KoiLabelSetupElement() ||
    KoiLabelBoxElement() ||
    KoiLabelReverseElement() ||
    KoiLabelLineElement() ||
    KoiLabelImageElement() ||
    KoiLabelPrintElement() ||
    KoiRawCommandElement() ||
    KoiLabelCircleElement() ||
    KoiLabelEllipseElement() ||
    KoiLabelDiagonalElement() ||
    KoiLabelBeepElement() ||
    KoiLabelCutElement() ||
    KoiLabelFeedElement() ||
    KoiLabelForEachElement() => this,
  };

  /// Moves every located primitive, including both ends of a diagonal.
  KoiPrintElement translated(int dx, int dy) => switch (this) {
    final KoiPositionedTextElement e => e.copyWith(x: e.x + dx, y: e.y + dy),
    final KoiPositionedBarcodeElement e => e.copyWith(x: e.x + dx, y: e.y + dy),
    final KoiPositionedQrCodeElement e => e.copyWith(x: e.x + dx, y: e.y + dy),
    final KoiLabelBoxElement e => e.copyWith(x: e.x + dx, y: e.y + dy),
    final KoiLabelReverseElement e => e.copyWith(x: e.x + dx, y: e.y + dy),
    final KoiLabelLineElement e => e.copyWith(x: e.x + dx, y: e.y + dy),
    final KoiLabelImageElement e => e.copyWith(x: e.x + dx, y: e.y + dy),
    final KoiLabelBlockTextElement e => e.copyWith(x: e.x + dx, y: e.y + dy),
    final KoiLabelCircleElement e => e.copyWith(x: e.x + dx, y: e.y + dy),
    final KoiLabelEllipseElement e => e.copyWith(x: e.x + dx, y: e.y + dy),
    final KoiLabelDiagonalElement e => e.copyWith(
      x: e.x + dx,
      y: e.y + dy,
      xEnd: e.xEnd + dx,
      yEnd: e.yEnd + dy,
    ),
    final KoiLabelPdf417Element e => e.copyWith(x: e.x + dx, y: e.y + dy),
    KoiTextElement() ||
    KoiTextRowElement() ||
    KoiQrCodeElement() ||
    KoiBarcodeElement() ||
    KoiTicketImageElement() ||
    KoiDividerElement() ||
    KoiSpacerElement() ||
    KoiCutElement() ||
    KoiBeepElement() ||
    KoiCashDrawerElement() ||
    KoiLeftMarginElement() ||
    KoiRawBytesElement() ||
    KoiTicketForEachElement() ||
    KoiLabelSetupElement() ||
    KoiLabelPrintElement() ||
    KoiRawCommandElement() ||
    KoiLabelBeepElement() ||
    KoiLabelCutElement() ||
    KoiLabelFeedElement() ||
    KoiLabelForEachElement() => this,
  };

  /// Renames bindings and loop sources without changing formatting.
  /// With rootData, local shadows remain local; mixed scopes require $root.
  KoiPrintElement renameBinding(
    String oldKey,
    String newKey, {
    Map<String, dynamic>? rootData,
  }) => _renameElement(
    this,
    oldKey,
    newKey,
    rootData == null
        ? null
        : [
            [rootData],
          ],
  );
}

KoiPrintElement _renameElement(
  KoiPrintElement element,
  String oldKey,
  String newKey,
  List<List<Map<String, dynamic>>>? contexts,
) {
  String replace(String key) => key == oldKey
      ? newKey
      : key.startsWith('$oldKey.')
      ? '$newKey${key.substring(oldKey.length)}'
      : key;
  String rename(String key) {
    final prefix = key.startsWith(r'$root.')
        ? r'$root.'
        : key.startsWith(r'$parent.')
        ? r'$parent.'
        : '';
    final path = key.substring(prefix.length);
    if (replace(path) == path) return key;
    if (contexts == null) return prefix + replace(path);
    final targets = contexts.map((scopes) {
      final owner = KoiTemplateScope.resolve(key, scopes).scopeIndex;
      // Missing ordinary fields still refer to the root schema, whereas an
      // explicit parent without a parent scope must remain unresolved.
      return owner == 0 || (owner == null && prefix != r'$parent.');
    }).toSet();
    if (targets.length > 1) {
      throw FormatException(
        'Ambiguous binding $key; use explicit \$root or \$parent '
        'before renaming',
      );
    }
    return targets.single ? prefix + replace(path) : key;
  }

  List<T> rewrite<T extends KoiPrintElement>(String key, List<T> templates) {
    List<List<Map<String, dynamic>>>? children;
    if (contexts != null) {
      children = [];
      for (final scopes in contexts) {
        final source = KoiTemplateScope.resolve(key, scopes).value;
        final items = source is List
            ? source.whereType<Map<String, dynamic>>().toList()
            : <Map<String, dynamic>>[];
        if (items.isEmpty) {
          children.add([...scopes, <String, dynamic>{}]);
        } else {
          children.addAll(items.map((item) => [...scopes, item]));
        }
      }
    }
    return templates
        .map((item) => _renameElement(item, oldKey, newKey, children) as T)
        .toList();
  }

  return switch (element) {
    KoiTicketForEachElement() => element.copyWith(
      templates: rewrite(element.listKey, element.templates),
      listKey: rename(element.listKey),
    ),
    KoiLabelForEachElement() => element.copyWith(
      templates: rewrite(element.listKey, element.templates),
      listKey: rename(element.listKey),
    ),
    _ => element.mapText(
      (text) => text.replaceAllMapped(
        RegExp(r'\{\{([^}]+)\}\}'),
        (match) => '{{${rename(match[1]!.trim())}}}',
      ),
    ),
  };
}
