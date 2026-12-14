/// koi_printer_command — 打印文档模型 + 指令渲染器。
///
/// 小票文档 ([KoiTicketDocument]) → [KoiEscPosRenderer]
/// 标签文档 ([KoiLabelDocument]) → [KoiTsplRenderer] / [KoiCpclRenderer] / [KoiZplRenderer]
library;

import 'package:koi_printer_command/koi_printer_command.dart'
    show
        KoiCpclRenderer,
        KoiEscPosRenderer,
        KoiLabelDocument,
        KoiTicketDocument,
        KoiTsplRenderer,
        KoiZplRenderer;

// 调试与反汇编
export 'src/debug/koi_escpos_disassembler.dart';
export 'src/encoding/koi_gbk.dart';
export 'src/model/koi_document_snapshot.dart';
export 'src/model/koi_element_transform.dart';
// 模型
export 'src/model/koi_print_document.dart';
export 'src/model/koi_print_element.dart';
export 'src/model/koi_print_result.dart';
export 'src/model/koi_template_scope.dart';
export 'src/model/koi_types.dart';
export 'src/native/koi_native_commands.dart';
// 渲染器
export 'src/renderer/koi_codepage.dart' show koiLabelEncoding;
export 'src/renderer/koi_command_renderer.dart';
export 'src/renderer/koi_cpcl_renderer.dart';
export 'src/renderer/koi_esc_pos_capabilities.dart';
export 'src/renderer/koi_esc_pos_renderer.dart';
export 'src/renderer/koi_label_pages.dart';
export 'src/renderer/koi_layout.dart';
export 'src/renderer/koi_render_result.dart' hide KoiFieldEncodingException;
export 'src/renderer/koi_tspl_renderer.dart';
export 'src/renderer/koi_tspl_wire.dart'
    show KoiTsplDeviceExpression, koiTsplFontMetrics;
export 'src/renderer/koi_zpl_barcode_runs.dart' show koiBinaryBarcodeRuns;
export 'src/renderer/koi_zpl_renderer.dart';
export 'src/serialization/koi_json_serialization.dart';
// 状态查询
export 'src/status/koi_escpos_status_query.dart';
export 'src/status/koi_zpl_status_query.dart';
