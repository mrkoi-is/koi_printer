import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/services/template_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const original = KoiTemplateManifest(
    id: 'sample',
    name: 'Sample',
    version: 7,
    document: KoiTicketDocument(
      paperSize: KoiPaperSize.mm58,
      codePage: KoiCodePage.pc437,
      elements: [KoiTextElement(text: '{{x}}')],
    ),
    mockData: {'x': 'hello'},
    schema: [KoiTemplateField(key: 'x', label: 'X')],
    groups: [KoiTemplateGroup(label: 'G')],
  );
  test('EDT-07 migrates legacy records and retains damaged '
      'originals during save/delete', () async {
    SharedPreferences.setMockInitialValues({
      KoiLocalTemplateRepository.legacyKey: [original.toJsonString(), 'broken'],
    });
    final repository = KoiLocalTemplateRepository();
    final all = await repository.list();
    expect(all.single.toJson(), original.toJson());
    expect(repository.diagnostics, hasLength(1));
    await repository.save(original.copyWith(name: 'Updated'));
    final restored = (await repository.list()).single;
    expect(restored.toJson(), original.copyWith(name: 'Updated').toJson());
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getStringList(KoiLocalTemplateRepository.storageKey),
      contains('broken'),
    );
    expect(
      prefs.getStringList(KoiLocalTemplateRepository.legacyKey),
      hasLength(2),
    );
    await repository.delete('sample');
    expect(await repository.list(), isEmpty);
    expect(prefs.getStringList(KoiLocalTemplateRepository.storageKey), [
      'broken',
    ]);
  });
  test(
    'EDT-07 concurrent saves are serialized and invalid identity is rejected',
    () async {
      SharedPreferences.setMockInitialValues({});
      final repository = KoiLocalTemplateRepository();
      await Future.wait([
        repository.save(original),
        repository.save(original.copyWith(id: 'second')),
      ]);
      expect(await repository.list(), hasLength(2));
      await expectLater(
        repository.save(original.copyWith(id: '')),
        throwsFormatException,
      );
    },
  );
}
