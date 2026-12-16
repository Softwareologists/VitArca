import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vitarca/core/normalization/loinc_knowledge_base.dart';

const loincNoticeAssetPath = 'assets/loinc/NOTICE.txt';

/// Loads the bundled LOINC subset, parsing it off the UI isolate. Returns an
/// empty knowledge base when the build carries no LOINC data.
Future<LoincKnowledgeBase> loadLoincKnowledgeBase(AssetBundle bundle) async {
  final ByteData data;
  try {
    data = await bundle.load(LoincKnowledgeBase.assetPath);
  } on FlutterError {
    return const LoincKnowledgeBase.empty();
  }
  final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  return Isolate.run(() => LoincKnowledgeBase.parseGzip(bytes));
}

final loincAssetBundleProvider = Provider<AssetBundle>((ref) => rootBundle);

final loincKnowledgeBaseProvider = FutureProvider<LoincKnowledgeBase>((ref) {
  return loadLoincKnowledgeBase(ref.watch(loincAssetBundleProvider));
});

final loincNoticeProvider = FutureProvider<String>((ref) {
  return ref.watch(loincAssetBundleProvider).loadString(loincNoticeAssetPath);
});
