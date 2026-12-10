import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../models.dart';
import '../services/system.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/motion.dart';
import '../widgets/top_bar.dart';

class ReportScreen extends StatelessWidget {
  const ReportScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final r = state.result;
    final c = HopperColors.of(context);
    if (r == null) return const SizedBox.shrink();

    final safe = r.safeToFormat;
    final headline = r.cancelled
        ? 'Stopped early.'
        : r.failed > 0
            ? '${r.failed} file${r.failed == 1 ? '' : 's'} had a problem.'
            : safe
                ? 'Every file is safe.'
                : 'Copied.';
    final sub = r.cancelled
        ? 'Some files were not copied. Keep the card and run Hopper again.'
        : r.failed > 0
            ? 'Do NOT format this card. Check the list in the report, then try again.'
            : safe
                ? 'Copied to ${r.destinations.length} ${r.destinations.length == 1 ? 'place' : 'places'} and checked byte by byte. You can wipe this card.'
                : 'Copied, but not checked (checking is turned off). Keep the card until you have looked at the footage.';
    final finished = r.finished;
    final waiting = state.waitingCards;
    final card = r.card;
    final cardStillIn = state.cards.contains(card);

    return Column(children: [
      HopperTopBar(
        middle: PhaseSteps(active: 2, done: {0, if (r.verified && !r.cancelled) 1}),
        trailing: [Text('Finished ${twoDigits(finished.hour)}:${twoDigits(finished.minute)}', style: mono(13, c.muted))],
      ),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(48, 40, 48, 40),
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.fromLTRB(40, 36, 40, 32),
                decoration: BoxDecoration(
                  color: c.panel,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: c.ink, width: 2),
                  boxShadow: [BoxShadow(color: c.shadow, offset: const Offset(6, 6))],
                ),
                child: Stack(children: [
                  SingleChildScrollView(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      MonoLabel('Offload report · ${card.cameraName} · ${card.volumeName}'),
                      const SizedBox(height: 6),
                      Padding(
                        padding: const EdgeInsets.only(right: 190),
                        child: Text(headline, style: display(52, c.ink, height: 1.05)),
                      ),
                      const SizedBox(height: 10),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 560),
                        child: Text(sub, style: body(17, c.soft, height: 1.4)),
                      ),
                      const SizedBox(height: 24),
                      _StatsGrid(r: r),
                      const SizedBox(height: 20),
                      for (var i = 0; i < r.destinations.length; i++)
                        _DestLine(
                          ok: r.failed == 0 && !r.cancelled,
                          text: r.destinations[i],
                          right: '${r.copied} ${r.verified ? 'checked' : 'copied'}',
                        ),
                      if (r.skipped > 0)
                        _DestLine(ok: null, text: '${r.skipped} files skipped because they were already there', right: 'not copied twice'),
                      for (final j in r.jobs.where((j) => j.status == FileStatus.failed).take(6))
                        _DestLine(ok: false, text: '${j.file.name}: ${j.error ?? 'problem'}', right: ''),
                    ]),
                  ),
                  Positioned(
                    top: 0,
                    right: 0,
                    child: StampIn(
                      child: Transform.rotate(
                      angle: -8 * math.pi / 180,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: safe ? c.success : c.danger, width: 4),
                        ),
                        child: Text(
                          safe ? 'SAFE TO\nFORMAT' : 'DON’T\nFORMAT',
                          textAlign: TextAlign.center,
                          style: display(26, safe ? c.success : c.danger, height: 1.05),
                        ),
                      ),
                    ),
                    ),
                  ),
                ]),
              ),
            ),
            const SizedBox(width: 40),
            SizedBox(
              width: 360,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const MonoLabel('What next'),
                const SizedBox(height: 12),
                if (cardStillIn && !card.isManualFolder)
                  ChunkyButton(
                    label: 'Eject card',
                    icon: Icons.eject_outlined,
                    kind: ButtonStyleKind.primary,
                    height: 64,
                    fontSize: 20,
                    expand: true,
                    onPressed: () async {
                      final err = await state.ejectCard(card);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(err ?? 'Card ejected. You can take it out now.')),
                        );
                      }
                    },
                  ),
                if (cardStillIn && !card.isManualFolder) const SizedBox(height: 12),
                ChunkyButton(
                  label: 'Open project folder',
                  icon: Icons.folder_open_outlined,
                  height: 52,
                  expand: true,
                  onPressed: () => SystemTools.openFolder(r.destinations.first),
                ),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                    child: ChunkyButton(
                      label: 'PDF report',
                      icon: Icons.picture_as_pdf_outlined,
                      height: 52,
                      expand: true,
                      onPressed: r.pdfPath == null ? null : () => SystemTools.openFile(r.pdfPath!),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ChunkyButton(
                      label: 'CSV log',
                      icon: Icons.table_chart_outlined,
                      height: 52,
                      expand: true,
                      onPressed: r.csvPath == null ? null : () => SystemTools.openFile(r.csvPath!),
                    ),
                  ),
                ]),
                const SizedBox(height: 8),
                Text('Both are saved in the project’s “_Hopper Reports” folder.', style: body(12, c.muted)),
                const Spacer(),
                if (waiting.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(color: c.ink, borderRadius: BorderRadius.circular(16)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text('NEXT CARD WAITING', style: mono(12, c.inkOnInk.withValues(alpha: 0.75), weight: FontWeight.w600, letterSpacing: 1)),
                      const SizedBox(height: 8),
                      Text(waiting.first.cameraName, style: display(24, c.inkOnInk)),
                      const SizedBox(height: 4),
                      Text('${waiting.first.files.length} files · goes into ${state.projectFolderName}',
                          style: body(14, c.inkOnInk.withValues(alpha: 0.8))),
                      const SizedBox(height: 14),
                      ChunkyButton(
                        label: 'Start next card',
                        kind: ButtonStyleKind.primary,
                        height: 48,
                        expand: true,
                        onPressed: () => state.offloadNext(waiting.first),
                      ),
                    ]),
                  ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => state.backToStart(),
                  child: Text('Back to the start', style: body(14, c.ink, weight: FontWeight.w600)),
                ),
              ]),
            ),
          ]),
        ),
      ),
    ]);
  }
}

