import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Builds `assets/medlineplus/lab_tests.json.gz` from MedlinePlus Connect.
///
/// Usage: `dart tool/medlineplus/build_lab_tests.dart [--cache <dir>] [--out <file>]`
///
/// MedlinePlus blocks clients above 100 requests per minute for five minutes,
/// so every network request waits to stay under [maxRequestsPerMinute].
/// Cached responses never count against that limit.
const maxRequestsPerMinute = 80;
const topRankedCodes = 500;
const userAgent = 'WellStrand-build-script';
const loincOid = '2.16.840.1.113883.6.1';
const defaultCache = '.dart_tool/medlineplus_cache';
const defaultOut = 'assets/medlineplus/lab_tests.json.gz';

Future<void> main(List<String> args) async {
  final cacheDir = Directory(_option(args, '--cache') ?? defaultCache);
  final outFile = File(_option(args, '--out') ?? defaultOut);
  final fetcher = _Fetcher(cacheDir);

  final catalogCodes = _catalogCodes();
  final rankedCodes = _topRankedCodes(topRankedCodes);
  final codes = <String>{...catalogCodes, ...rankedCodes}.toList();
  stdout.writeln(
    'codes: ${catalogCodes.length} catalog + ${rankedCodes.length} ranked '
    '= ${codes.length} unique',
  );

  final loincToPage = <String, String>{};
  final pageUrls = <String, Uri>{};
  var noEntry = 0;
  var noLabTestPage = 0;
  for (final code in codes) {
    final json = await fetcher.connect(code);
    final entries = ((json['feed'] as Map)['entry'] as List?) ?? const [];
    if (entries.isEmpty) {
      noEntry++;
      stdout.writeln('$code: no Connect entry');
      continue;
    }
    Uri? chosen;
    for (final entry in entries) {
      final links = (entry as Map)['link'] as List? ?? const [];
      for (final link in links) {
        final uri = _labTestUrl((link as Map)['href'] as String?);
        if (uri != null) {
          chosen = uri;
          break;
        }
      }
      if (chosen != null) break;
    }
    if (chosen == null) {
      noLabTestPage++;
      stdout.writeln(
        '$code: no lab-tests page among ${entries.length} entries',
      );
      continue;
    }
    final pageId = chosen.pathSegments.where((s) => s.isNotEmpty).last;
    loincToPage[code] = pageId;
    pageUrls[pageId] = chosen;
  }

  final pages = <String, Map<String, Object?>>{};
  final dropped = <String, String>{};
  for (final MapEntry(key: pageId, value: url) in pageUrls.entries) {
    final html = await fetcher.page(pageId, url);
    final parsed = parsePage(html);
    if (parsed == null) {
      dropped[pageId] = 'no section or title or date parsed';
      continue;
    }
    pages[pageId] = {
      'title': parsed.title,
      'url': url.toString(),
      ...parsed.fields,
    };
  }
  loincToPage.removeWhere((_, pageId) => !pages.containsKey(pageId));

  for (final code in loincToPage.keys) {
    final page = pages[loincToPage[code]]!;
    final found = [
      for (final key in ['whatIsIt', 'usedFor', 'resultsMean'])
        if (page[key] != null) key,
    ];
    stdout.writeln('$code: ${loincToPage[code]} [${found.join(', ')}]');
  }
  for (final entry in dropped.entries) {
    stdout.writeln('dropped page ${entry.key}: ${entry.value}');
  }

  final asset = {'fetched': _today(), 'loinc': loincToPage, 'pages': pages};
  await outFile.parent.create(recursive: true);
  await outFile.writeAsBytes(gzip.encode(utf8.encode(jsonEncode(asset))));
  stdout.writeln(
    'summary: ${codes.length} codes queried, $noEntry without a Connect entry, '
    '$noLabTestPage without a lab-tests page, ${loincToPage.length} codes with '
    'an entry, ${pages.length} pages, ${dropped.length} pages dropped, '
    '${outFile.lengthSync()} bytes',
  );
}

