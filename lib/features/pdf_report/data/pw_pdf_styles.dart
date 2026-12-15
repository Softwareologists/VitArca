part of 'pw_pdf_report_renderer.dart';

const PdfColor _primary = PdfColor.fromInt(0xFF1B4D89);
const PdfColor _primaryLight = PdfColor.fromInt(0xFFF0F4F9);
const PdfColor _text = PdfColor.fromInt(0xFF111827);
const PdfColor _muted = PdfColor.fromInt(0xFF4A5568);
const PdfColor _border = PdfColor.fromInt(0xFFCBD5E1);
const PdfColor _borderStrong = PdfColor.fromInt(0xFF1F2937);
const PdfColor _surfaceAlt = PdfColor.fromInt(0xFFF8FAFC);
const PdfColor _normalFg = PdfColor.fromInt(0xFF145A38);
const PdfColor _normalBg = PdfColor.fromInt(0xFFEAF6F0);
const PdfColor _bandFill = PdfColor.fromInt(0xFFE6F3EC);
const PdfColor _alertFg = PdfColor.fromInt(0xFF991B1B);
const PdfColor _alertBg = PdfColor.fromInt(0xFFFEECEC);

extension _PwPdfStyles on PwPdfReportRenderer {
  pw.Widget _tableHeaderCell(
    String text, {
    double fontSize = 8,
    double verticalPadding = 4.5,
    pw.TextAlign align = pw.TextAlign.left,
  }) {
    return pw.Padding(
      padding: pw.EdgeInsets.symmetric(
        horizontal: 6,
        vertical: verticalPadding,
      ),
      child: pw.Text(
        _safe(text),
        textAlign: align,
        style: pw.TextStyle(
          fontSize: fontSize,
          fontWeight: pw.FontWeight.bold,
          color: _text,
        ),
      ),
    );
  }

  pw.Widget _tableCell(
    String text, {
    double fontSize = 8,
    bool bold = false,
    double verticalPadding = 4.5,
    pw.TextAlign align = pw.TextAlign.left,
  }) {
    return pw.Padding(
      padding: pw.EdgeInsets.symmetric(
        horizontal: 6,
        vertical: verticalPadding,
      ),
      child: pw.Text(
        _safe(text),
        textAlign: align,
        style: pw.TextStyle(
          fontSize: fontSize,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          color: _text,
        ),
      ),
    );
  }

  pw.Widget _statusBadgeOrDash(PdfReportPoint point, {double fontSize = 7.0}) {
    if (_statusLabel(point).isEmpty) {
      return pw.Text(
        '-',
        style: pw.TextStyle(fontSize: fontSize, color: _muted),
      );
    }
    return _statusBadge(point, fontSize: fontSize);
  }

  pw.Widget _statusBadge(PdfReportPoint point, {double fontSize = 7.2}) {
    final label = _statusLabel(point);
    final abnormal = point.isAbnormal;
    final bg = abnormal
        ? _alertBg
        : (label == 'Normal' ? _normalBg : _surfaceAlt);
    final fg = abnormal ? _alertFg : (label == 'Normal' ? _normalFg : _muted);
    final borderColor = abnormal ? _borderStrong : _border;
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: pw.BoxDecoration(
        color: bg,
        borderRadius: pw.BorderRadius.circular(3),
        border: pw.Border.all(color: borderColor, width: abnormal ? 1.1 : 0.5),
      ),
      child: pw.Text(
        _safe(abnormal ? label.toUpperCase() : label),
        style: pw.TextStyle(
          fontSize: fontSize,
          fontWeight: abnormal ? pw.FontWeight.bold : pw.FontWeight.normal,
          color: fg,
        ),
      ),
    );
  }
}

