import 'dart:typed_data';

import 'package:koi_printer_command/src/model/koi_print_document.dart';
import 'package:koi_printer_command/src/model/koi_print_element.dart';

/// Copies mutable collections and bytes; immutable scalar elements can be
/// shared.
KoiPrintDocument koiSnapshotDocument(KoiPrintDocument source) =>
    switch (source) {
      KoiTicketDocument() => source.copyWith(
        elements: List.unmodifiable(source.elements.map(_ticket)),
      ),
      KoiLabelDocument() => source.copyWith(
        elements: List.unmodifiable(source.elements.map(_label)),
      ),
    };
KoiTicketElement _ticket(KoiTicketElement element) => switch (element) {
  KoiTicketForEachElement() => element.copyWith(
    templates: List.unmodifiable(element.templates.map(_ticket)),
  ),
  KoiTextRowElement() => element.copyWith(
    columns: List.unmodifiable(element.columns),
  ),
  KoiTicketImageElement() => element.copyWith(
    imageBytes: Uint8List.fromList(element.imageBytes).asUnmodifiableView(),
  ),
  KoiRawBytesElement() => element.copyWith(
    bytes: List.unmodifiable(element.bytes),
  ),
  KoiQrCodeElement() => element.copyWith(
    rawData: element.rawData == null
        ? null
        : List<int>.unmodifiable(element.rawData!),
  ),
  _ => element,
};
KoiLabelElement _label(KoiLabelElement element) => switch (element) {
  KoiLabelForEachElement() => element.copyWith(
    templates: List.unmodifiable(element.templates.map(_label)),
  ),
  KoiLabelImageElement() => element.copyWith(
    imageBytes: Uint8List.fromList(element.imageBytes).asUnmodifiableView(),
  ),
  _ => element,
};

/// Recursively snapshots JSON-like template data without retaining mutable
/// lists.
Object? koiSnapshotValue(Object? value) => switch (value) {
  Map() => Map<String, dynamic>.unmodifiable(
    value.map((key, value) => MapEntry(key as String, koiSnapshotValue(value))),
  ),
  List() => List<Object?>.unmodifiable(value.map(koiSnapshotValue)),
  _ => value,
};