String? _option(List<String> args, String name) {
  final i = args.indexOf(name);
  return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
}

String _today() {
  final now = DateTime.now().toUtc();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${now.year}-${two(now.month)}-${two(now.day)}';
}

List<String> _catalogCodes() {
  final source = File('lib/core/normalization/metric_catalog.dart')
      .readAsStringSync();
  return [
    for (final m in RegExp(r"loincCode:\s*'(\d+-\d)'").allMatches(source))
      m.group(1)!,
  ];
}

List<String> _topRankedCodes(int count) {
  final lines = const LineSplitter().convert(
    utf8.decode(
      gzip.decode(
        File('assets/loinc/loinc_lab_subset.tsv.gz').readAsBytesSync(),
      ),
    ),
  );
  final header = lines[1].split('\t');
  final code = header.indexOf('LOINC_NUM');
  final rank = header.indexOf('COMMON_TEST_RANK');
  final ranked = <(int, String)>[];
  for (final line in lines.skip(2)) {
    final fields = line.split('\t');
    if (fields.length < header.length) continue;
    final value = int.tryParse(fields[rank].trim()) ?? 0;
    if (value > 0) ranked.add((value, fields[code].trim()));
  }
  ranked.sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final r in ranked.take(count)) r.$2];
}

/// Returns the canonical page URL when [href] is a MedlinePlus medical test
/// page, and null for encyclopedia, drug, herb and health topic pages.
Uri? _labTestUrl(String? href) {
  if (href == null) return null;
  final uri = Uri.tryParse(href);
  if (uri == null || uri.host != 'medlineplus.gov') return null;
  final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  if (segments.length != 2 || segments.first != 'lab-tests') return null;
  return Uri.https('medlineplus.gov', '/lab-tests/${segments[1]}/');
}

class ParsedPage {
  ParsedPage(this.title, this.fields);
  final String title;
  final Map<String, Object?> fields;
}

/// Extracts the title, last-updated date and the three kept sections. Returns
/// null when the page has no title, no date or none of the three sections.
ParsedPage? parsePage(String html) {
  final title = RegExp(
    r'<h1[^>]*>(.*?)</h1>',
    dotAll: true,
  ).firstMatch(html)?.group(1);
  final updated = RegExp(
    r'id="lastupdate">\s*Last updated ([A-Za-z]+) (\d+), (\d{4})',
  ).firstMatch(html);
  if (title == null || updated == null) return null;
  final month = _months.indexOf(updated.group(1)!) + 1;
  if (month == 0) return null;
  String two(int v) => v.toString().padLeft(2, '0');
  final lastUpdated =
      '${updated.group(3)}-${two(month)}-${two(int.parse(updated.group(2)!))}';

  final sections = <String, String>{};
  final sectionPattern = RegExp(
    r'<section><div class="mp-content"><h2>(.*?)</h2>(.*?)</div>\s*</section>',
    dotAll: true,
  );
  for (final m in sectionPattern.allMatches(html)) {
    final heading = _text(m.group(1)!);
    final key = _sectionKey(heading);
    if (key == null || sections.containsKey(key)) continue;
    final body = _bodyText(m.group(2)!);
    if (body.isNotEmpty) sections[key] = body;
  }
  if (sections.isEmpty) return null;
  return ParsedPage(
    _text(title),
    {
      'lastUpdated': lastUpdated,
      'whatIsIt': sections['whatIsIt'],
      'usedFor': sections['usedFor'],
      'resultsMean': sections['resultsMean'],
    }..removeWhere((_, v) => v == null),
  );
}

const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

String? _sectionKey(String heading) {
  if (RegExp(r'^What .* used for\?$').hasMatch(heading)) return 'usedFor';
  if (RegExp(r'^What do (the|my) results mean\?$').hasMatch(heading)) {
    return 'resultsMean';
  }
  if (RegExp(r'^What (is|are) ').hasMatch(heading) &&
      !RegExp(r'used for|results|mean').hasMatch(heading)) {
    return 'whatIsIt';
  }
  return null;
}

