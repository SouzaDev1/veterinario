import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:veterinario/data/reports_repository.dart';
import 'package:veterinario/features/reports/report_export_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final service = ReportExportService();
  final report = ReportData(
    kind: ReportKind.monthlyAppointments,
    veterinarianName: 'Dra. Ana',
    farmName: 'Fazenda São João',
    clientName: 'Cliente',
    period: '01/11/2026 a 30/11/2026',
    headers: const ['Atendimento', 'Observação'],
    rows: const [
      ['Visita', 'Produto, "especial"\nconfirmado'],
    ],
    summary: const ['Total: 1'],
  );

  test('CSV uses UTF-8 BOM, escaped cells, and CRLF separators', () {
    final bytes = service.createCsv(report);
    final csv = utf8.decode(bytes);

    expect(bytes.take(3), [0xEF, 0xBB, 0xBF]);
    expect(csv, contains('"Produto, ""especial""\nconfirmado"'));
    expect(csv, contains('\r\n'));
  });

  test('PDF export returns a real PDF document', () async {
    final pdf = await service.createPdf(report);

    expect(utf8.decode(pdf.take(4).toList()), '%PDF');
  });
}
