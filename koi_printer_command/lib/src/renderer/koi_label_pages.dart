import 'package:koi_printer_command/src/model/koi_print_document.dart';
import 'package:koi_printer_command/src/model/koi_print_element.dart';
import 'package:koi_printer_command/src/model/koi_types.dart';

final _tsplPrint = RegExp(
  r'^PRINT\s+\d+(?:\s*,\s*\d+)?$',
  caseSensitive: false,
);
final _cpclPrint = RegExp(r'^(?:PRINT|END)$', caseSensitive: false);
final _zplFormatBoundary = RegExp(r'\^XA|\^XZ');
final _zplPrefixChange = RegExp(r'[\^~]C[CDT]');

/// Checks that a text raw job contains only complete, standard-prefix frames.
bool koiIsCompleteRawZpl(String commands) {
  if (_zplPrefixChange.hasMatch(commands) ||
      commands.codeUnits.any(
        (unit) => unit > 126 || (unit < 32 && ![9, 10, 13].contains(unit)),
      )) {
    return false;
  }
  var end = 0;
  var inFormat = false;
  for (final marker in _zplFormatBoundary.allMatches(commands)) {
    if (inFormat) {
      if (marker[0] != '^XZ') return false;
    } else if (marker[0] != '^XA' ||
        commands.substring(end, marker.start).trim().isNotEmpty) {
      return false;
    }
    inFormat = !inFormat;
    end = marker.end;
  }
  return end > 0 && !inFormat && commands.substring(end).trim().isEmpty;
}

/// Whether an explicit raw command takes responsibility for printing.
bool koiHasRawLabelPrint(
  KoiLabelDocument document,
  KoiCommandProtocol protocol,
) {
  if (protocol == KoiCommandProtocol.zpl) {
    return document.elements.whereType<KoiRawCommandElement>().any(
      (element) => koiIsCompleteRawZpl(element.command),
    );
  }
  final pattern = protocol == KoiCommandProtocol.cpcl ? _cpclPrint : _tsplPrint;
  return document.elements.whereType<KoiRawCommandElement>().any(
    (element) => element.command
        .split('\n')
        .any((line) => pattern.hasMatch(line.trim())),
  );
}

/// Builds an independently printable page for every structured PRINT boundary.
///
/// Drawing elements following PRINT start a new page. Feed, beep and cut after
/// a boundary belong to the preceding page. CPCL must receive those commands
/// before terminating that session. Consecutive TSPL PRINT commands reuse the
/// preceding image buffer. A drawing-only page gets an implicit PRINT.
/// Low-level callers can render setup or utility commands as a fragment.
List<KoiLabelDocument> koiPlanLabelPages(
  KoiLabelDocument document,
  KoiCommandProtocol protocol, {
  bool requirePrint = false,
}) {
  final elements = document.elements;
  final setup = elements.firstOrNull;
  if (setup is! KoiLabelSetupElement ||
      elements.whereType<KoiLabelSetupElement>().length != 1) {
    throw const FormatException('Exactly one leading label setup is required');
  }
  if (protocol == KoiCommandProtocol.zpl &&
      elements.any((element) => element is KoiRawCommandElement)) {
    if (elements
        .skip(1)
        .any(
          (element) =>
              element is! KoiRawCommandElement ||
              !koiIsCompleteRawZpl(element.command),
        )) {
      throw const FormatException(
        'Use only complete raw ZPL formats or only structured elements',
      );
    }
    return [document];
  }
  if (koiHasRawLabelPrint(document, protocol)) {
    if (elements.any((element) => element is KoiLabelPrintElement)) {
      throw const FormatException(
        'Do not mix raw and structured label print commands',
      );
    }
    return [document];
  }

  final pages = <List<KoiLabelElement>>[];
  var body = <KoiLabelElement>[];
  var hasDrawing = false;
  for (final element in elements.skip(1)) {
    if (element is KoiLabelPrintElement) {
      if (protocol == KoiCommandProtocol.tspl &&
          body.isEmpty &&
          pages.isNotEmpty) {
        pages.last.add(element);
        continue;
      }
      pages.add([setup, ...body, element]);
      body = [];
      hasDrawing = false;
    } else if (element is KoiLabelFeedElement ||
        element is KoiLabelBeepElement ||
        element is KoiLabelCutElement) {
      if (pages.isEmpty || body.isNotEmpty) {
        body.add(element);
      } else if (protocol == KoiCommandProtocol.cpcl) {
        final page = pages.last;
        page.insert(page.length - 1, element);
      } else {
        pages.last.add(element);
      }
    } else {
      body.add(element);
      hasDrawing = hasDrawing || element is! KoiRawCommandElement;
    }
  }
  if (hasDrawing) {
    pages.add([setup, ...body, const KoiLabelPrintElement()]);
  } else if (pages.isEmpty) {
    if (requirePrint) {
      throw const FormatException('Label job has no drawing or print command');
    }
    return [document];
  } else {
    pages.last.addAll(body);
  }
  return [for (final page in pages) document.copyWith(elements: page)];
}
