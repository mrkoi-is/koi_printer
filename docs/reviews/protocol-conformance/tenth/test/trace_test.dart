import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';

// Observe the public importer and preview with no expected wire or decision
// supplied to the observer. The Python verifier checks every returned ID.
void main() {
  final base = Platform.environment['KOI_TENTH']!;
  test('all saved command inputs and preview traces', () async {
    final input = File('$base/inputs.jsonl');
    final output = File('$base/trace.jsonl').openWrite();
    var count = 0;
    try {
      await for (final line
          in input
              .openRead()
              .transform(utf8.decoder)
              .transform(const LineSplitter())) {
        final row = jsonDecode(line) as Map<String, dynamic>;
        final id = row['id'];
        late final KoiNativeProgram program;
        count++;
        try {
          program = KoiNativeProgram.fromJson(row['program']);
        } on FormatException {
          output.writeln(jsonEncode([id, 'rejected']));
          continue;
        }
        final reopened = KoiNativeProgram.fromJson(
          jsonDecode(jsonEncode(program.toJson())),
        );
        final request = reopened.steps.single.request;
        final z = request.zplSyntax;
        final c = request.cpclSyntax;
        final trace = KoiPreviewRenderer.nativeTrace(reopened).single;
        output.writeln(
          jsonEncode([
            id,
            'encoded',
            trace,
            request.reply != null,
            [
              z.formatPrefix,
              z.controlPrefix,
              z.delimiter,
              z.measurementUnit.name,
            ],
            [c.startKey, c.lineMode.name],
            base64Encode(reopened.bytes),
          ]),
        );
      }
    } finally {
      await output.close();
    }
    expect(count, 68382);
  }, timeout: const Timeout(Duration(minutes: 6)));
}
