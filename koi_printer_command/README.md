# koi_printer_command

![CI](https://github.com/mrkoi-is/koi_printer/actions/workflows/ci.yml/badge.svg)
![Coverage](https://img.shields.io/badge/coverage-99.56%25-brightgreen.svg)
The low-level instruction set and rendering engine for the `koi_printer` ecosystem.

The current release is `0.2.0`, targeting Dart `3.13.2` and managed by the
Pub Workspace at the repository root.

## Features

This package provides a pure Dart abstraction over various printer protocols. It is completely decoupled from any connection or physical transport layer, meaning it can be run on Flutter apps, CLI tools, or Dart backend servers.

Supported Protocols:
* **ESC/POS**: Standard receipt thermal printers (e.g., Xprinter, Gprinter).
* **TSPL**: Standard label printers (e.g., TSC, Xprinter Label).
* **CPCL**: Mobile label printers (e.g., Zebra, HPRT).

## Architecture

1. **`KoiPrintElement`**: Abstract UI building blocks (Text, Barcode, QrCode, Image).
2. **`KoiPrintDocument`**: A collection of elements defining a complete ticket or label.
3. **`KoiCommandRenderer`**: Translates a `KoiPrintDocument` into a raw `List<int>` byte stream tailored for a specific protocol.

## Usage

```dart
final document = KoiTicketDocument(elements: [
  KoiTextElement(text: 'Hello World', bold: true, size: KoiTextSize.size2),
  KoiCutElement(),
]);

final renderer = KoiEscPosRenderer();
final chunks = renderer.render(document);
// Send protocol chunks to a printer adapter...
```

## Migration from 0.1.x to 0.2.0

Update all four Koi Printer ecosystem packages to `0.2.0`, then run
`flutter pub get` once from the workspace root. The command protocols and
document JSON format remain compatible with 0.1.x, so no command migration is
required.