class _StatsGrid extends StatelessWidget {
  const _StatsGrid({required this.r});
  final OffloadResult r;
  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final secs = r.took.inMilliseconds / 1000;
    final stats = [
      ('FILES COPIED', '${r.copied}'),
      ('SIZE', formatBytes(r.bytes)),
      ('COPIES', '${r.destinations.length}'),
      ('PROBLEMS', '${r.failed}'),
      ('TIME TAKEN', formatDuration(r.took)),
      ('AVERAGE SPEED', secs > 0 ? '${formatBytes((r.bytes / secs).round())}/s' : '—'),
    ];
    Widget cell((String, String) s) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.$1, style: body(12, c.muted, weight: FontWeight.w600)),
            const SizedBox(height: 2),
            FittedBox(fit: BoxFit.scaleDown, child: Text(s.$2, style: display(32, c.ink))),
          ]),
        );
    final dashed = BorderSide(color: c.line, width: 2);
    return Container(
      decoration: BoxDecoration(border: Border(top: dashed, bottom: dashed)),
      child: Column(children: [
        Row(children: [for (final s in stats.take(3)) Expanded(child: cell(s))]),
        Row(children: [for (final s in stats.skip(3)) Expanded(child: cell(s))]),
      ]),
    );
  }
}

class _DestLine extends StatelessWidget {
  const _DestLine({required this.ok, required this.text, required this.right});
  final bool? ok;
  final String text;
  final String right;
  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final (mark, color) = switch (ok) {
      true => ('✓', c.success),
      false => ('!', c.danger),
      null => ('=', c.muted),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(children: [
        SizedBox(width: 22, child: Text(mark, style: mono(13, color, weight: FontWeight.w700))),
        Expanded(child: Text(text, overflow: TextOverflow.ellipsis, style: mono(13, c.ink))),
        const SizedBox(width: 12),
        Text(right, style: mono(13, c.muted)),
      ]),
    );
  }
}
