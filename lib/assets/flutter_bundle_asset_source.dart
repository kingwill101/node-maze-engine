import 'package:flutter/services.dart';

import 'assets.dart';

/// Reads engine assets from a Flutter [AssetBundle].
///
/// Supplying [bundle] is useful for tests and custom bundle overlays. When it
/// is omitted, reads use Flutter's application [rootBundle].
class FlutterBundleAssetSource implements AssetSource {
  const FlutterBundleAssetSource({this.bundle});

  final AssetBundle? bundle;

  @override
  Future<Uint8List> read(String path) async {
    final data = await (bundle ?? rootBundle).load(path);
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }
}
