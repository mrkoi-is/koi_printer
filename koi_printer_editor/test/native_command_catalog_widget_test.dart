import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/widgets/native_command_dialog.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('ZPL Code 93 field encodes edited ASCII bytes with shifts', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.zpl),
        ),
      ),
    );
    await tester.enterText(
      find.widgetWithText(TextField, '查找指令'),
      '^FD <Code 93>',
    );
    await tester.pump();
    final field = find.widgetWithText(TextField, 'ASCII 字节（十六进制）');
    await tester.ensureVisible(field);
    await tester.enterText(field, '00 61 3F 7F');
    tester
        .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, '添加到序列'))
        .onPressed!();
    await tester.pump();
    final preview = tester.widget<SelectableText>(find.byType(SelectableText));
    final bytes = preview.data!
        .split(' ')
        .map((hex) => int.parse(hex, radix: 16));
    expect(ascii.decode(bytes.toList()), "^FH_^FD'U)A'J'T");
  });

  testWidgets('CPCL edits fractional label and stored-format parameters', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.cpcl),
        ),
      ),
    );
    final search = find.widgetWithText(TextField, '查找指令');
    final add = find.widgetWithText(OutlinedButton, '添加到序列');
    await tester.enterText(search, '!');
    await tester.pump();
    for (final (label, value) in [('横向偏移', '.56'), ('标签高度', '22.125')]) {
      final field = find.widgetWithText(TextField, label);
      expect(tester.widget<TextField>(field).keyboardType.decimal, isTrue);
      await tester.ensureVisible(field);
      await tester.enterText(field, value);
    }
    tester.widget<OutlinedButton>(add).onPressed!();
    await tester.pump();

    for (final command in [
      'PRINT',
      '! UTILITIES',
      'CONTRAST',
      'END',
      '! UF <fields>',
    ]) {
      await tester.ensureVisible(search);
      await tester.enterText(search, command);
      await tester.pump();
      if (command == '! UTILITIES' || command == '! UF <fields>') {
        expect(find.text('设备管理指令'), findsOneWidget);
      }
      if (command == '! UF <fields>') {
        final field = find.widgetWithText(TextField, '替换值（每行一项，可留空行）');
        expect(tester.widget<TextField>(field).maxLines, 4);
        await tester.ensureVisible(field);
        await tester.enterText(field, '75 5\n7\n\nText');
      }
      tester.widget<OutlinedButton>(add).onPressed!();
      await tester.pump();
    }
    final preview = tester.widget<SelectableText>(find.byType(SelectableText));
    final bytes = preview.data!
        .split(RegExp(r'\s+'))
        .map(
          (hex) => int.parse(hex, radix: 16),
        );
    expect(
      ascii.decode(bytes.toList()),
      '! 0.56 200 200 22.125 1\r\nPRINT\r\n'
      '! UTILITIES\r\nCONTRAST 0\r\nEND\r\n'
      '! UF E:LABEL.FMT\r\n75 5\r\n7\r\n\r\nText\r\n',
    );
  });

  testWidgets('CPCL MCR shows the reply mode selected in the editor', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.cpcl),
        ),
      ),
    );
    await tester.enterText(
      find.widgetWithText(TextField, '查找指令'),
      '! U1 MCR',
    );
    await tester.pump();
    final field = find.widgetWithText(DropdownButtonFormField<String>, '返回方式');
    final dropdown = find.descendant(
      of: field,
      matching: find.byType(DropdownButton<String>),
    );
    final replyNotice = find.text('设备会返回响应');
    expect(tester.widget<DropdownButton<String>>(dropdown).value, 'QUERY');
    expect(replyNotice, findsNothing);

    final add = find.widgetWithText(OutlinedButton, '添加到序列');
    tester.widget<DropdownButton<String>>(dropdown).onChanged!('');
    await tester.pump();
    expect(replyNotice, findsOneWidget);
    tester.widget<OutlinedButton>(add).onPressed!();
    await tester.pump();
    final preview = find.byType(SelectableText);
    final direct = ascii
        .encode('! U1 MCR 80 T1 SINGLE TN\r\n')
        .map((byte) => byte.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join(' ');
    expect(tester.widget<SelectableText>(preview).data, direct);

    tester.widget<DropdownButton<String>>(dropdown).onChanged!('QUERY');
    await tester.pump();
    expect(replyNotice, findsNothing);
    tester.widget<OutlinedButton>(add).onPressed!();
    await tester.pump();
    final deferred = ascii
        .encode('! U1 MCR 80 T1 QUERY SINGLE TN\r\n')
        .map((byte) => byte.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join(' ');
    expect(tester.widget<SelectableText>(preview).data, '$direct\n$deferred');
  });

  testWidgets('Zebra object query can use the default name and filename mode', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.zpl),
        ),
      ),
    );
    await tester.enterText(
      find.widgetWithText(TextField, '查找指令'),
      '^HZ <object>',
    );
    await tester.pump();
    final mode = tester.widget<DropdownButtonFormField<String>>(
      find.widgetWithText(
        DropdownButtonFormField<String>,
        '长文件名（可省略）',
      ),
    );
    expect(mode.initialValue, '');
    tester
        .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, '添加到序列'))
        .onPressed!();
    await tester.pump();
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      '5E 48 5A 4F 2C 52 3A 53 41 4D 50 4C 45 2E 47 52 46',
    );
    await tester.enterText(
      find.widgetWithText(TextField, '存储设备、文件名（可省略）和扩展名'),
      'E:.PNG',
    );
    tester
        .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, '添加到序列'))
        .onPressed!();
    await tester.pump();
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      contains('5E 48 5A 4F 2C 45 3A 2E 50 4E 47'),
    );
  });

  testWidgets('TSPL RFID can omit the offset and read prompt', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.tspl),
        ),
      ),
    );
    await tester.enterText(
      find.widgetWithText(TextField, '查找指令'),
      'RFID READ <UHF>',
    );
    await tester.pump();
    for (final label in ['起始偏移（16 位字，可省略）', '回包前缀（可省略）']) {
      final control = find.widgetWithText(TextField, label);
      await tester.ensureVisible(control);
      await tester.enterText(control, '');
    }
    tester
        .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, '添加到序列'))
        .onPressed!();
    await tester.pump();
    final expected = ascii
        .encode('RFID READ,0,H,,12,EPC\r\n')
        .map((byte) => byte.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join(' ');
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      expected,
    );
  });

  testWidgets('Zebra directory can select stored fonts and column mode', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.zpl),
        ),
      ),
    );
    await tester.enterText(find.widgetWithText(TextField, '查找指令'), '^HW');
    await tester.pump();
    await tester.enterText(
      find.widgetWithText(TextField, '目录匹配（可省略）'),
      'Z:?.FNT',
    );
    final outputMode = tester.widget<DropdownButton<String>>(
      find.descendant(
        of: find.widgetWithText(
          DropdownButtonFormField<String>,
          '目录输出格式（可省略）',
        ),
        matching: find.byType(DropdownButton<String>),
      ),
    );
    expect(outputMode.items!.map((item) => item.value), ['', 'c', 'd']);
    outputMode.onChanged!('c');
    tester
        .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, '添加到序列'))
        .onPressed!();
    await tester.pump();
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      '5E 48 57 5A 3A 3F 2E 46 4E 54 2C 63',
    );
  });

  testWidgets('Epson legacy NV read accepts a two-byte address and length', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.escPos),
        ),
      ),
    );
    await tester.enterText(find.widgetWithText(TextField, '查找指令'), 'FS g 2');
    await tester.pump();
    await tester.enterText(find.widgetWithText(TextField, '起始地址'), '259');
    await tester.enterText(find.widgetWithText(TextField, '读取字节数'), '258');
    await tester.pump();

    expect(find.text('设备管理指令'), findsOneWidget);
    expect(find.text('设备会返回响应'), findsOneWidget);
    tester
        .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, '添加到序列'))
        .onPressed!();
    await tester.pump();
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      '1C 67 32 00 03 01 00 00 02 01',
    );
  });

  testWidgets('CPCL PDF417 can omit numeric and compression options', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.cpcl),
        ),
      ),
    );
    final search = find.widgetWithText(TextField, '查找指令');
    await tester.enterText(search, 'VBARCODE PDF-417');
    await tester.pump();

    final optionalNumbers = find.byWidgetPredicate(
      (widget) =>
          widget is TextField && widget.decoration?.hintText == '留空使用设备默认值',
    );
    expect(optionalNumbers, findsNWidgets(5));
    for (final number in tester.widgetList<TextField>(optionalNumbers)) {
      number.onChanged!('');
    }
    final mode = tester.widget<DropdownButton<String>>(
      find.byType(DropdownButton<String>),
    );
    expect(mode.items!.first.value, '');
    mode.onChanged!('');
    tester
        .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, '添加到序列'))
        .onPressed!();
    await tester.pump();

    final expected = ascii
        .encode('VBARCODE PDF-417 10 10\r\nABC\r\nENDPDF\r\n')
        .map((byte) => byte.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join(' ');
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      expected,
    );
  });

  for (final protocol in KoiCommandProtocol.values) {
    for (final sgd in [
      false,
      if (protocol == KoiCommandProtocol.cpcl ||
          protocol == KoiCommandProtocol.zpl)
        true,
    ]) {
      testWidgets(
        '${protocol.name}${sgd ? ' SGD' : ''} exposes and encodes every command form',
        (tester) async {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: NativeCommandDialog(initialProtocol: protocol),
              ),
            ),
          );
          if (sgd) {
            tester.widget<FilterChip>(find.byType(FilterChip)).onSelected!(
              true,
            );
            await tester.pump();
          }
          final commands = sgd
              ? KoiNativeCommandCatalog.forZebraSgd(protocol)
              : KoiNativeCommandCatalog.forProtocol(protocol);
          final chooser = find.byType(DropdownButton<KoiNativeCommand>);
          final search = find.widgetWithText(TextField, '查找指令');
          final searchInput = tester.widget<TextField>(search);
          expect(
            tester
                .widget<DropdownButton<KoiNativeCommand>>(chooser)
                .items!
                .map((item) => item.value!.id),
            commands.map((command) => command.id),
          );
          final fields = find.byWidgetPredicate(
            (widget) =>
                widget is TextFormField ||
                widget is DropdownButtonFormField<String>,
          );
          final add = find.widgetWithText(OutlinedButton, '添加到序列');
          for (final command in commands) {
            searchInput.controller!.text = command.id;
            searchInput.onChanged!(command.id);
            await tester.pump();
            expect(
              tester
                  .widget<DropdownButton<KoiNativeCommand>>(chooser)
                  .value!
                  .id,
              command.id,
            );
            expect(
              fields,
              findsNWidgets(command.arguments.length),
              reason: command.id,
            );
            for (final (index, argument) in command.arguments.indexed) {
              final control = fields.at(index);
              final reason = '${command.id} / ${argument.label}';
              if (argument.choices.isEmpty) {
                expect(
                  tester.widget<TextFormField>(control).initialValue,
                  argument.example,
                  reason: reason,
                );
                final input = tester.widget<TextField>(
                  find.descendant(
                    of: control,
                    matching: find.byType(TextField),
                  ),
                );
                expect(
                  input.decoration?.labelText,
                  argument.label,
                  reason: reason,
                );
                expect(
                  input.maxLines,
                  argument.isMultiline ? 4 : 1,
                  reason: reason,
                );
                expect(input.onChanged, isNotNull, reason: reason);
              } else {
                final field = tester.widget<DropdownButtonFormField<String>>(
                  control,
                );
                final dropdown = tester.widget<DropdownButton<String>>(
                  find.descendant(
                    of: control,
                    matching: find.byType(DropdownButton<String>),
                  ),
                );
                expect(
                  find.descendant(
                    of: control,
                    matching: find.text(argument.label),
                  ),
                  findsOneWidget,
                  reason: reason,
                );
                expect(field.initialValue, argument.example, reason: reason);
                expect(
                  dropdown.items!.map((item) => item.value),
                  argument.choices,
                  reason: reason,
                );
                expect(dropdown.onChanged, isNotNull, reason: reason);
              }
            }
            expect(
              find.text('设备管理指令'),
              findsNWidgets(command.deviceOperation ? 1 : 0),
              reason: command.id,
            );
            final values = [
              for (final argument in command.arguments) argument.example,
            ];
            expect(
              find.text('设备会返回响应'),
              findsNWidgets(command.expectsReplyFor(values) ? 1 : 0),
              reason: command.id,
            );
            tester.widget<OutlinedButton>(add).onPressed!();
            await tester.pump();
            final expected = command
                .encode(values)
                .take(1024)
                .map(
                  (byte) =>
                      byte.toRadixString(16).padLeft(2, '0').toUpperCase(),
                )
                .join(' ');
            expect(
              tester.widget<SelectableText>(find.byType(SelectableText)).data,
              expected,
              reason: command.id,
            );
            final remove = find.byWidgetPredicate(
              (widget) => widget is IconButton && widget.tooltip == '移除此条指令',
            );
            tester.widget<IconButton>(remove).onPressed!();
          }
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }
  }
}