/// MedlinePlus ends results sections with a link sentence that is dead text
/// once the link is stripped.
final _trailingLearnMore = RegExp(
  r'\n*Learn\s+more\s+about\s+laboratory\s+tests,\s+references?\s+ranges,\s+and\s+understanding\s+results\.\s*$',
);

String _bodyText(String html) {
  var text = html
      .replaceAll(RegExp(r'<li[^>]*>'), '\n- ')
      .replaceAll(RegExp(r'</(p|ul|ol|h3|h4)>'), '\n\n')
      .replaceAll(RegExp(r'<br\s*/?>'), '\n')
      .replaceAll(RegExp(r'<[^>]*>'), '');
  text = _decode(text);
  final lines = [for (final l in text.split('\n')) l.trimRight()];
  return lines
      .join('\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .replaceAll('\n\n- ', '\n- ')
      .replaceFirst(_trailingLearnMore, '')
      .trim();
}

String _text(String html) =>
    _decode(html.replaceAll(RegExp(r'<[^>]*>'), '')).trim();

String _decode(String s) => s
    .replaceAll('&nbsp;', ' ')
    .replaceAll(' ', ' ')
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&rsquo;', '’')
    .replaceAll('&lsquo;', '‘')
    .replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
      return String.fromCharCode(int.parse(m.group(1)!));
    });

class _Fetcher {
  _Fetcher(this.cacheDir) : _client = HttpClient()..userAgent = userAgent;

  final Directory cacheDir;
  final HttpClient _client;
  final _sent = <DateTime>[];

  Future<Map<String, dynamic>> connect(String code) async {
    final file = File('${cacheDir.path}/connect/$code.json');
    final body = await _cached(
      file,
      Uri.https('connect.medlineplus.gov', '/service', {
        'mainSearchCriteria.v.cs': loincOid,
        'mainSearchCriteria.v.c': code,
        'knowledgeResponseType': 'application/json',
      }),
    );
    return jsonDecode(body) as Map<String, dynamic>;
  }

  Future<String> page(String pageId, Uri url) =>
      _cached(File('${cacheDir.path}/pages/$pageId.html'), url);

  Future<String> _cached(File file, Uri url) async {
    if (file.existsSync()) return file.readAsStringSync();
    final body = await _get(url);
    await file.parent.create(recursive: true);
    await file.writeAsString(body);
    return body;
  }

  Future<void> _throttle() async {
    while (true) {
      final cutoff = DateTime.now().subtract(const Duration(minutes: 1));
      _sent.removeWhere((t) => t.isBefore(cutoff));
      if (_sent.length < maxRequestsPerMinute) break;
      await Future<void>.delayed(
        _sent.first.add(const Duration(minutes: 1)).difference(DateTime.now()) +
            const Duration(milliseconds: 100),
      );
    }
    _sent.add(DateTime.now());
  }

  Future<String> _get(Uri url) async {
    for (var attempt = 0; attempt < 5; attempt++) {
      await _throttle();
      try {
        final request = await _client.getUrl(url);
        final response = await request.close();
        final body = await utf8.decodeStream(response);
        if (response.statusCode == 200) return body;
        if (response.statusCode == 429 || response.statusCode == 403) {
          stderr.writeln('blocked (${response.statusCode}); waiting 5 minutes');
          await Future<void>.delayed(const Duration(minutes: 5, seconds: 10));
        } else if (response.statusCode >= 500) {
          await Future<void>.delayed(Duration(seconds: 5 * (attempt + 1)));
        } else {
          throw HttpException('HTTP ${response.statusCode}', uri: url);
        }
      } on SocketException {
        await Future<void>.delayed(Duration(seconds: 5 * (attempt + 1)));
      }
    }
    throw HttpException('giving up after 5 attempts', uri: url);
  }
}
