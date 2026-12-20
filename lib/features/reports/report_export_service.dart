import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../../data/reports_repository.dart';

enum ReportFormat { pdf, csv }

class ReportExportService {
  Future<ShareResult> share({
    required ReportData report,
    required ReportFormat format,
  }) async {
    final bytes = switch (format) {
      ReportFormat.pdf => await createPdf(report),
      ReportFormat.csv => createCsv(report),
    };
    final isPdf = format == ReportFormat.pdf;
    final filename = _filename(report, format);
    return SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(
            bytes,
            mimeType: isPdf ? 'application/pdf' : 'text/csv',
          ),
        ],
        fileNameOverrides: [filename],
        subject: '${report.kind.title} - ${report.farmName}',
        text: '${report.kind.title} · ${report.farmName} · ${report.period}',
        downloadFallbackEnabled: kIsWeb,
      ),
    );
  }

  Future<Uint8List> createPdf(ReportData report) async {
    final fontData = await rootBundle.load(
      'assets/fonts/Roboto[wdth,wght].ttf',
    );
    final font = pw.Font.ttf(fontData);
    final document = pw.Document(
      theme: pw.ThemeData.withFont(base: font, bold: font),
    );
    final green = PdfColor.fromHex('#14532D');
    final lightGreen = PdfColor.fromHex('#DCFCE7');
    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(32),
        maxPages: 1000,
        header: (_) => pw.Container(
          margin: const pw.EdgeInsets.only(bottom: 16),
          padding: const pw.EdgeInsets.only(bottom: 10),
          decoration: pw.BoxDecoration(
            border: pw.Border(
              bottom: pw.BorderSide(color: lightGreen, width: 2),
            ),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text(
                'VetPro',
                style: pw.TextStyle(
                  color: green,
                  fontSize: 22,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.Text(
                report.kind.title,
                style: pw.TextStyle(
                  color: green,
                  fontSize: 16,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
        footer: (context) => pw.Container(
          alignment: pw.Alignment.centerRight,
          margin: const pw.EdgeInsets.only(top: 12),
          child: pw.Text(
            'Página ${context.pageNumber} de ${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
          ),
        ),
        build: (context) => [
          pw.Text(
            'Fazenda: ${report.farmName}',
            style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
          ),
          pw.Text('Cliente: ${report.clientName}'),
          pw.Text('Período: ${report.period}'),
          pw.Text('Veterinário: ${report.veterinarianName}'),
          pw.SizedBox(height: 16),
          if (report.rows.isEmpty)
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 18),
              child: pw.Text('Nenhum registro encontrado.'),
            )
          else
            pw.TableHelper.fromTextArray(
              headers: report.headers,
              data: report.rows,
              headerDecoration: pw.BoxDecoration(color: lightGreen),
              headerStyle: pw.TextStyle(
                color: green,
                fontWeight: pw.FontWeight.bold,
                fontSize: 9,
              ),
              cellStyle: const pw.TextStyle(fontSize: 8),
              cellPadding: const pw.EdgeInsets.all(5),
              border: pw.TableBorder.all(
                color: PdfColors.grey400,
                width: 0.5,
              ),
            ),
          if (report.summary.isNotEmpty) ...[
            pw.SizedBox(height: 14),
            for (final item in report.summary)
              pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 3),
                child: pw.Text(item),
              ),
          ],
          pw.SizedBox(height: 36),
          pw.Container(
            width: 260,
            padding: const pw.EdgeInsets.only(top: 6),
            decoration: pw.BoxDecoration(
              border: pw.Border(top: pw.BorderSide(color: PdfColors.grey700)),
            ),
            child: pw.Text(
              report.veterinarianName,
              textAlign: pw.TextAlign.center,
              style: const pw.TextStyle(fontSize: 10),
            ),
          ),
        ],
      ),
    );
    return document.save();
  }

  Uint8List createCsv(ReportData report) {
    final rows = <List<String>>[report.headers, ...report.rows];
    final content =
        rows.map((row) => row.map(_escapeCsv).join(',')).join('\r\n');
    return Uint8List.fromList(utf8.encode('\uFEFF$content'));
  }

  String _filename(ReportData report, ReportFormat format) {
    final farm = report.farmName
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final extension = format == ReportFormat.pdf ? 'pdf' : 'csv';
    final safeFarm = farm.isEmpty ? 'fazenda' : farm;
    return 'vetpro_${report.kind.name}_$safeFarm.$extension';
  }
}

String _escapeCsv(String value) {
  if (!value.contains(',') &&
      !value.contains('"') &&
      !value.contains('\r') &&
      !value.contains('\n')) {
    return value;
  }
  return '"${value.replaceAll('"', '""')}"';
}
