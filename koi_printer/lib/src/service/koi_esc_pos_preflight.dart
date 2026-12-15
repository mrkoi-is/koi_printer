import 'package:koi_printer_command/koi_printer_command.dart';

/// Checks model limits at known ESC/POS packet boundaries without interpreting
/// embedded graphics or assuming an unrecognized suffix is safe.
Iterable<KoiDiagnostic> koiEpsonPacketIssues(
  List<int> data,
  KoiEscPosCapabilities caps,
  String path, {
  (String, int) Function(int offset)? locate,
}) sync* {
  final model = caps.apg1013;
  if (model == null && caps.maxRasterRows == null && caps.imageModes == null) {
    return;
  }
  var start = 0;
  int byte(int n) => data[start + n];
  int word(int n) => byte(n) + 256 * byte(n + 1);
  KoiDiagnostic issue(String command, String rule) {
    final (source, offset) = locate?.call(start) ?? (path, start);
    return KoiDiagnostic(
      'unsupportedParameter',
      '${model?.model ?? "目标机型"} $command $rule（字节偏移 $offset）',
      path: source,
      property: 'bytes',
    );
  }

  while (start < data.length) {
    final left = data.length - start;
    if (left < 2) return;
    final prefix = byte(0) * 256 + byte(1);
    if (prefix == 0x1b40) {
      start += 2;
      continue;
    }
    // Fixed-width ESC t / a / 3, and ESC * columns. The bytes in an
    // 8-dot or 24-dot strip are never parsed as command prefixes.
    if (prefix == 0x1b74 || prefix == 0x1b61 || prefix == 0x1b33) {
      if (left < 3) return;
      start += 3;
      continue;
    }
    if (prefix == 0x1b2a && left >= 5) {
      final stride = switch (byte(2)) {
        0 || 1 => 1,
        32 || 33 => 3,
        _ => null,
      };
      if (stride == null) return;
      final length = 5 + word(3) * stride;
      if (length > left) return;
      if (!caps.supportsImageMode(KoiImageRenderMode.bitImage)) {
        yield issue('ESC *', '不支持列图像，请选择已核实的图像模式');
      }
      start += length;
      continue;
    }
    if (prefix == 0x1d76 && left >= 8 && byte(2) == 48) {
      final rows = word(6);
      final length = 8 + word(4) * rows;
      if (length > left) return;
      if (!caps.supportsImageMode(KoiImageRenderMode.raster)) {
        yield issue('GS v 0', '不支持光栅图像，请选择已核实的图像模式');
      } else if (rows > caps.rasterRowLimit) {
        yield issue('GS v 0', '每段最多 ${caps.rasterRowLimit} 行，请分段编码');
      }
      start += length;
      continue;
    }
    if (model == null) return;
    if (prefix == 0x1c71 && left >= 3) {
      var pos = 3;
      for (var i = 0; i < byte(2); i++) {
        if (pos + 4 > left) return;
        final height = word(pos + 2);
        pos += 4 + 8 * word(pos) * height;
        if (pos > left) return;
        if (model.nvHeight == 0 || height > model.nvHeight) {
          yield issue(
            'FS q',
            model.nvHeight == 0
                ? '不支持此命令'
                : '第 ${i + 1} 张图高度字段上限为 ${model.nvHeight}',
          );
        }
      }
      start += pos;
      continue;
    }
    if (left < 5 || !const {0x1b28, 0x1d28, 0x1d38}.contains(prefix)) return;
    final long = prefix == 0x1d38;
    if (long && (left < 7 || byte(2) != 76)) return;
    final header = long ? 7 : 5;
    final size = word(3) + (long ? 65536 * word(5) : 0);
    if (size == 0 || header + size > left) return;
    final j = model == KoiEpsonApg1013.j2000 || model == KoiEpsonApg1013.j2100;
    final fn = byte(header);
    if (prefix == 0x1b28 && byte(2) == 65) {
      // APG pp. 446, 449. Do not infer a cycle range from the repeated n.
      if (model == KoiEpsonApg1013.p60 &&
          fn == 48 &&
          size == 4 &&
          (byte(7) < 1 || byte(7) > 63)) {
        yield issue('ESC ( A 48', '重复次数应为 1–63');
      }
      if (model == KoiEpsonApg1013.u230 &&
          fn == 97 &&
          size == 5 &&
          byte(6) == 100 &&
          byte(7) > 63) {
        yield issue('ESC ( A 97', '重复次数应为 0–63');
      }
    } else if (prefix != 0x1b28 &&
        byte(2) == 76 &&
        size >= 10 &&
        j &&
        fn == 48 &&
        byte(header + 1) == 113) {
      if (model == KoiEpsonApg1013.j2000 && byte(header + 5) != 49) {
        yield issue(long ? 'GS 8 L 113' : 'GS ( L 113', '单色机型只接受颜色 49');
      }
      if (word(header + 6) > 2048 || word(header + 8) > 128) {
        yield issue(long ? 'GS 8 L 113' : 'GS ( L 113', '列图最大为 2048 × 128 点');
      }
    } else if (prefix == 0x1d28 && byte(2) == 69) {
      // APG pp. 705, 719, 721, 751. Check every repeated selector.
      final stride = switch (fn) {
        3 => 9,
        5 => 3,
        _ => 1,
      };
      for (var i = 6; i < header + size; i += stride) {
        if ((fn == 3 || fn == 4) &&
            (j || model == KoiEpsonApg1013.t90) &&
            !const {1, 2, 8}.contains(byte(i))) {
          yield issue('GS ( E $fn', '开关编号只允许 1、2、8');
        }
        if ((fn == 5 || fn == 6) && j && byte(i) != 3) {
          yield issue('GS ( E $fn', '设置编号只允许 3');
        }
      }
    } else if (prefix == 0x1d28 &&
        byte(2) == 77 &&
        size == 2 &&
        (j ||
            const {
              KoiEpsonApg1013.t90,
              KoiEpsonApg1013.l90,
              KoiEpsonApg1013.p60,
            }.contains(model))) {
      // APG pp. 791–793. Both numeric and ASCII function identifiers.
      final allowed = switch (fn) {
        1 || 49 => const {1, 49},
        2 || 3 || 50 || 51 => const {0, 1, 48, 49},
        _ => null,
      };
      if (allowed != null && !allowed.contains(byte(6))) {
        yield issue('GS ( M $fn', '参数只允许 ${allowed.join("、")}');
      }
    } else {
      return;
    }
    start += header + size;
  }
}
