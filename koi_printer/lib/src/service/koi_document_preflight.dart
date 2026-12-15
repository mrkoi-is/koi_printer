import 'package:koi_printer/src/koi_print_document_copies.dart';
import 'package:koi_printer/src/koi_printer_factory.dart';
import 'package:koi_printer/src/koi_template_engine.dart';
import 'package:koi_printer/src/model/koi_printer_profile.dart';
import 'package:koi_printer/src/preview/koi_zpl_label.dart';
import 'package:koi_printer/src/service/koi_compatibility.dart';
import 'package:koi_printer/src/service/koi_print_request.dart';
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';

/// Rebase a template or compiler issue on its request document or label page.
KoiDiagnostic atPrintLocation(String path, KoiDiagnostic diagnostic) =>
    KoiDiagnostic(
      diagnostic.code,
      diagnostic.message,
      path: diagnostic.path == 'document' ? path : '$path.${diagnostic.path}',
      property: diagnostic.property,
      isError: diagnostic.isError,
    );

/// Failure before a document can be split into independently encoded pages.
class KoiPreflightException implements Exception {
  /// Keeps the diagnostics that explain the rejection to all callers.
  const KoiPreflightException(this.diagnostics, {this.code = 'validation'});

  /// The same issues are shown by the editor and returned in receipts.
  final List<KoiDiagnostic> diagnostics;

  /// Distinguishes template expansion errors from document validation.
  final String code;
}

/// Deferred text rasterization for one snapshotted label.
typedef PrepareLabelPage = Future<KoiLabelDocument> Function(KoiLabelDocument);

/// Expanded, validated document and the compiler selected for this request.
/// Splitting is synchronous. Host fonts are loaded only when preparing a page.
typedef KoiDocumentPlan = ({
  List<KoiPrintDocument> pages,
  KoiCommandProtocol protocol,
  KoiCutBehavior? cut,
  List<KoiDiagnostic> diagnostics,
  KoiRenderResult Function(KoiPrintDocument) render,
  PrepareLabelPage? Function(KoiLabelDocument) preparationFor,
  String Function(int) pagePath,
});

