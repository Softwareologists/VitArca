/// LOINC codes of the iron and hormone tests next to which the cycle day is
/// shown. The consent copy promises the cycle day only for these results.
const Set<String> cycleSensitiveLoincCodes = {
  '2276-4',
  '2498-4',
  '2500-7',
  '2502-3',
  '3034-6',
  '2243-4',
  '2839-9',
  '10501-5',
  '15067-2',
  '2842-3',
  '2986-8',
  '3016-3',
  '3024-7',
  '21198-7',
  '38476-8',
  '2191-5',
  '2143-6',
};

bool hasCycleSensitiveTest(Iterable<String> canonicalCodes) =>
    canonicalCodes.any(cycleSensitiveLoincCodes.contains);
