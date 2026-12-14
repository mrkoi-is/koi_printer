// TSC TSPL/TSPL2 Programming Manual 3.0. Printed pages, add 18 for PDF.
// ../manuals.json records the URL and SHA-256. Page X specifies CR LF.
// Run in the workspace with the existing package configuration:
// dart docs/reviews/protocol-conformance/verification/tspl_extra.dart
import 'dart:convert';
import 'dart:io';

import 'package:koi_printer_command/koi_printer_command.dart';

typedef _Case = (int, String, List<String>, String, String, String);

const _port =
    '第409页给出输入端口1至4，第412页以GPI2为例。A2.15.111起。'
    '赋值写法参照第201页，未确认各端口独立赋值示例或实际电平。';
const _key =
    '第263页以按键值作条件。第326页机型表含该键，返回值表仅列KEY1至3。'
    '赋值写法参照第201页，未确认独立赋值示例及各机型键位。';

// Literal expectations are independent of command examples and metadata.
// Last field is an alternative BASIC right-hand operand, if applicable.
const _cases = <_Case>[
  (201, ':LABEL', ['START'], ':START\r\n', 'GOTO示例，第199页另见子程序标签，最长8字符。', ''),
  (
    192,
    '<assignment>',
    ['TOTAL', 'TOTAL+I'],
    'TOTAL=TOTAL+I\r\n',
    'DO示例的数值累加，未覆盖全部BASIC表达式。',
    '',
  ),
  (31, '@n=', ['1', '0001'], '@1="0001"\r\n', 'PRINT示例，第269页另列计数器初值语法。', ''),
  (191, 'EXITDO', [], 'EXITDO\r\n', 'DO循环内可选退出语句，第192页有条件退出示例。', ''),
  (
    187,
    'EXITFOR',
    [],
    'EXITFOR\r\n',
    '语法及参数表列出EXITFOR，描述另禁止中途跳出。未确认固件控制流行为。',
    '',
  ),
  (412, 'GPI1', ['A'], 'A=GPI1\r\n', _port, 'GPI1'),
  (412, 'GPI2', ['A'], 'A=GPI2\r\n', _port, 'GPI2'),
  (412, 'GPI3', ['A'], 'A=GPI3\r\n', _port, 'GPI3'),
  (412, 'GPI4', ['A'], 'A=GPI4\r\n', _port, 'GPI4'),
  (263, 'KEY4', ['A'], 'A=KEY4\r\n', _key, 'KEY4'),
  (263, 'KEY5', ['A'], 'A=KEY5\r\n', _key, 'KEY5'),
  (263, 'KEY6', ['A'], 'A=KEY6\r\n', _key, 'KEY6'),
];

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  final forms = KoiNativeCommandCatalog.forProtocol(KoiCommandProtocol.tspl);
  List<int> encode(String id, List<String> args) =>
      forms.singleWhere((command) => command.id == id).encode(args);

  if (_cases.length != 12 || _cases.map((row) => row.$2).toSet().length != 12) {
    throw StateError('Expected 12 distinct TSPL forms');
  }
  stdout.writeln(
    'protocol\tlocator\tform\texpectedHex\tobservedHex\targuments\t'
    'assignmentAliasHex\tbasis\tnote',
  );
  for (final (page, id, args, literal, note, operand) in _cases) {
    final expected = _hex(ascii.encode(literal));
    final actual = _hex(encode(id, args));
    final alias = operand.isEmpty
        ? ''
        : _hex(encode('<assignment>', ['A', operand]));
    final basis = operand.isEmpty ? '正文语法或示例' : '组合推导';
    final input = args.join(',');
    stdout.writeln(
      'tspl\t$page\t$id\t$expected\t$actual\t$input\t'
      '$alias\t$basis\t$note',
    );
    if (actual != expected || (operand.isNotEmpty && alias != expected)) {
      stderr.writeln('TSPL byte mismatch at page $page, form $id');
      exitCode = 1;
    }
  }
}
