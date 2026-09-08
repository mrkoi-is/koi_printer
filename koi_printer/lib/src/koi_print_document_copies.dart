import 'package:koi_printer_command/koi_printer_command.dart';

/// Removes renderer-level label copy commands before a high-level print.
///
/// The queue/service owns the physical copy count. A document may still carry
/// a [KoiLabelPrintElement] for standalone command rendering, but allowing it
/// through this layer would multiply the high-level job copy count.
KoiPrintDocument normalizeKoiPrintDocumentCopies(KoiPrintDocument document) {
  if (document is! KoiLabelDocument) return document;

  return KoiLabelDocument(
    name: document.name,
    elements: document.elements.map(_normalizeLabelElement).toList(),
  );
}

KoiLabelElement _normalizeLabelElement(KoiLabelElement element) {
  if (element is KoiLabelPrintElement) {
    return const KoiLabelPrintElement();
  }
  if (element is KoiLabelForEachElement) {
    return KoiLabelForEachElement(
      listKey: element.listKey,
      templates: element.templates.map(_normalizeLabelElement).toList(),
    );
  }
  return element;
}
