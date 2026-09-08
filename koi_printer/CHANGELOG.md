## 0.2.0

* Added Pub Workspace support and aligned the package with Flutter 3.47.2 / Dart 3.13.2.
* Updated the connection layer to typed transport configurations and structured connection errors.
* Made the print queue the single owner of copies and ensured `clear()` completes queued futures.
* Fixed label copy multiplication, adapter rebind races, and printer unbind cleanup.
* Added schema-v2 printer storage with explicit transport names and 0.1.x migration support.
* Added ticket/label copy-count regression coverage.

### Migration from 0.1.x

Use the transport-specific configuration classes from `koi_printer_connection`.
Pass the complete `KoiPrintConfig` to the manager and let the queue apply
`copies`; templates should return documents only.

## 0.1.0

* Initial open-source release.
* Unified interface for TemplateEngine, Connection, and Command rendering.
* Added support for dual-mode printer management and state tracking.
