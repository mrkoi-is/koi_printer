import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/widgets/element_inspector_registry.dart';
import 'package:koi_printer_editor/widgets/utils/synced_text_field.dart';
import 'package:material_ui/material_ui.dart';

class RawCommandElementInspector
    extends ElementInspectorBuilder<KoiRawCommandElement> {
  @override
  Widget build(
    BuildContext context,
    String elementId,
    KoiRawCommandElement element,
  ) {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            '原始指令 (Raw Command)',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          const SizedBox(height: 16),

          SyncedTextField(
            initialValue: element.command,
            maxLines: 5,
            decoration: const InputDecoration(
              labelText: '指令内容',
              border: OutlineInputBorder(),
            ),
            style: const TextStyle(fontFamily: 'monospace'),
            onChanged: (val) {
              update(context, elementId, KoiRawCommandElement(val));
            },
          ),
          const SizedBox(height: 16),
          const Text(
            '提示：可直接注入 TSPL / CPCL 打印机指令文本。',
            style: TextStyle(color: Colors.grey, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class RawBytesElementInspector
    extends ElementInspectorBuilder<KoiRawBytesElement> {
  @override
  Widget build(
    BuildContext context,
    String elementId,
    KoiRawBytesElement element,
  ) {
    final hex = element.bytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join(' ')
        .toUpperCase();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('ESC/POS 原始字节 · ${element.bytes.length} B'),
        const SizedBox(height: 8),
        SelectableText(
          hex.isEmpty ? '尚未设置' : hex,
          maxLines: 5,
          style: const TextStyle(fontFamily: 'monospace'),
        ),
        const Text('按原样输出，不自动追加换行。预览无法模拟全部设备效果。'),
        OutlinedButton(
          onPressed: () async {
            final bytes = await showDialog<List<int>>(
              context: context,
              builder: (_) => _ByteDialog(hex),
            );
            if (bytes != null && context.mounted) {
              update(context, elementId, KoiRawBytesElement(bytes));
            }
          },
          child: const Text('编辑十六进制字节'),
        ),
      ],
    );
  }
}

class _ByteDialog extends StatefulWidget {
  const _ByteDialog(this.hex);
  final String hex;
  @override
  State<_ByteDialog> createState() => _ByteDialogState();
}

class _ByteDialogState extends State<_ByteDialog> {
  late final controller = TextEditingController(text: widget.hex);
  String? error;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void apply() {
    final tokens = controller.text.trim().split(RegExp(r'\s+'));
    final pairs = RegExp(r'^(?:[0-9A-Fa-f]{2})+$');
    final result = <int>[];
    for (final token in tokens) {
      if (!pairs.hasMatch(token)) {
        setState(() => error = '每个字节需两位十六进制数，可用空格或换行分隔');
        return;
      }
      for (var i = 0; i < token.length; i += 2) {
        result.add(int.parse(token.substring(i, i + 2), radix: 16));
      }
    }
    Navigator.pop(context, List<int>.unmodifiable(result));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('编辑 ESC/POS 原始字节'),
    content: SizedBox(
      width: 420,
      child: TextField(
        controller: controller,
        autofocus: true,
        maxLines: 6,
        style: const TextStyle(fontFamily: 'monospace'),
        decoration: InputDecoration(
          hintText: '例如 1B 40',
          errorText: error,
          errorMaxLines: 2,
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: apply, child: const Text('应用字节')),
    ],
  );
}
