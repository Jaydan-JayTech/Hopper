import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models.dart';
import 'system.dart';

String statusText(CopyJob j) => switch (j.status) {
      FileStatus.done => 'Copied + checked',
      FileStatus.copied => 'Copied (not checked)',
      FileStatus.skipped => 'Already there',
      FileStatus.failed => 'Problem: ${j.error ?? 'unknown'}',
      FileStatus.waiting => 'Not copied (stopped)',
      FileStatus.copying => 'Not finished',
      FileStatus.verifying => 'Not checked (stopped)',
    };

String _csvCell(String s) => '"${s.replaceAll('"', '""')}"';

/// Writes "_Hopper Reports/<date> <camera>.csv" and ".pdf" into every
/// project folder. Returns the paths in the main project.
Future<void> writeReports(OffloadResult r) async {
  final stamp =
      '${r.started.year}-${twoDigits(r.started.month)}-${twoDigits(r.started.day)} ${twoDigits(r.started.hour)}.${twoDigits(r.started.minute)}';
  final baseName = '$stamp ${r.label}'.replaceAll(RegExp(r'[\\/:*?"<>|]'), '-');

  // CSV
  final csv = StringBuffer()
    ..writeln(['File on card', 'Copied to', 'Type', 'Size (bytes)', 'Shot', 'Status', 'MD5'].map(_csvCell).join(','));
  for (final j in r.jobs) {
    csv.writeln([
      j.file.relativePath,
      j.relativeTarget,
      j.file.kind.label,
      '${j.size}',
      j.file.modified.toIso8601String(),
      statusText(j),
      j.checksum ?? '',
    ].map(_csvCell).join(','));
  }

  final pdfBytes = await _pdf(r);

  for (var i = 0; i < r.destinations.length; i++) {
    try {
      final dir = Directory(p.join(r.destinations[i], '_Hopper Reports'));
      dir.createSync(recursive: true);
      final csvPath = p.join(dir.path, '$baseName.csv');
      final pdfPath = p.join(dir.path, '$baseName.pdf');
      File(csvPath).writeAsStringSync(csv.toString());
      File(pdfPath).writeAsBytesSync(pdfBytes);
      if (i == 0) {
        r.csvPath = csvPath;
        r.pdfPath = pdfPath;
      }
    } catch (_) {}
  }
}

Future<List<int>> _pdf(OffloadResult r) async {
  final doc = pw.Document(title: 'Hopper offload report', author: 'Hopper');
  const ink = PdfColor.fromInt(0xFF16130F);
  const muted = PdfColor.fromInt(0xFF6B6358);
  const orange = PdfColor.fromInt(0xFFFF6B2C);
  const green = PdfColor.fromInt(0xFF1F7A4D);
  const red = PdfColor.fromInt(0xFFB42318);

  pw.Widget stat(String label, String value) => pw.Expanded(
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text(label, style: const pw.TextStyle(fontSize: 8, color: muted)),
          pw.SizedBox(height: 2),
          pw.Text(value, style: const pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold, color: ink)),
        ]),
      );

  final rows = r.jobs.where((j) => j.sidecarOf == null).toList();

  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(36),
    build: (ctx) => [
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text('HOPPER · OFFLOAD REPORT', style: const pw.TextStyle(fontSize: 9, color: muted, letterSpacing: 1)),
            pw.SizedBox(height: 4),
            pw.Text(r.shootCode != null ? 'Shoot ${r.shootCode}' : '${r.card.cameraName} · ${r.card.volumeName}',
                style: const pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold, color: ink)),
            pw.SizedBox(height: 4),
            if (r.shootCode != null)
              pw.Text('${r.preset ?? ''}${r.course == null || r.course!.isEmpty ? '' : ' · ${r.course}'} · ${r.cards.length} card${r.cards.length == 1 ? '' : 's'}: ${r.cards.map((c) => c.cameraName).join(', ')}',
                  style: const pw.TextStyle(fontSize: 11, color: ink)),
            pw.Text('Folder: ${r.projectName}', style: const pw.TextStyle(fontSize: 11, color: ink)),
            pw.Text(
                'Started ${r.started.toLocal().toString().substring(0, 16)} · took ${formatDuration(r.took)}',
                style: const pw.TextStyle(fontSize: 9, color: muted)),
          ]),
        ),
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: r.safeToFormat ? green : orange, width: 2),
            borderRadius: pw.BorderRadius.circular(6),
          ),
          child: pw.Text(r.safeToFormat ? 'SAFE TO FORMAT' : 'DO NOT FORMAT YET',
              style: pw.TextStyle(
                  fontSize: 12, fontWeight: pw.FontWeight.bold, color: r.safeToFormat ? green : orange)),
        ),
      ]),
      pw.SizedBox(height: 18),
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(vertical: 10),
        decoration: const pw.BoxDecoration(
          border: pw.Border(
            top: pw.BorderSide(color: muted, width: 0.5),
            bottom: pw.BorderSide(color: muted, width: 0.5),
          ),
        ),
        child: pw.Row(children: [
          stat('FILES COPIED', '${r.copied}'),
          stat('SIZE', formatBytes(r.bytes)),
          stat('COPIES', '${r.destinations.length}'),
          stat('ALREADY THERE', '${r.skipped}'),
          stat('PROBLEMS', '${r.failed}'),
          stat('CHECKED', r.verified ? 'Yes (MD5)' : 'No'),
        ]),
      ),
      pw.SizedBox(height: 12),
      pw.Text('Copied to', style: const pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: ink)),
      for (final d in r.destinations) pw.Text(d, style: const pw.TextStyle(fontSize: 9, color: ink)),
      if (r.health.isNotEmpty) ...[
        pw.SizedBox(height: 12),
        pw.Text('Health check', style: const pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: ink)),
        for (final h in r.health)
          pw.Text('${h.ok ? 'OK' : '!'}  ${h.title}: ${h.detail}', style: pw.TextStyle(fontSize: 9, color: h.ok ? ink : orange)),
      ],
      pw.SizedBox(height: 14),
      pw.TableHelper.fromTextArray(
        headers: ['File', 'Saved as', 'Size', 'Status'],
        data: [
          for (final j in rows)
            [j.file.name, j.relativeTarget, formatBytes(j.size), statusText(j)],
        ],
        headerStyle: const pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
        headerDecoration: const pw.BoxDecoration(color: ink),
        cellStyle: const pw.TextStyle(fontSize: 7.5, color: ink),
        cellAlignment: pw.Alignment.centerLeft,
        columnWidths: {
          0: const pw.FlexColumnWidth(2),
          1: const pw.FlexColumnWidth(4),
          2: const pw.FlexColumnWidth(1.2),
          3: const pw.FlexColumnWidth(2),
        },
        oddRowDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFF3EFE6)),
        cellDecoration: (index, data, rowNum) {
          final s = '$data';
          if (index == 3 && s.startsWith('Problem')) {
            return pw.BoxDecoration(color: const PdfColor.fromInt(0x22B42318), border: pw.Border.all(color: red, width: 0.3));
          }
          return const pw.BoxDecoration();
        },
      ),
    ],
  ));
  return doc.save();
}
