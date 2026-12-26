part of '../room_screens.dart';

// Pro design, step 3: copying and checking. A big countdown, one bar for the
// whole job, a bar per camera, the list of files scrolling as they finish
// (from Classic), and the shoot code on the right.

class ProCopying extends StatelessWidget {
  const ProCopying({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final r = state.runner;
    if (r == null) return const SizedBox.shrink();

    final checking = r.phase == OffloadPhase.checking;
    // One bar for everything: files are checked while the next ones copy, so
    // it only ever moves forward and ends when it's all copied and checked.
    final overall = r.overall.clamp(0.0, 1.0);
    final left = r.timeLeft;
    final cards =
        state.shootCards.isEmpty ? state.roomCardsToCopy : state.shootCards;

    final pct = (overall * 100).floor();
    final headline = r.paused ? 'Paused' : '$pct%';
    final amounts = '${formatBytes(r.bytesDone)} of ${formatBytes(r.totalBytes)}'
        '${r.speed > 0 ? ' · ${formatBytes(r.speed.round())}/s' : ''}';
    final sub = r.paused
        ? 'Press Resume to carry on'
        : left == null
            ? (r.verify ? 'copied + checked' : 'copied')
            : '${aboutLeft(left)} · $amounts';

    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(30, 26, 30, 22),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            CardOutBanner(runner: r, cards: cards),
            Text(
                checking
                    ? 'Step 3 of 3 · Finishing the checks · leave the cards in'
                    : 'Step 3 of 3 · Copying and checking · leave the cards in',
                style: body(13, c.muted, weight: FontWeight.w600)),
            const SizedBox(height: 6),
            Semantics(
              liveRegion: true,
              label: r.paused
                  ? 'Paused'
                  : '$pct percent done${left == null ? '' : ', ${aboutLeft(left).toLowerCase()}'}',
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
                              sub,
                              style: body(17, c.soft, weight: FontWeight.w500))),
                    ]),
              ),
            ),
            const SizedBox(height: 16),
            _ProBar(fraction: overall, color: c.accent, height: 10),
            const SizedBox(height: 22),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 200),
              child: ListView(shrinkWrap: true, children: [
                for (final card in cards) ...[
                  _ProCardProgress(card: card, runner: r),
                  const SizedBox(height: 10),
                ],
              ]),
            ),
            const SizedBox(height: 4),
            Expanded(child: _ProFileList(runner: r)),
            const SizedBox(height: 12),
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
                      'Every file is read back and compared while the next ones copy. The screen stays on until it’s done.',
                      style: body(13, c.soft)),
                ),
                const SizedBox(width: 12),
                ChunkyButton(
                  label: 'Stop',
                  kind: ButtonStyleKind.quiet,
                  onPressed: r.cancelled
                      ? null
                      : () async {
                          // Students can watch; only staff can stop a copy.
                          if (await confirmStop(context, needsPin: !state.staffUnlocked)) r.cancel();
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
      borderRadius: rad(height),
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
          borderRadius: rad(12),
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
        if (state.isApprenticePc) ...[
          Text('Saved with the project', style: body(14, c.ink, weight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text('Shoot code ${state.shootCode}', style: body(13, c.muted)),
        ] else ...[
          Text('Shoot code', style: body(12, c.muted, weight: FontWeight.w600)),
          const SizedBox(height: 4),
          SelectableText(state.shootCode,
              style: display(28, c.accent)),
          const SizedBox(height: 6),
          Text('Take a photo of this. It’s how you and staff find your footage.',
              style: body(13, c.soft, height: 1.5)),
        ],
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
              color: c.warnBg, borderRadius: rad(10)),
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


/// Every file, scrolling to keep the ones being worked on in view (brought
/// over from Classic). Rows: ✓ copied + checked, copying, checking, waiting.
class _ProFileList extends StatelessWidget {
  const _ProFileList({required this.runner});
  final OffloadRunner runner;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final jobs = runner.jobs.where((j) => j.sidecarOf == null).toList();
    final current = jobs.indexWhere((j) => j.status == FileStatus.copying || j.status == FileStatus.verifying);
    final done = jobs.where((j) => j.status == FileStatus.done).length;
    return Container(
      decoration: BoxDecoration(color: c.panel, borderRadius: rad(14), border: Border.all(color: c.line)),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(children: [
            Text('Files', style: display(15, c.ink)),
            const Spacer(),
            Text('$done of ${jobs.length} checked', style: body(13, c.muted)),
          ]),
        ),
        Expanded(
          child: FollowingList(
            itemCount: jobs.length,
            itemExtent: 40,
            current: current,
            itemBuilder: (context, i) => _ProFileRow(job: jobs[i]),
          ),
        ),
      ]),
    );
  }
}

class _ProFileRow extends StatelessWidget {
  const _ProFileRow({required this.job});
  final CopyJob job;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final (label, colour) = switch (job.status) {
      FileStatus.done => ('✓ Copied + checked', c.successInk),
      FileStatus.copying => ('Copying ${(job.progress * 100).floor()}%', c.accent),
      FileStatus.copied => ('Copied, checking soon', c.soft),
      FileStatus.verifying => ('Checking…', c.accent),
      FileStatus.failed => ('Problem', c.danger),
      FileStatus.skipped => ('Already copied', c.muted),
      _ => ('Waiting', c.muted),
    };
    final live = job.status == FileStatus.copying || job.status == FileStatus.verifying;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: live ? c.accent.withValues(alpha: 0.08) : null,
        border: Border(top: BorderSide(color: c.lineSoft)),
      ),
      child: Row(children: [
        Expanded(
          flex: 3,
          child: Text(job.file.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(13, c.ink, weight: FontWeight.w500)),
        ),
        Expanded(
          flex: 2,
          child: Text(formatBytes(job.size), maxLines: 1, style: body(13, c.muted)),
        ),
        Text(label, style: body(13, colour, weight: FontWeight.w600)),
      ]),
    );
  }
}

