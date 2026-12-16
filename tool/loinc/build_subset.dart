import 'dart:convert';
import 'dart:io';

import 'loinc_subset.dart';

/// Builds the bundled LOINC laboratory subset from a downloaded `Loinc.csv`.
///
/// Usage: `dart run tool/loinc/build_subset.dart <Loinc.csv> <out.tsv.gz> --version <v>`
Future<void> main(List<String> args) async {
  final versionFlag = args.indexOf('--version');
  final positional = [
    for (var i = 0; i < args.length; i++)
      if (i != versionFlag && i != versionFlag + 1) args[i],
  ];
  if (versionFlag < 0 ||
      versionFlag + 1 >= args.length ||
      positional.length != 2) {
    stderr.writeln(
      'Usage: dart run tool/loinc/build_subset.dart <Loinc.csv> <out.tsv.gz> --version <v>',
    );
    exitCode = 64;
    return;
  }
  final tsv = buildLoincSubsetTsv(
    await File(positional[0]).readAsString(),
    version: args[versionFlag + 1],
  );
  final bytes = gzip.encode(utf8.encode(tsv));
  await File(positional[1]).writeAsBytes(bytes);
  final rowCount = tsv.split('\n').where((l) => l.isNotEmpty).length - 2;
  stdout.writeln('Rows kept: $rowCount');
  stdout.writeln(
    'Compressed size: ${(bytes.length / 1024).toStringAsFixed(1)} KiB',
  );
}
