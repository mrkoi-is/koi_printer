import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

void main() {
  test(
    'fixed-position encoders reject incomplete forms before reading fields',
    () {
      for (final (id, forms) in [
        (
          'GS ( E <fn=8>',
          KoiNativeCommandCatalog.forProtocol(KoiCommandProtocol.escPos),
        ),
        (
          'SET GPI',
          KoiNativeCommandCatalog.forProtocol(KoiCommandProtocol.tspl),
        ),
        (
          'FONT-GROUP',
          KoiNativeCommandCatalog.forProtocol(KoiCommandProtocol.cpcl),
        ),
        ('~DB', KoiNativeCommandCatalog.forProtocol(KoiCommandProtocol.zpl)),
        (
          'setvar device.user_vars.create',
          KoiNativeCommandCatalog.forZebraSgd(KoiCommandProtocol.zpl),
        ),
      ]) {
        final form = forms.singleWhere((form) => form.id == id);
        final fields = [
          for (final argument in form.arguments) argument.example,
        ];
        expect(form.encode(fields), isNotEmpty, reason: id);
        for (final incomplete in [
          fields.take(fields.length - 1).toList(),
          [...fields, 'extra'],
        ]) {
          expect(
            () => form.encode(incomplete),
            throwsA(
              isA<FormatException>().having(
                (error) => error.message,
                'message',
                '$id 需要 ${fields.length} 个参数',
              ),
            ),
          );
        }
      }
    },
  );

  for (final protocol in KoiCommandProtocol.values) {
    test('$protocol native form boundaries are handled explicitly', () {
      for (final command in [
        ...KoiNativeCommandCatalog.forProtocol(protocol),
        ...KoiNativeCommandCatalog.forZebraSgd(protocol),
      ]) {
        final defaults = [
          for (final argument in command.arguments) argument.example,
        ];
        for (final (index, argument) in command.arguments.indexed) {
          final min = argument.minimum;
          final max = argument.maximum;
          final reason = '${command.id} / ${argument.label}';
          for (final outside in [
            if (min != null) '${min - 1}',
            if (max != null) '${max + 1}',
            if (argument.choices.isNotEmpty) '<invalid choice>',
          ]) {
            expect(
              () => command.encode([...defaults]..[index] = outside),
              throwsFormatException,
              reason: '$reason / $outside',
            );
          }
          final samples = {
            ...argument.choices,
            if (min != null) '$min',
            if (max != null) '$max',
            if (argument.canOmitNumber) '',
            if (argument.isHexadecimal) ...['', '00', '4142', 'A', 'FF'],
            if (min == null &&
                argument.choices.isEmpty &&
                !argument.isHexadecimal) ...[
              '',
              'sample',
              'A"B',
              'é',
              '中文',
              '🙂',
              'A\nB',
              'A\rB',
              'A\x00B',
            ],
          }..remove(argument.example);
          for (final value in samples) {
            try {
              final bytes = command.encode([...defaults]..[index] = value);
              final emptyText =
                  protocol == KoiCommandProtocol.escPos &&
                  command.id == 'TEXT' &&
                  value.isEmpty;
              expect(bytes.isEmpty, emptyText, reason: '$reason / $value');
            } on FormatException {
              // The selected value can depend on the other form parameters.
            }
          }
        }
      }
    });
  }
}
