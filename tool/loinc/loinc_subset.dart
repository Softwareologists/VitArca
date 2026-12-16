/// Columns of `Loinc.csv` kept in the bundled laboratory subset, in order.
const loincSubsetColumns = [
  'LOINC_NUM',
  'COMPONENT',
  'SYSTEM',
  'SCALE_TYP',
  'CLASS',
  'SHORTNAME',
  'LONG_COMMON_NAME',
  'RELATEDNAMES2',
  'EXAMPLE_UCUM_UNITS',
  'COMMON_TEST_RANK',
];

/// Parses RFC 4180 CSV, including quoted fields with commas, doubled quotes
/// and line breaks.
List<List<String>> parseCsv(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var inQuotes = false;
  var i = 0;
  while (i < text.length) {
    final char = text[i];
    if (inQuotes) {
      if (char == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          field.write('"');
          i += 2;
          continue;
        }
        inQuotes = false;
      } else {
        field.write(char);
      }
      i++;
      continue;
    }
    switch (char) {
      case '"':
        inQuotes = true;
      case ',':
        row.add(field.toString());
        field.clear();
      case '\r':
        break;
      case '\n':
        row.add(field.toString());
        field.clear();
        rows.add(row);
        row = <String>[];
      default:
        field.write(char);
    }
    i++;
  }
  if (field.isNotEmpty || row.isNotEmpty) {
    row.add(field.toString());
    rows.add(row);
  }
  return rows;
}

/// Filters `Loinc.csv` text to active, ranked laboratory terms without
/// third-party copyright, and returns the bundled TSV asset text.
String buildLoincSubsetTsv(String csvText, {required String version}) {
  final rows = parseCsv(csvText);
  if (rows.isEmpty) throw const FormatException('Loinc.csv is empty');
  final header = rows.first;
  int column(String name) {
    final index = header.indexOf(name);
    if (index < 0) throw FormatException('Loinc.csv has no $name column');
    return index;
  }

  final classType = column('CLASSTYPE');
  final status = column('STATUS');
  final rank = column('COMMON_TEST_RANK');
  final copyright = column('EXTERNAL_COPYRIGHT_NOTICE');
  final kept = [for (final name in loincSubsetColumns) column(name)];

  String clean(String value) =>
      value.replaceAll(RegExp(r'[\t\r\n]+'), ' ').trim();

  final out = StringBuffer()
    ..writeln('#LOINC\t$version')
    ..writeln(loincSubsetColumns.join('\t'));
  for (final row in rows.skip(1)) {
    if (row.length < header.length) continue;
    if (row[classType].trim() != '1') continue;
    if (row[status].trim().toUpperCase() != 'ACTIVE') continue;
    if ((int.tryParse(row[rank].trim()) ?? 0) <= 0) continue;
    if (row[copyright].trim().isNotEmpty) continue;
    out.writeln([for (final index in kept) clean(row[index])].join('\t'));
  }
  return out.toString();
}
