import 'package:koi_printer_command/koi_printer_command.dart';

/// 在执行高层级打印前，规整并重置渲染器级别的标签拷贝指令。
///
/// 物理打印份数由上层的打印队列 (`KoiPrintJobQueue`) 与服务 (`KoiPrinterService`) 统一管理。
/// 原始文档可能包含带有份数属性的 [KoiLabelPrintElement]（用于独立底层指令渲染），
/// 若直接放行该指令，会导致高层任务份数与底层渲染份数发生重复相乘。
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
