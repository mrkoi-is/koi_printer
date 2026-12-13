import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

KoiNativeCommand _form(KoiCommandProtocol protocol, String id) =>
    KoiNativeCommandCatalog.forProtocol(protocol)
        .singleWhere((c) => c.id == id);

void main() {
  test('the request preserves legacy bytes and records the next syntax', () {
    for (final protocol in KoiCommandProtocol.values) {
      for (final form in [
        ...KoiNativeCommandCatalog.forProtocol(protocol),
        ...KoiNativeCommandCatalog.forZebraSgd(protocol),
      ]) {
        final fields = [for (final field in form.arguments) field.example];
        final request = form.encodeRequest(fields);
        final reason = '$protocol / ${form.id}';
        expect(request.bytes, form.encode(fields), reason: reason);
        expect(
          request.reply != null,
          form.expectsReplyFor(fields),
          reason: reason,
        );
      }
    }
    final key = _form(
      KoiCommandProtocol.cpcl,
      '<ESC>}W1',
    ).encodeRequest(['224']);
    final date = _form(
      KoiCommandProtocol.cpcl,
      'GET-DATE',
    ).encodeRequest([], cpclSyntax: key.cpclSyntax);
    expect(date.bytes.first, 224);
    expect(date.reply, KoiNativeReplyFormat.cpclDate);
    expect(() => date.bytes[0] = 0, throwsUnsupportedError);
  });

  test('MCR uses the QUERY argument, independently of literal prefix text', () {
    for (final id in ['MCR', '! U1 MCR']) {
      final command = _form(KoiCommandProtocol.cpcl, id);
      final fields = [for (final arg in command.arguments) arg.example];
      expect(command.expectsReplyFor([]), isFalse);
      expect(command.encodeRequest(fields).reply, isNull);
      fields
        ..[4] = ''
        ..[11] = 'QUERY';
      expect(
        command.encodeRequest(fields).reply,
        KoiNativeReplyFormat.cpclMagneticReader,
      );
      expect(() => command.encodeRequest([]), throwsFormatException);
    }
  });

  test('the selector can switch a normal query to a block exchange', () {
    final form = _form(KoiCommandProtocol.escPos, 'GS ( E <fn=14>');
    final values = ['48'];
    final first = form.encodeRequest(values);
    values[0] = '65';
    final next = form.encodeRequest(values);
    expect((first.reply! as KoiEscPosSelectedReply).value, 48);
    expect(next.reply, KoiEscPosHandshake.bluetoothName);
    expect(KoiEscPosHandshake.forRequest(next.bytes), next.reply);
    expect(
      _form(KoiCommandProtocol.escPos, 'NAK').encodeRequest([]).reply,
      KoiNativeReplyFormat.escPosRetry,
    );
  });

  test('SGD uses the normalized variable name for both wire and reply', () {
    final form = KoiNativeCommandCatalog.forZebraSgd(KoiCommandProtocol.zpl)
        .singleWhere((c) => c.id == 'getvar device.user_vars.*');
    final request = form.encodeRequest(['Test.Key']);
    expect((request.reply! as KoiSgdReply).name, 'device.user_vars.test_key');
    expect(
      String.fromCharCodes(request.bytes),
      contains('"device.user_vars.test_key"'),
    );
  });

  test('host verification retains binary markers across syntax changes', () {
    final form = _form(KoiCommandProtocol.zpl, '^HV <binary>');
    final values = ['0', '8', '00 41', 'ff', 'F'];
    final request = form.encodeRequest(
      values,
      zplSyntax: KoiZplSyntax(formatPrefix: 47, delimiter: 59),
    );
    final reply = request.reply! as KoiZplVerificationReply;
    values.clear();
    expect(reply.header, [0, 65]);
    expect(reply.trailer, [255]);
    expect(reply.count, 8);
    expect(reply.perLabel, isFalse);
    expect(() => reply.header[0] = 42, throwsUnsupportedError);
  });
}
