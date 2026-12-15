import 'package:koi_printer/src/service/koi_remote_receipt_store.dart';

/// Native receipt journal facade for platforms without a local filesystem.
abstract final class KoiRemoteFileReceiptStore
    implements KoiRemoteReceiptStore, KoiReceiptMaintenance {
  /// No native handles exist on the web.
  Future<void> close();

  /// Local receiver storage is only available on native platforms.
  static Future<KoiRemoteFileReceiptStore> open(String path) =>
      Future.error(UnsupportedError('A receipt journal requires a native app'));
}