String _statusLabel(PdfReportPoint point) {
  switch (point.interpretation) {
    case ObservationInterpretation.criticalHigh:
      return 'Crit High';
    case ObservationInterpretation.criticalLow:
      return 'Crit Low';
    case ObservationInterpretation.high:
      return 'High';
    case ObservationInterpretation.low:
      return 'Low';
    case ObservationInterpretation.abnormal:
      return 'Abnormal';
    case ObservationInterpretation.normal:
      return 'Normal';
    case ObservationInterpretation.unknown:
    case null:
      if (point.isAbnormal) {
        if (point.numericValue != null &&
            point.refHigh != null &&
            point.numericValue! > point.refHigh!) {
          return 'High';
        }
        if (point.numericValue != null &&
            point.refLow != null &&
            point.numericValue! < point.refLow!) {
          return 'Low';
        }
        return 'Flagged';
      }
      if (point.refLow != null || point.refHigh != null) {
        return 'Normal';
      }
      return '';
  }
}

String? _patientMetaLine(UnifiedReportData data) {
  final parts = <String>[];
  if (data.profileBirthDate != null && data.profileBirthDate!.isNotEmpty) {
    final parsedDob = DateTime.tryParse(data.profileBirthDate!);
    if (parsedDob != null) {
      final age = _ageYears(parsedDob, data.generatedAt);
      final dobLabel = formatHumanDate(parsedDob);
      parts.add(age != null ? 'DOB: $dobLabel (${age}y)' : 'DOB: $dobLabel');
    } else {
      parts.add('DOB: ${data.profileBirthDate}');
    }
  }
  if (data.profileGender != null && data.profileGender!.isNotEmpty) {
    parts.add(data.profileGender!);
  }
  if (parts.isEmpty) {
    return null;
  }
  return parts.join(' | ');
}

int? _ageYears(DateTime dob, DateTime reference) {
  var years = reference.year - dob.year;
  if (reference.month < dob.month ||
      (reference.month == dob.month && reference.day < dob.day)) {
    years -= 1;
  }
  return years < 0 ? null : years;
}

String _dateSpan(DateTime start, DateTime end) {
  final s = _formatHumanDate(start);
  final e = _formatHumanDate(end);
  return s == e ? s : '$s - $e';
}

String _humanizeDateRange(String label) {
  final match = RegExp(r'^(\d{4}-\d{2}-\d{2}) to (\d{4}-\d{2}-\d{2})$')
      .firstMatch(label);
  if (match != null) {
    final s = DateTime.tryParse(match.group(1)!);
    final e = DateTime.tryParse(match.group(2)!);
    if (s != null && e != null) {
      return '${_formatHumanDate(s)} - ${_formatHumanDate(e)}';
    }
  }
  return label;
}

String _formatHumanDate(DateTime dt) => formatHumanUtcDate(dt);

String _humanizeUnits(String raw) {
  return raw
      .replaceAll(' %', '%')
      .replaceAll('mm[Hg]', 'mmHg')
      .replaceAllMapped(
        RegExp(r'(^|[\s(])/min(?=$|[\s)])'),
        (m) => '${m[1]}bpm',
      );
}

// Standard PDF Type1 Helvetica supports WinAnsi/Latin-1 only; normalize common Unicode symbols.
String _safe(String raw) {
  return raw
      .replaceAll('\r\n', ' ')
      .replaceAll('\n', ' ')
      .replaceAll('\r', ' ')
      .replaceAll('\t', ' ')
      .replaceAll('\u2018', "'")
      .replaceAll('\u2019', "'")
      .replaceAll('\u201C', '"')
      .replaceAll('\u201D', '"')
      .replaceAll('\u2264', '<=')
      .replaceAll('\u2265', '>=')
      .replaceAll('\u2014', '-')
      .replaceAll('\u2013', '-')
      .replaceAll('\u00B7', '|')
      .replaceAll('\u2022', '*')
      .replaceAll('\u00B5', 'u')
      .replaceAll('\u03BC', 'u')
      .replaceAll('\u2192', '->')
      .replaceAll(RegExp(r'[^\x20-\x7E\xA0-\xFF]'), '?');
}
