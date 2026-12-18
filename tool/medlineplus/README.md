# MedlinePlus lab test knowledge

`build_lab_tests.dart` writes `assets/medlineplus/lab_tests.json.gz`, the MedlinePlus medical test explanations the app shows.

## Rerun

```sh
dart tool/medlineplus/build_lab_tests.dart
```

The script reads the LOINC codes from `lib/core/normalization/metric_catalog.dart` and the 500 best-ranked codes (`COMMON_TEST_RANK`) in `assets/loinc/loinc_lab_subset.tsv.gz`. It asks MedlinePlus Connect about each code, keeps the first `medlineplus.gov/lab-tests/` page Connect returns (encyclopedia, drug, herb and health topic pages are skipped), fetches that page and keeps three sections: what the test is, what it is used for and what the results mean. It prints one line per code and a summary.

Raw responses are cached in `.dart_tool/medlineplus_cache/`, so a rerun fetches nothing. Delete that folder to refetch. Pass `--cache <dir>` or `--out <file>` to change the locations.

MedlinePlus blocks a client for five minutes above 100 requests per minute. The script sends at most 80 per minute, retries errors with a delay and identifies itself as `WellStrand-build-script`. A full fetch takes about 15 minutes.

Section headings vary by page ("What are platelet tests?", "What are they used for?"), so the script matches them by pattern. A page whose section it cannot find leaves that section out, and a page with no section at all is dropped.

## Spot-check

On 2026-12-17 the 20 entries below were fetched again from the live pages. Rerunning the script's extraction on them reproduced the bundled entries, but that compares the script with itself. The independent check is the live-page comparison: the opening text of each bundled entry was found in the text of the live page, and all 20 matched.

2345-7, 80404-7, 742-7, 2514-8, 33037-3, 3040-3, 890-4, 664-3, 882-1, 2021-4, 20565-8, 5643-2, 12180-6, 43820-0, 3034-6, 45066-8, 18481-2, 610-6, 3393-6, 546-2

On 2026-12-18 heart rate variability moved from 80404-7 to 112429-6, which MedlinePlus Connect maps only to the Vital Signs health topic. The asset therefore no longer has the 80404-7 electrocardiogram entry, and the other 19 checked entries are unchanged.
