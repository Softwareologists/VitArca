import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vitarca/features/pdf_report/data/pw_pdf_report_renderer.dart';
import 'package:vitarca/features/pdf_report/domain/pdf_report_renderer.dart';

final pdfReportRendererProvider = Provider<PdfReportRenderer>(
  (ref) => const PwPdfReportRenderer(),
);
