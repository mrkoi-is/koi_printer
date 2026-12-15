import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/state/editor_state.dart';
import 'package:koi_printer_editor/widgets/native_command_dialog.dart';
import 'package:koi_printer_editor/widgets/remote_print_dialog.dart';
import 'package:koi_printer_editor/widgets/template_gallery_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class TopToolbar extends StatelessWidget {
  const TopToolbar({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<EditorState>();
    final theme = Theme.of(context);

    return Container(
      height: 56,
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Icon(Icons.print, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Text(
            'Koi Printer Studio',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(width: 16),
          TextButton.icon(
            icon: const Icon(Icons.grid_view, size: 18),
            label: const Text('模板大厅'),
            onPressed: () {
              showDialog<void>(
                context: context,
                builder: (_) => ChangeNotifierProvider.value(
                  value: state,
                  child: const TemplateGalleryDialog(),
                ),
              );
            },
          ),
          const SizedBox(width: 8),
          const VerticalDivider(width: 1, indent: 12, endIndent: 12),
          const SizedBox(width: 8),

          // 纸张尺寸下拉选择框
          if (state.document case final KoiTicketDocument doc)
            DropdownButton<KoiPaperSize>(
              value: doc.paperSize,
              underline: const SizedBox(),
              items:
                  {
                        KoiPaperSize.mm58,
                        KoiPaperSize.mm80,
                        KoiPaperSize.custom(100),
                        doc.paperSize,
                      }
                      .map(
                        (size) => DropdownMenuItem(
                          value: size,
                          child: Text(
                            '${size.widthMm}mm / ${size.widthDots} dots',
                          ),
                        ),
                      )
                      .toList(),
              onChanged: (value) {
                if (value != null) state.updatePaperSize(value);
              },
            ),

          if (!state.isTicketMode)
            DropdownButton<KoiCommandProtocol>(
              value: state.targetProtocol,
              items: const [
                DropdownMenuItem(
                  value: KoiCommandProtocol.tspl,
                  child: Text('TSPL'),
                ),
                DropdownMenuItem(
                  value: KoiCommandProtocol.cpcl,
                  child: Text('CPCL'),
                ),
                DropdownMenuItem(
                  value: KoiCommandProtocol.zpl,
                  child: Text('ZPL'),
                ),
              ],
              onChanged: (value) {
                if (value != null) state.setTargetProtocol(value);
              },
            ),
          const Tooltip(
            message: '预览按点宽与 DPI 缩放，打印机原生字体与固件码图可能存在差异',
            child: Icon(Icons.info_outline, size: 16),
          ),
          if (state.isPreviewMode)
            IconButton(
              icon: Icon(
                state.previewProfile == null
                    ? Icons.settings_outlined
                    : Icons.settings,
              ),
              tooltip: '预览机型 · ${state.previewProfile?.name ?? '通用'}',
              onPressed: () => _choosePreviewProfile(context, state),
            ),
          if (state.manifest.migrationDiagnostics.isNotEmpty)
            Tooltip(
              message: state.manifest.migrationDiagnostics.join('\n'),
              child: const Icon(Icons.history, color: Colors.orange, size: 16),
            ),
          const Spacer(),

          // 预览模式切换
          Row(
            children: [
              Text(
                '编辑',
                style: TextStyle(
                  color: state.isPreviewMode
                      ? Colors.grey
                      : theme.colorScheme.primary,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Switch(
                value: state.isPreviewMode,
                onChanged: (_) =>
                    context.read<EditorState>().togglePreviewMode(),
                activeTrackColor: theme.colorScheme.primary,
              ),
              Text(
                '预览 (假数据)',
                style: TextStyle(
                  color: state.isPreviewMode
                      ? theme.colorScheme.primary
                      : Colors.grey,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(width: 8),
          IconButton(
            icon: const Icon(Icons.data_object),
            tooltip: '配置测试数据 (Mock Data)',
            onPressed: () => _showMockDataEditor(context, state),
          ),
          IconButton(
            icon: const Icon(Icons.terminal),
            tooltip: '配置原生指令',
            onPressed: () => showDialog<void>(
              context: context,
              builder: (ctx) => NativeCommandDialog(
                onProof: (program, strict, firmware) => showDialog<void>(
                  context: ctx,
                  builder: (_) => ChangeNotifierProvider.value(
                    value: state,
                    child: RemotePrintDialog(
                      program: program,
                      strict: strict,
                      firmware: firmware,
                    ),
                  ),
                ),
                profile: state.previewProfile,
                initialProtocol: state.isTicketMode
                    ? KoiCommandProtocol.escPos
                    : state.targetProtocol,
              ),
            ),
          ),
          const SizedBox(width: 16),
          // Undo / Redo
          IconButton(
            icon: const Icon(Icons.undo),
            onPressed: state.canUndo
                ? () => context.read<EditorState>().undo()
                : null,
            tooltip: '撤销',
          ),
          IconButton(
            icon: const Icon(Icons.redo),
            onPressed: state.canRedo
                ? () => context.read<EditorState>().redo()
                : null,
            tooltip: '重做',
          ),

          const SizedBox(width: 16),
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: '模板基础设置',
            onPressed: () => _showMetadataEditor(context, state),
          ),
          TextButton.icon(
            icon: const Icon(Icons.cloud_upload),
            label: const Text('保存到本地模板库'),
            onPressed: () => _showSaveToCloudDialog(context, state),
          ),
          TextButton.icon(
            icon: const Icon(Icons.send_to_mobile),
            label: const Text('真机打样'),
            onPressed: () {
              showDialog<void>(
                context: context,
                builder: (_) => ChangeNotifierProvider.value(
                  value: state,
                  child: const RemotePrintDialog(),
                ),
              );
            },
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            onPressed: () {
              // 构建完整的模板清单信封 (复用当前加载的 manifest 身份)
              final manifest = state.manifest;
              final jsonStr = manifest.toJsonString();

              showDialog<void>(
                context: context,
                builder: (ctx) {
                  return AlertDialog(
                    title: const Text('导出模板清单 (Manifest)'),
                    content: SizedBox(
                      width: 600,
                      height: 400,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '包含: 模板元数据 + Schema (${manifest.schema.length} 字段) + 打印文档',
                            style: TextStyle(
                              color: Colors.grey.shade600,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: Colors.grey.shade100,
                                border: Border.all(color: Colors.grey.shade300),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: SingleChildScrollView(
                                child: SelectableText(
                                  jsonStr,
                                  style: const TextStyle(
                                    fontFamily: koiPrintingFontFamily,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('关闭'),
                      ),
                      FilledButton.icon(
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: jsonStr));
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            const SnackBar(content: Text('已复制到剪贴板！')),
                          );
                        },
                        icon: const Icon(Icons.copy, size: 16),
                        label: const Text('复制 JSON'),
                      ),
                    ],
                  );
                },
              );
            },
            icon: const Icon(Icons.save_alt, size: 18),
            label: const Text('导出模板'),
          ),
        ],
      ),
    );
  }

  Future<void> _choosePreviewProfile(
    BuildContext context,
    EditorState state,
  ) async {
    final database = KoiPrinterProfileDb();
    try {
      await database.loadFromAsset();
    } on Object catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('无法加载机型配置 $error')));
      }
      return;
    }
    if (!context.mounted) return;
    final profiles = database.profiles.where(
      (profile) => profile.protocols.contains(state.targetProtocol),
    );
    final selected = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('预览机型'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialogContext, ''),
            child: const Text('通用'),
          ),
          if (state.targetProtocol == KoiCommandProtocol.tspl ||
              state.targetProtocol == KoiCommandProtocol.cpcl)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, 'host-text'),
              child: Row(
                children: [
                  Icon(
                    state.rasterizeLabelChinese
                        ? Icons.check_box
                        : Icons.check_box_outline_blank,
                  ),
                  const SizedBox(width: 8),
                  const Text('强制在主机渲染中文'),
                ],
              ),
            ),
          for (final profile in profiles)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, profile.id),
              child: Text(profile.name),
            ),
        ],
      ),
    );
    if (context.mounted && selected != null) {
      if (selected == 'host-text') {
        state.setRasterizeLabelChinese(!state.rasterizeLabelChinese);
      } else {
        state.setPreviewProfile(database.findById(selected));
      }
    }
  }

  void _showSaveToCloudDialog(BuildContext context, EditorState state) {
    final idCtrl = TextEditingController(text: state.currentManifestId);
    final nameCtrl = TextEditingController(text: state.currentManifestName);
    final descCtrl = TextEditingController(
      text: state.currentManifestDescription,
    );
    var isSaving = false;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              title: const Text('保存到本地模板库 (Save locally)'),
              content: SizedBox(
                width: 400,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: idCtrl,
                      decoration: const InputDecoration(
                        labelText: '模板 ID (唯一标识)',
                      ),
                      enabled: !isSaving && !state.isPreviewMode,
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(labelText: '模板名称'),
                      enabled: !isSaving && !state.isPreviewMode,
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: descCtrl,
                      decoration: const InputDecoration(labelText: '模板描述'),
                      maxLines: 2,
                      enabled: !isSaving && !state.isPreviewMode,
                    ),
                    if (isSaving) ...[
                      const SizedBox(height: 24),
                      const Center(child: CircularProgressIndicator()),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSaving ? null : () => Navigator.pop(ctx),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: isSaving
                      ? null
                      : () async {
                          final id = idCtrl.text.trim();
                          final name = nameCtrl.text.trim();
                          if (id.isEmpty || name.isEmpty) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(content: Text('ID 和名称不能为空')),
                            );
                            return;
                          }

                          setState(() => isSaving = true);

                          final manifest = state.manifest.copyWith(
                            id: id,
                            name: name,
                            description: descCtrl.text.trim(),
                          );

                          try {
                            await state.repository.save(manifest);
                            state.updateManifestMetadata(
                              id: id,
                              name: name,
                              description: descCtrl.text.trim(),
                            );
                            if (ctx.mounted) {
                              Navigator.pop(ctx);
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('已成功保存到本地模板库！')),
                              );
                            }
                          } on Object catch (e) {
                            if (ctx.mounted) {
                              setState(() => isSaving = false);
                              ScaffoldMessenger.of(ctx).showSnackBar(
                                SnackBar(content: Text('保存失败: $e')),
                              );
                            }
                          }
                        },
                  child: const Text('确认保存'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showMetadataEditor(BuildContext context, EditorState state) {
    var ticketCodePage = switch (state.document) {
      KoiTicketDocument(:final codePage) => codePage,
      KoiLabelDocument() => null,
    };
    final idCtrl = TextEditingController(text: state.currentManifestId);
    final nameCtrl = TextEditingController(text: state.currentManifestName);
    final categoryCtrl = TextEditingController(
      text: state.currentManifestCategory,
    );
    final descCtrl = TextEditingController(
      text: state.currentManifestDescription,
    );

    showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('模板基础设置 (Metadata)'),
          scrollable: true,
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: idCtrl,
                  decoration: const InputDecoration(labelText: '模板 ID (英文/数字)'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: '模板名称 (Name)'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: categoryCtrl,
                  decoration: const InputDecoration(labelText: '分类 (Category)'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: descCtrl,
                  decoration: const InputDecoration(
                    labelText: '描述 (Description)',
                  ),
                  maxLines: 3,
                ),
                if (ticketCodePage != null) ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<KoiCodePage>(
                    initialValue: ticketCodePage,
                    decoration: const InputDecoration(labelText: '小票字符代码页'),
                    items: [
                      for (final page in KoiCodePage.values)
                        DropdownMenuItem(
                          value: page,
                          child: Text(
                            page == KoiCodePage.thai42
                                ? 'Thai42（泰语机型）'
                                : page.name.toUpperCase(),
                          ),
                        ),
                    ],
                    onChanged: (page) => ticketCodePage = page,
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                final id = idCtrl.text.trim();
                final name = nameCtrl.text.trim();
                if (id.isEmpty || name.isEmpty) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(content: Text('模板 ID 和名称不能为空')),
                  );
                  return;
                }
                context.read<EditorState>().updateManifestMetadata(
                  id: id,
                  name: name,
                  category: categoryCtrl.text.trim(),
                  description: descCtrl.text.trim(),
                  ticketCodePage: ticketCodePage,
                );
                Navigator.pop(ctx);
              },
              child: const Text('保存'),
            ),
          ],
        );
      },
    );
  }

  void _showMockDataEditor(BuildContext context, EditorState state) {
    final ctrl = TextEditingController(
      text: const JsonEncoder.withIndent('  ').convert(state.mockData),
    );

    showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('配置测试数据 (Mock Data)'),
          content: SizedBox(
            width: 500,
            height: 400,
            child: TextField(
              controller: ctrl,
              maxLines: null,
              expands: true,
              style: const TextStyle(
                fontFamily: koiPrintingFontFamily,
                fontSize: 13,
              ),
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                hintText: '{\n  "key": "value"\n}',
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                try {
                  final data = jsonDecode(ctrl.text);
                  if (data is Map<String, dynamic>) {
                    context.read<EditorState>().updateMockData(data);
                    Navigator.pop(ctx);
                  } else {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      const SnackBar(
                        content: Text('错误：根节点必须是 JSON Object ({})'),
                      ),
                    );
                  }
                } on Object catch (e) {
                  ScaffoldMessenger.of(ctx)
                      .showSnackBar(SnackBar(content: Text('JSON 语法错误: $e')));
                }
              },
              child: const Text('应用'),
            ),
          ],
        );
      },
    );
  }
}
