/// Shortens UCUM spellings such as `mm[Hg]` and `/min` for readers.
String humanizeUnits(String raw) {
  return raw
      .replaceAll(' %', '%')
      .replaceAll('mm[Hg]', 'mmHg')
      .replaceAllMapped(
        RegExp(r'(^|[\s(])/min(?=$|[\s)])'),
        (m) => '${m[1]}bpm',
      );
}