/// Resolves the same document rules for editor preview and queue submission.
KoiDocumentPlan planKoiDocument(
  KoiPrintDocument source, {
  required Map<String, dynamic> data,
  required KoiPrintOptions options,
  required KoiPrinterProfile? profile,
  KoiFirmwareBinding? firmware,
  int index = 0,
  bool allowUnresolved = false,
  KoiConnectionType Function()? connection,
  KoiCommandRenderer? renderer,
  KoiCutBehavior? userCutBehavior,
  PrepareLabelPage? prepareZplLabel,
}) {
  final path = 'documents[$index]';
  final expansion = KoiTemplateEngine(allowUnresolved: allowUnresolved)
      .expand(koiSnapshotDocument(source), data);
  final diagnostics = [
    for (final item in expansion.diagnostics) atPrintLocation(path, item),
  ];
  if (diagnostics.any((d) => d.isError)) {
    throw KoiPreflightException(diagnostics, code: 'template');
  }
  final document = expansion.document;
  final protocol =
      options.protocol ??
      (document is KoiTicketDocument
          ? KoiCommandProtocol.escPos
          : profile?.protocols
                    .where((p) => p != KoiCommandProtocol.escPos)
                    .firstOrNull ??
                KoiCommandProtocol.tspl);
  Never reject(KoiDiagnostic issue) => throw KoiPreflightException([
    ...diagnostics,
    atPrintLocation(path, issue),
  ]);
  if ((protocol == KoiCommandProtocol.escPos) !=
      (document is KoiTicketDocument)) {
    reject(
      const KoiDiagnostic(
        'protocolMismatch',
        'Document type disagrees with protocol',
        property: 'protocol',
      ),
    );
  }
  if (profile != null && !profile.protocols.contains(protocol)) {
    reject(
      const KoiDiagnostic(
        'unsupported',
        'Profile does not support the requested protocol',
        property: 'protocol',
      ),
    );
  }
  if (renderer != null && renderer.protocol != protocol) {
    reject(
      const KoiDiagnostic(
        'protocolMismatch',
        'Renderer protocol disagrees with request',
        property: 'protocol',
      ),
    );
  }
  final compiler =
      renderer ?? KoiPrinterFactory.createRenderer(protocol, profile: profile);
  final normalized = switch (document) {
    KoiTicketDocument() => _resolveTicket(document, options, profile, reject),
    KoiLabelDocument() => normalizeKoiPrintDocumentCopies(document),
  };
  for (final issue in koiCompatibilityIssues(
    normalized,
    protocol,
    mode: options.compatibility,
    profileId: profile?.id,
    escPos: profile?.escPosCapabilities,
    firmware: firmware,
  )) {
    diagnostics.add(atPrintLocation(path, issue));
  }
  if (diagnostics.any((issue) => issue.isError)) {
    throw KoiPreflightException(diagnostics);
  }
  final rawLabel =
      normalized is KoiLabelDocument &&
      koiHasRawLabelPrint(normalized, protocol);
  if (normalized is KoiLabelDocument) {
    final problem = _labelProblem(
      normalized,
      protocol,
      options,
      profile,
      connection,
      raw: rawLabel,
    );
    if (problem != null) reject(problem);
  }
  final KoiCutBehavior? cut;
  final KoiPrintDocument prepared;
  final List<KoiPrintDocument> pages;
  try {
    cut = _resolveCut(
      normalized,
      compiler,
      profile,
      options.cutBehavior,
      userCutBehavior,
      diagnostics,
      rawLabel: rawLabel,
    );
    if (rawLabel && cut != null && cut != KoiCutBehavior.noCut) {
      reject(
        const KoiDiagnostic(
          'unsupported',
          'A label with raw print commands must control its own cut commands',
          property: 'cutBehavior',
        ),
      );
    }
    prepared = cut == null ? normalized : _withoutCut(normalized);
    if (protocol == KoiCommandProtocol.zpl && prepared is KoiLabelDocument) {
      final issues = const KoiZplRenderer().validate(
        prepared,
        hostText: true,
        dotsPerLine: profile?.dotsPerLine,
      );
      if (issues.any((d) => d.isError)) {
        throw KoiPreflightException([
          ...diagnostics,
          for (final issue in issues) atPrintLocation(path, issue),
        ]);
      }
    }
    pages = prepared is KoiLabelDocument
        ? koiPlanLabelPages(prepared, protocol, requirePrint: true)
        : [prepared];
  } on FormatException catch (error) {
    reject(KoiDiagnostic('validation', error.message));
  }
  final rasterizeChinese =
      options.rasterizeLabelChinese ??
      (profile?.rasterizeLabelChinese == true ||
          profile?.supportsChinese == false);
  PrepareLabelPage? preparationFor(KoiLabelDocument page) {
    if (protocol == KoiCommandProtocol.zpl) {
      if (rawLabel) return null;
      if (prepareZplLabel != null) return prepareZplLabel;
    } else if (!page.elements.any(
      (element) => koiLabelNeedsHostText(
        element,
        protocol: protocol,
        rasterizeChinese: rasterizeChinese,
      ),
    )) {
      return null;
    }
    return (label) => koiPrepareLabel(
      label,
      protocol: protocol,
      rasterizeChinese: rasterizeChinese,
      dotsPerLine: profile?.dotsPerLine,
    );
  }

  return (
    pages: pages,
    protocol: protocol,
    cut: cut,
    diagnostics: diagnostics,
    pagePath: (i) => prepared is KoiLabelDocument ? '$path.pages[$i]' : path,
    preparationFor: preparationFor,
    render: (page) => compiler.render(
      page,
      qrStrategy: options.qrStrategy,
      context: KoiRenderContext(
        qrStrategy: profile?.bestQrStrategy,
        dotsPerLine: protocol == KoiCommandProtocol.zpl
            ? profile?.dotsPerLine
            : null,
      ),
    ),
  );
}

KoiTicketDocument _resolveTicket(
  KoiTicketDocument document,
  KoiPrintOptions options,
  KoiPrinterProfile? profile,
  Never Function(KoiDiagnostic) reject,
) {
  final paper =
      options.paperSize ??
      (document.paperSizeExplicit || profile == null
          ? document.paperSize
          : KoiPaperSize(
              widthMm: profile.paperWidthMm,
              widthDots: profile.dotsPerLine,
              dpi: profile.dpi,
            ));
  if (profile != null && paper.widthDots > profile.dotsPerLine) {
    reject(
      const KoiDiagnostic(
        'paperWidth',
        'Document exceeds printer printable width',
        property: 'paperSize',
      ),
    );
  }
  return document.copyWith(
    paperSize: paper,
    elements: document.elements.map((element) {
      if (element is! KoiQrCodeElement) return element;
      final encoding =
          options.qrEncoding ??
          (element.encodingExplicit ? element.encoding : profile?.qrEncoding);
      if (encoding == null && options.qrStrategy == null) return element;
      return element.copyWith(encoding: encoding, strategy: options.qrStrategy);
    }).toList(),
  );
}

