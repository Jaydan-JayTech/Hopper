part of '../room_screens.dart';

// Pro design, step 3: copying and checking. A big countdown, one bar per
// camera, and the shoot code on the right.

class ProCopying extends StatelessWidget {
  const ProCopying({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final r = state.runner;
    if (r == null) return const SizedBox.shrink();

    final checking = r.phase == OffloadPhase.checking;
    final total = r.totalBytes == 0 ? 1 : r.totalBytes;
    // Copying counts as the first half, checking as the second, so the bar
    // only ever moves forward.
    final copyFrac = (r.bytesDone / total).clamp(0.0, 1.0);
    final checkFrac = (r.checkBytesDone / total).clamp(0.0, 1.0);
    final overall = r.verify ? (copyFrac + checkFrac) / 2 : copyFrac;
    final left = r.timeLeft;
    final cards =
        state.shootCards.isEmpty ? state.roomCardsToCopy : state.shootCards;

    String clock(Duration d) {
      final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
      return h > 0
          ? '$h:${twoDigits(m)}:${twoDigits(s)}'
          : '${twoDigits(m)}:${twoDigits(s)}';
    }

    final headline = r.paused
        ? 'Paused'
        : left == null
            ? '${(overall * 100).floor()}%'
            : clock(left);
    final sub = r.paused
        ? 'Press Resume to carry on'
        : left == null
            ? (checking ? 'checked' : 'copied')
            : '${checking ? 'checking' : 'copying'} · ${formatBytes(r.speed.round())}/s';

    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(30, 26, 30, 22),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            CardOutBanner(runner: r, cards: cards),
            Text(
                checking
                    ? 'Step 3 of 3 · Checking every file · leave the cards in'
                    : 'Step 3 of 3 · Copying · leave the cards in',
                style: body(13, c.muted, weight: FontWeight.w600)),
            const SizedBox(height: 6),
            Semantics(
              liveRegion: true,
              label: r.paused
                  ? 'Paused'
                  : left == null
                      ? '${(overall * 100).floor()} percent done'
                      : '${clock(left)} left',
              child: ExcludeSemantics(
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(headline,
                          style: display(76, c.ink, height: 1).copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ])),
                      const SizedBox(width: 14),
                      Flexible(
                          child: Text(
                              left == null || r.paused ? sub : 'left · $sub',
                              style: body(16, c.soft))),
                    ]),
              ),
            ),
            const SizedBox(height: 16),
            _ProBar(fraction: overall, color: c.accent, height: 10),
            const SizedBox(height: 22),
            Expanded(
              child: ListView(children: [
                for (final card in cards) ...[
                  _ProCardProgress(card: card, runner: r),
                  const SizedBox(height: 12),
                ],
              ]),
            ),
            if (r.currentFile != null && !r.paused)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(children: [
                  PulseDot(color: c.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                        '${checking ? 'Checking' : 'Copying'} ${r.currentFile}',
                        overflow: TextOverflow.ellipsis,
                        style: body(13, c.muted)),
                  ),
                ]),
              ),
            Container(
              padding: const EdgeInsets.only(top: 14),
              decoration:
                  BoxDecoration(border: Border(top: BorderSide(color: c.line))),
              child: Row(children: [
                Expanded(
                  child: Text(
                      'Every file is copied, then read back and compared before Hopper says it’s safe.',
                      style: body(13, c.soft)),
                ),
                const SizedBox(width: 12),
                ChunkyButton(
                  label: r.paused ? 'Resume' : 'Pause',
                  icon: r.paused ? Icons.play_arrow : Icons.pause,
                  onPressed:
                      r.cancelled ? null : (r.paused ? r.resume : r.pause),
                ),
                const SizedBox(width: 10),
                ChunkyButton(
                  label: 'Stop',
                  kind: ButtonStyleKind.quiet,
                  onPressed: r.cancelled
                      ? null
                      : () async {
                          final stop = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: Text('Stop copying?',
                                  style: display(22, c.ink)),
                              content: Text(
                                  'Files already finished stay on the server. The cards are NOT safe to format.',
                                  style: body(15, c.soft)),
                              actions: [
                                ChunkyButton(
                                    label: 'Keep going',
                                    kind: ButtonStyleKind.primary,
                                    onPressed: () => Navigator.pop(ctx, false)),
                                ChunkyButton(
                                    label: 'Stop copying',
                                    kind: ButtonStyleKind.quiet,
                                    onPressed: () => Navigator.pop(ctx, true)),
                              ],
                            ),
                          );
                          if (stop == true) r.cancel();
                        },
                ),
              ]),
            ),
          ]),
        ),
      ),
      _ProShootPanel(state: state),
    ]);
  }
}

