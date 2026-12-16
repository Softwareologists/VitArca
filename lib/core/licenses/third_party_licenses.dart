import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:vitarca/core/normalization/loinc_providers.dart';

const thirdPartyLicenseIndexAsset = 'assets/licenses/index.json';

bool _registered = false;

/// Adds the licences Flutter does not collect by itself to [LicenseRegistry]:
/// native libraries built into the app, Android libraries, the LOINC notice
/// and whatever [buildLicenses] yields for this build. Only the first call
/// registers; later calls do nothing. Texts are read without caching because
/// the licences page reads each one once.
void ensureThirdPartyLicensesRegistered({
  AssetBundle? bundle,
  Stream<LicenseEntry> Function(AssetBundle bundle)? buildLicenses,
}) {
  if (_registered) return;
  _registered = true;
  final assets = bundle ?? rootBundle;
  LicenseRegistry.addLicense(() async* {
    yield* _indexedLicenses(assets);
    yield LicenseEntryWithLineBreaks(const [
      'LOINC',
    ], await assets.loadString(loincNoticeAssetPath, cache: false));
    if (buildLicenses != null) yield* buildLicenses(assets);
  });
}

/// Yields one entry per file listed in `assets/licenses/index.json`, which
/// `tool/licenses/collect.sh` writes.
Stream<LicenseEntry> _indexedLicenses(AssetBundle assets) async* {
  final index = jsonDecode(
    await assets.loadString(thirdPartyLicenseIndexAsset, cache: false),
  ) as List<dynamic>;
  for (final item in index.cast<Map<String, dynamic>>()) {
    final text = await assets.loadString(
      'assets/licenses/${item['file'] as String}',
      cache: false,
    );
    final title = item['title'] as String?;
    yield LicenseEntryWithLineBreaks([
      item['package'] as String,
    ], title == null ? text : '$title\n\n$text');
  }
}