KoiDiagnostic? _labelProblem(
  KoiLabelDocument document,
  KoiCommandProtocol protocol,
  KoiPrintOptions options,
  KoiPrinterProfile? profile,
  KoiConnectionType Function()? connection, {
  required bool raw,
}) {
  if (options.paperSize != null) {
    return const KoiDiagnostic(
      'unsupported',
      'Set label media dimensions and DPI in the label setup',
      path: 'elements[0]',
      property: 'paperSize',
    );
  }
  final zpl = protocol == KoiCommandProtocol.zpl;
  if (zpl && raw && options.copies != 1) {
    return const KoiDiagnostic(
      'unsupported',
      'A raw ZPL format controls its own quantity',
      property: 'copies',
    );
  }
  if (zpl &&
      connection != null &&
      profile != null &&
      !profile.connections.contains(connection())) {
    return const KoiDiagnostic(
      'unsupported',
      'Printer profile does not support this connection for ZPL',
      property: 'connection',
    );
  }
  final setup = document.elements.firstOrNull;
  if (setup is! KoiLabelSetupElement || profile == null) return null;
  final structured = zpl
      ? !raw
      : document.elements
            .skip(1)
            .any(
              (element) =>
                  element is! KoiRawCommandElement &&
                  element is! KoiRawBytesElement,
            );
  if (structured && setup.dpi != profile.dpi) {
    return const KoiDiagnostic(
      'dpiMismatch',
      'Label DPI does not match the selected printer',
      path: 'elements[0]',
      property: 'dpi',
    );
  }
  if (structured && !profile.supportsQrCode) {
    for (final (index, element) in document.elements.indexed) {
      if (element is KoiPositionedQrCodeElement) {
        return KoiDiagnostic(
          'unsupported',
          'Printer profile does not support '
              '${protocol.name.toUpperCase()} QR codes',
          path: 'elements[$index]',
          property: 'type',
        );
      }
    }
  }
  return null;
}

KoiCutBehavior? _resolveCut(
  KoiPrintDocument document,
  KoiCommandRenderer renderer,
  KoiPrinterProfile? profile,
  KoiCutBehavior? requested,
  KoiCutBehavior? preference,
  List<KoiDiagnostic> diagnostics, {
  required bool rawLabel,
}) {
  final explicit = switch (document) {
    KoiTicketDocument(:final elements) => elements.any(
      (e) => e is KoiCutElement,
    ),
    KoiLabelDocument(:final elements) => elements.any(
      (e) => e is KoiLabelCutElement,
    ),
  };
  final cut = requested ?? (explicit ? null : preference);
  if (rawLabel &&
      requested == null &&
      cut != null &&
      cut != KoiCutBehavior.noCut) {
    diagnostics.add(
      const KoiDiagnostic(
        'cutOmitted',
        'Automatic cut omitted because raw commands control label printing',
        property: 'cutBehavior',
        isError: false,
      ),
    );
    return null;
  }
  final supported =
      profile?.supportsCut != false &&
      profile?.escPosCapabilities?.cutModes?.isEmpty != true &&
      renderer.protocol != KoiCommandProtocol.zpl &&
      (renderer is! KoiCpclRenderer || renderer.allowLegacyCut);
  if (supported || cut == KoiCutBehavior.noCut) return cut;
  if (requested != null || explicit) {
    throw const FormatException(
      'Explicit cut is unsupported by the target printer or protocol',
    );
  }
  if (cut != null) {
    diagnostics.add(
      const KoiDiagnostic(
        'cutOmitted',
        'Automatic cut omitted because the target does not support it',
        property: 'cutBehavior',
        isError: false,
      ),
    );
  }
  return KoiCutBehavior.noCut;
}

KoiPrintDocument _withoutCut(KoiPrintDocument document) => switch (document) {
  KoiTicketDocument(:final elements) => document.copyWith(
    elements: elements.where((e) => e is! KoiCutElement).toList(),
  ),
  KoiLabelDocument(:final elements) => document.copyWith(
    elements: elements.where((e) => e is! KoiLabelCutElement).toList(),
  ),
};