class _ProBar extends StatelessWidget {
  const _ProBar({required this.fraction, required this.color, this.height = 8});
  final double fraction;
  final Color color;
  final double height;
  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: fraction.clamp(0.0, 1.0)),
        duration: Motion.d(context, 300),
        builder: (context, v, child) => LinearProgressIndicator(
            value: v,
            minHeight: height,
            backgroundColor: c.lineSoft,
            color: color),
      ),
    );
  }
}

/// One camera's progress: how many of its clips are copied and checked.
class _ProCardProgress extends StatelessWidget {
  const _ProCardProgress({required this.card, required this.runner});
  final SourceCard card;
  final OffloadRunner runner;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final jobs = runner.jobs
        .where((j) =>
            j.sidecarOf == null &&
            j.status != FileStatus.skipped &&
            p.isWithin(card.path, j.file.path))
        .toList();
    final total = jobs.length;
    final copied = jobs
        .where((j) =>
            j.status.index >= FileStatus.copied.index &&
            j.status != FileStatus.failed)
        .length;
    final checked = jobs.where((j) => j.status == FileStatus.done).length;
    final failed = jobs.where((j) => j.status == FileStatus.failed).length;
    final checking = runner.phase == OffloadPhase.checking;
    final frac = total == 0
        ? 1.0
        : (runner.verify ? (copied + checked) / (2 * total) : copied / total);
    final name =
        '${card.label.isEmpty ? '' : '${card.label} · '}${card.model.isEmpty ? card.brand : card.model}';
    final text = failed > 0
        ? '$failed problem${failed == 1 ? '' : 's'} · staff will see this'
        : checking || checked > 0
            ? '$checked of $total checked'
            : '$copied of $total copied';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: c.panel,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: c.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                  color: Color(state.colorFor(card)), shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Expanded(
              child: Text(name,
                  overflow: TextOverflow.ellipsis,
                  style: body(15, c.ink, weight: FontWeight.w700))),
          if (failed > 0) ...[
            Icon(Icons.error_outline, size: 16, color: c.danger),
            const SizedBox(width: 4)
          ],
          if (failed == 0 && frac >= 1) ...[
            Icon(Icons.check_circle, size: 16, color: c.success),
            const SizedBox(width: 4)
          ],
          Text(text,
              style: body(13, failed > 0 ? c.danger : c.soft,
                  weight: FontWeight.w600)),
        ]),
        const SizedBox(height: 12),
        _ProBar(fraction: frac, color: failed > 0 ? c.danger : c.accent),
      ]),
    );
  }
}

/// Right-hand panel: the shoot code and where it's going.
class _ProShootPanel extends StatelessWidget {
  const _ProShootPanel({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final r = state.runner;
    Widget row(String k, String v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 74, child: Text(k, style: body(13, c.soft))),
            Expanded(
                child: Text(v,
                    textAlign: TextAlign.right,
                    style: body(13, c.ink, weight: FontWeight.w600))),
          ]),
        );
    final s = state.settings;
    return Container(
      width: 290,
      padding: const EdgeInsets.fromLTRB(20, 26, 20, 20),
      decoration: BoxDecoration(
          color: const Color(0xFF1B1C20),
          border: Border(left: BorderSide(color: c.line))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Shoot code', style: body(12, c.muted, weight: FontWeight.w600)),
        const SizedBox(height: 4),
        SelectableText(state.shootCode,
            style: display(28, c.accent, weight: FontWeight.w800)),
        const SizedBox(height: 6),
        Text('Take a photo of this. It’s how you and staff find your footage.',
            style: body(13, c.soft, height: 1.5)),
        const SizedBox(height: 14),
        Divider(color: c.line, height: 1),
        const SizedBox(height: 8),
        if (state.whoLabel.isNotEmpty) row('For', state.whoLabel),
        row('Type', state.preset.label),
        row('Going to',
            s.mainDestination.isEmpty ? '—' : p.basename(s.mainDestination)),
        row(
            'Backup',
            s.backupDestination.isEmpty
                ? 'Off'
                : p.basename(s.backupDestination)),
        if (r != null) row('Files', '${r.filesFinished} of ${r.filesToCopy}'),
        const Spacer(),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
              color: c.warnBg, borderRadius: BorderRadius.circular(10)),
          child: Row(children: [
            Icon(Icons.sd_card_alert_outlined, size: 18, color: c.warnInk),
            const SizedBox(width: 8),
            Expanded(
                child: Text(
                    'Leave the cards in until Hopper says they’re safe.',
                    style: body(13, c.warnInk, weight: FontWeight.w600))),
          ]),
        ),
      ]),
    );
  }
}
