import 'package:flutter/services.dart';

/// The real assets; remembers which font files were read.
class CountingBundle extends CachingAssetBundle {
  final List<String> fontFiles = [];

  @override
  Future<ByteData> load(String key) {
    if (key.endsWith('.ttf')) fontFiles.add(key.split('/').last);
    return rootBundle.load(key);
  }
}
