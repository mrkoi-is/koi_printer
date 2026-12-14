part of 'koi_preview_renderer.dart';

/// Optional, preview-only stand-ins for files on a TSPL printer.
///
/// Keys match the device filename or font number exactly. No file is loaded
/// from disk or from the printer, and no command is sent during resolution.
final class KoiTsplPreviewResources {
  /// Supplies registered Flutter fonts and decodable preview images.
  const KoiTsplPreviewResources({
    this.fontFamilies = const {},
    this.images = const {},
  });

  /// Device font names mapped to font families registered by the host.
  final Map<String, String> fontFamilies;

  /// Device filenames mapped to local image data, such as PNG thumbnails.
  final Map<String, Uint8List> images;

  // TSC guide pp. 92–95. Recognize one complete image instruction only.
  // Never evaluate scripts or emulate changes to printer storage.
  static final _put = RegExp(
    r'^PUT(BMP|PCX|PNG) +([0-9]{1,5}) *, *([0-9]{1,5}) *, *"([^"\r\n]+)"'
    r'(?: *, *([18])(?: *, *([0-9]{1,3}))?)?$',
    caseSensitive: false,
  );

  KoiLabelImageElement? _image(String command, Set<String> notes) {
    KoiLabelImageElement? unsupported() {
      notes.add('预览未执行原始 TSPL 指令，设备输出可能不同');
      return null;
    }

    final match = _put.firstMatch(command.trim());
    if (match == null) return unsupported();
    final x = int.parse(match[2]!);
    final y = int.parse(match[3]!);
    if (x > 65535 ||
        y > 65535 ||
        match[4]!.trim().isEmpty ||
        (match[5] != null && match[1]!.toUpperCase() != 'BMP') ||
        (match[6] != null && int.parse(match[6]!) > 255)) {
      return unsupported();
    }
    final name = match[4]!;
    final bytes = images[name];
    if (bytes == null || bytes.isEmpty) {
      notes.add('未提供设备文件 $name，预览省略该图形');
    } else {
      notes.add('使用本地图像模拟 $name，设备灰阶与对比度可能不同');
      return KoiLabelImageElement(x: x, y: y, imageBytes: bytes);
    }
    return null;
  }

  // This copy is confined to the widget tree. Prepared pages, print requests
  // and the original editable elements never contain the stand-ins.
  ({KoiLabelDocument page, Set<String> notes}) _resolve(KoiLabelDocument doc) {
    final notes = <String>{};
    final elements = <KoiLabelElement>[];
    for (final element in doc.elements) {
      if (element is KoiRawCommandElement) {
        final image = _image(element.command, notes);
        if (image != null) elements.add(image);
        continue;
      }
      final name = switch (element) {
        KoiPositionedTextElement() => element.font,
        KoiLabelBlockTextElement() => element.font,
        _ => null,
      };
      if (name != null) {
        final local = fontFamilies[name];
        notes.add(
          local == null
              ? '设备字体 $name 未映射，预览使用替代字体'
              : '使用本地字体 $local 模拟 $name，字形可能不同',
        );
      }
      elements.add(element);
    }
    return (page: doc.copyWith(elements: elements), notes: notes);
  }
}
