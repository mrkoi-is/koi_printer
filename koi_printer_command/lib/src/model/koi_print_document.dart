import 'package:koi_printer_command/src/model/koi_print_element.dart';
import 'package:koi_printer_command/src/model/koi_types.dart';

/// 打印文档 (sealed) — 小票或标签。
sealed class KoiPrintDocument {
  const KoiPrintDocument({this.name});

  /// 文档名称 (用于日志和队列显示)。
  final String? name;
}

/// 小票文档 — 流式布局, 元素为 [KoiTicketElement]。
class KoiTicketDocument extends KoiPrintDocument {
  /// 创建一个小票打印文档实例。
  const KoiTicketDocument({
    required this.elements,
    KoiPaperSize? paperSize,
    bool? paperSizeExplicit,
    this.codePage = KoiCodePage.gbk,
    super.name,
  }) : paperSize = paperSize ?? KoiPaperSize.mm80,
       paperSizeExplicit = paperSizeExplicit ?? (paperSize != null);

  /// 小票打印元素列表 (有序, 流式)。
  final List<KoiTicketElement> elements;

  /// 纸张尺寸。
  final KoiPaperSize paperSize;

  /// Whether the caller chose physical dimensions instead of library defaults.
  final bool paperSizeExplicit;

  /// 字符代码页 (ESC t n)。默认 GBK (简体中文)。
  final KoiCodePage codePage;

  /// Copy without resetting paper or encoding.
  KoiTicketDocument copyWith({
    List<KoiTicketElement>? elements,
    KoiPaperSize? paperSize,
    KoiCodePage? codePage,
    bool? paperSizeExplicit,
    Object? name = _unchanged,
  }) => KoiTicketDocument(
    elements: elements ?? this.elements,
    paperSize: paperSize ?? this.paperSize,
    paperSizeExplicit:
        paperSizeExplicit ?? (paperSize != null || this.paperSizeExplicit),
    codePage: codePage ?? this.codePage,
    name: identical(name, _unchanged) ? this.name : name as String?,
  );
}

/// 标签文档 — 坐标定位布局, 元素为 [KoiLabelElement]。
class KoiLabelDocument extends KoiPrintDocument {
  /// 创建一个标签打印文档实例。
  const KoiLabelDocument({required this.elements, super.name});

  /// 标签打印元素列表 (有序, 坐标定位)。
  final List<KoiLabelElement> elements;

  /// Copy without resetting metadata.
  KoiLabelDocument copyWith({
    List<KoiLabelElement>? elements,
    Object? name = _unchanged,
  }) => KoiLabelDocument(
    elements: elements ?? this.elements,
    name: identical(name, _unchanged) ? this.name : name as String?,
  );
}

const _unchanged = Object();
