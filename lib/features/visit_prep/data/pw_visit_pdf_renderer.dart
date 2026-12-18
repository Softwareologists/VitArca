import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:phr/core/brand.dart';
import 'package:phr/core/errors/app_failure.dart';
import 'package:phr/core/pdf/pdf_styles.dart';
import 'package:phr/core/utils/result.dart';
import 'package:phr/features/explanations/domain/facts_document.dart';
import 'package:phr/features/visit_prep/domain/visit_prep_models.dart';
import 'package:phr/features/visit_prep/domain/visit_prep_service.dart';

/// Renders the visit preparation with the styles of the health summary PDF.
/// Sections without content are left out.
class PwVisitPdfRenderer implements VisitPdfRenderer {
  const PwVisitPdfRenderer();

  @override
  Future<Result<GeneratedVisitPdf>> render(VisitPdfData data) async {
    try {
      final doc = pw.Document(
        title: PdfStyle.safe(
          '${Brand.name} visit preparation - ${data.profileName}',
        ),
        author: Brand.name,
      );
      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.fromLTRB(30, 22, 30, 24),
          footer: PdfStyle.footer,
          build: (context) => [
            _header(data),
            if (data.changes.isNotEmpty)
              ..._section('What changed', [_changesTable(data)]),
            if (data.betweenVisits.isNotEmpty || data.gaps.isNotEmpty)
              ..._section('Between visits', [
                if (data.betweenVisits.isNotEmpty) _betweenTable(data),
                for (final gap in data.gaps) _text(visitGapText(gap)),
              ]),
            if (data.questions.isNotEmpty)
              ..._section('Questions for my doctor', [
                for (var i = 0; i < data.questions.length; i++)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(bottom: 4),
                    child: _text('${i + 1}. ${data.questions[i]}'),
                  ),
              ]),
            if (data.notes.isNotEmpty)
              ..._section('My notes', [
                for (final line in data.notes.split('\n')) _text(line),
              ]),
          ],
        ),
      );
      final bytes = await doc.save();
      return Success(
        GeneratedVisitPdf(
          bytes: Uint8List.fromList(bytes),
          fileName: visitPdfFileName(data.profileName, data.visitDate),
        ),
      );
    } catch (error) {
      return Failure(
        ParsingFailure(
          'Failed to generate the visit PDF: $error',
          cause: error,
        ),
      );
    }
  }

  pw.Widget _text(String value, {bool muted = false, double size = 9.5}) =>
      pw.Text(
        PdfStyle.safe(value),
        style: pw.TextStyle(
          fontSize: size,
          color: muted ? PdfStyle.muted : PdfStyle.text,
        ),
      );

  pw.Widget _header(VisitPdfData data) => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: [
      pw.Container(height: 3, color: PdfStyle.primary),
      pw.SizedBox(height: 8),
      pw.Text(
        'PHR VISIT PREPARATION',
        style: const pw.TextStyle(
          fontSize: 7.8,
          fontWeight: pw.FontWeight.bold,
          color: PdfStyle.primary,
          letterSpacing: 1.0,
        ),
      ),
      pw.SizedBox(height: 2),
      pw.Text(
        PdfStyle.safe(data.profileName),
        style: const pw.TextStyle(
          fontSize: 17,
          fontWeight: pw.FontWeight.bold,
          color: PdfStyle.text,
        ),
      ),
      pw.SizedBox(height: 3),
      _text('Visit date: ${formatFactDate(data.visitDate)}', muted: true),
      _text(
        'Covering: ${formatFactDate(data.period.start)} - '
        '${formatFactDate(data.period.end)}',
        muted: true,
      ),
    ],
  );

  List<pw.Widget> _section(String title, List<pw.Widget> children) => [
    pw.SizedBox(height: 14),
    pw.Container(
      padding: const pw.EdgeInsets.only(bottom: 3),
      decoration: const pw.BoxDecoration(
        border: pw.Border(
          bottom: pw.BorderSide(color: PdfStyle.border, width: 0.8),
        ),
      ),
      child: pw.Text(
        title.toUpperCase(),
        style: const pw.TextStyle(
          fontSize: 9,
          fontWeight: pw.FontWeight.bold,
          color: PdfStyle.primary,
        ),
      ),
    ),
    pw.SizedBox(height: 6),
    ...children,
  ];

  pw.Widget _changesTable(VisitPdfData data) => pw.Table(
    border: pw.TableBorder.all(color: PdfStyle.border, width: 0.5),
    columnWidths: {
      0: const pw.FlexColumnWidth(2),
      1: const pw.FlexColumnWidth(2),
      2: const pw.FlexColumnWidth(2),
      3: const pw.FlexColumnWidth(1),
    },
    children: [
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: PdfStyle.surfaceAlt),
        children: [
          PdfStyle.headerCell('Test'),
          PdfStyle.headerCell('Previous'),
          PdfStyle.headerCell('Latest'),
          PdfStyle.headerCell('Status'),
        ],
      ),
      for (final c in data.changes)
        pw.TableRow(
          children: [
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                PdfStyle.cell(c.test, bold: true),
                for (final line in c.context)
                  pw.Padding(
                    padding: const pw.EdgeInsets.fromLTRB(6, 0, 6, 3),
                    child: _text(
                      PdfStyle.humanizeUnits(line),
                      muted: true,
                      size: 7,
                    ),
                  ),
              ],
            ),
            PdfStyle.cell(
              '${PdfStyle.humanizeUnits(c.previous.valueWithUnit)} (${formatFactDate(c.previous.date)})',
            ),
            PdfStyle.cell(
              '${PdfStyle.humanizeUnits(c.latest.valueWithUnit)} (${formatFactDate(c.latest.date)})',
            ),
            PdfStyle.cell(visitStatusLabel(c.latest.status)),
          ],
        ),
    ],
  );

  pw.Widget _betweenTable(VisitPdfData data) => pw.Table(
    border: pw.TableBorder.all(color: PdfStyle.border, width: 0.5),
    children: [
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: PdfStyle.surfaceAlt),
        children: [
          for (final h in const ['Metric', 'Average', 'Min', 'Max', 'Days'])
            PdfStyle.headerCell(h),
        ],
      ),
      for (final m in data.betweenVisits)
        pw.TableRow(
          children: [
            PdfStyle.cell('${m['metric']}', bold: true),
            PdfStyle.cell(
              PdfStyle.humanizeUnits(
                visitValueWithUnit(m['average'], m['unit']),
              ),
            ),
            PdfStyle.cell(
              PdfStyle.humanizeUnits(visitValueWithUnit(m['min'], m['unit'])),
            ),
            PdfStyle.cell(
              PdfStyle.humanizeUnits(visitValueWithUnit(m['max'], m['unit'])),
            ),
            PdfStyle.cell('${m['days']}'),
          ],
        ),
    ],
  );
}
