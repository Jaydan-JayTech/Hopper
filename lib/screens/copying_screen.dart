import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../models.dart';
import '../services/room.dart';
import '../services/system.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/follow_list.dart';
import '../widgets/motion.dart';
import '../widgets/top_bar.dart';
import 'carry_on_widgets.dart';

class CopyingScreen extends StatelessWidget {
  const CopyingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final r = state.runner;
    final c = HopperColors.of(context);
    if (r == null) return const SizedBox.shrink();
    final card = state.selected;
    final room = state.isRoom && !state.staffUnlocked;

    final phaseIndex = switch (r.phase) {
      OffloadPhase.copying => 0,
      OffloadPhase.checking => 1,
      OffloadPhase.proxies => 1,
      OffloadPhase.finished => 2,
    };
    final copyFrac = r.totalBytes == 0 ? 1.0 : r.bytesDone / r.totalBytes;
    final checkFrac = r.totalBytes == 0 ? 1.0 : r.checkBytesDone / r.totalBytes;
    // The big number matches the bar: copying 0→100%, then checking 0→100%.
    final stageFrac = switch (r.phase) {
      OffloadPhase.copying => copyFrac,
      OffloadPhase.checking => checkFrac,
      _ => 1.0,
    };
    final pct = (stageFrac * 100).clamp(0, 100).floor();
    final word = switch (r.phase) {
      OffloadPhase.copying => 'copied',
      OffloadPhase.checking => 'checked',
      OffloadPhase.proxies => 'proxies',
      OffloadPhase.finished => 'done',
    };
    final bigNumber = r.phase == OffloadPhase.proxies
        ? '${r.proxiesDone}/${r.proxiesTotal}'
        : '$pct%';

    final left = r.timeLeft;

    return Column(children: [
      HopperTopBar(
        middle: PhaseSteps(active: phaseIndex, done: {if (phaseIndex >= 1) 0}),
        trailing: [
          Text(room ? 'Shoot ${state.shootCode} · ${state.preset.label}' : '${state.projectFolderName} · Day ${state.day}', style: mono(13, c.muted)),
        ],
      ),
      Expanded(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(48, 40, 48, 32),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                CardOutBanner(runner: r, cards: state.shootCards.isEmpty ? state.cards : state.shootCards),
                AnimatedSwitcher(
                  duration: Motion.d(context, 300),
                  transitionBuilder: Motion.screenTransition,
                  child: room && state.justAdded != null
                      ? _AddedBanner(key: ValueKey(state.justAdded!.path), card: state.justAdded!)
                      : const SizedBox(key: ValueKey('none')),
                ),
                MonoLabel(
                    '${r.phase == OffloadPhase.copying ? (r.verify ? 'Step 1 of 2 · copying · ' : 'Copying · ') : r.phase == OffloadPhase.checking ? 'Step 2 of 2 · checking every file · ' : ''}'
                    '${room ? '${state.shootCardCount} card${state.shootCardCount == 1 ? '' : 's'} → ${r.projectRoots.length} ${r.projectRoots.length == 1 ? 'place' : 'places'}'
                    : '${card?.cameraName ?? 'Card'} · ${card?.volumeName ?? ''} → ${r.projectRoots.length} ${r.projectRoots.length == 1 ? 'place' : 'places'}'}'),
                const SizedBox(height: 6),
                Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: r.phase == OffloadPhase.proxies
                          ? Text(bigNumber, style: display(148, c.ink, height: 0.95))
                          : CountText(value: pct.toDouble(), suffix: '%', style: display(148, c.ink, height: 0.95)),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Text(word, style: display(28, c.soft, weight: FontWeight.w600)),
                ]),
                if (r.currentFile != null) ...[
                  const SizedBox(height: 6),
                  Row(children: [
                    if (!r.paused) PulseDot(color: c.accent),
                    if (!r.paused) const SizedBox(width: 6),
                    Expanded(child: Text(
                    r.paused ? 'Paused' : '${r.phase == OffloadPhase.checking ? 'Checking' : r.phase == OffloadPhase.proxies ? 'Making proxy for' : 'Copying'} ${r.currentFile}',
                    style: mono(13, c.muted),
                  )),
                  ]),
                ],
                const SizedBox(height: 28),
                for (var i = 0; i < r.projectRoots.length; i++) ...[
                  _Bar(
                    label: i == 0 ? 'Main drive' : 'Backup drive',
                    path: r.projectRoots[i],
                    fraction: r.phase == OffloadPhase.copying ? copyFrac : (r.verify ? checkFrac : 1),
                    right: r.phase == OffloadPhase.copying
                        ? '${(copyFrac * 100).floor()}% · ${formatBytes(r.bytesDone)} / ${formatBytes(r.totalBytes)}'
                        : r.verify
                            ? 'checking ${(checkFrac * 100).floor()}%'
                            : 'copied',
                    color: i == 0 ? c.ink : c.accent,
                  ),
                  const SizedBox(height: 18),
                ],
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: _Stat(label: 'TIME LEFT', value: left == null ? '—' : formatDuration(left))),
                  const SizedBox(width: 14),
                  Expanded(child: _Stat(label: 'FILES', value: '${r.filesFinished} / ${r.filesToCopy}')),
                  const SizedBox(width: 14),
                  Expanded(child: _Stat(label: 'SPEED', value: r.paused ? 'paused' : '${formatBytes(r.speed.round())}/s')),
                ]),
                const Spacer(),
                Row(children: [
                  Expanded(
                    child: Container(
                      height: 52,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(
                        color: c.warnBg,
                        borderRadius: BorderRadius.circular(12),
                        border: c.border(2),
                      ),
                      child: Row(children: [
                        Icon(Icons.warning_amber_rounded, color: c.warnInk),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text('Leave the card in. Hopper will tell you when it’s safe.',
                              overflow: TextOverflow.ellipsis, style: body(15, c.warnInk, weight: FontWeight.w600)),
                        ),
                      ]),
                    ),
                  ),
                  const SizedBox(width: 14),
                  ChunkyButton(
                    label: r.paused ? 'Resume' : 'Pause',
                    icon: r.paused ? Icons.play_arrow : Icons.pause,
                    height: 52,
                    onPressed: r.cancelled ? null : (r.paused ? r.resume : r.pause),
                  ),
                  const SizedBox(width: 10),
                  ChunkyButton(
                    label: 'Stop',
                    height: 52,
                    kind: ButtonStyleKind.dark,
                    onPressed: r.cancelled
                        ? null
                        : () async {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: Text('Stop copying?', style: display(22, c.ink)),
                                content: Text(
                                    'Files already finished stay in the project. The card is NOT safe to format.',
                                    style: body(15, c.soft)),
                                actions: [
                                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep going')),
                                  TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Stop')),
                                ],
                              ),
                            );
                            if (ok == true) r.cancel();
                          },
                  ),
                ]),
              ]),
            ),
          ),
          Container(
            width: 460,
            decoration: BoxDecoration(color: c.panel, border: Border(left: c.side(2))),
            child: _FileList(jobs: r.jobs.where((j) => j.sidecarOf == null).toList()),
          ),
        ]),
      ),
    ]);
  }
}

class _AddedBanner extends StatelessWidget {
  const _AddedBanner({super.key, required this.card});
  final SourceCard card;
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    const d = HopperColors.dark;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
        decoration: BoxDecoration(
          color: d.bg,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [BoxShadow(color: c.accent, offset: const Offset(5, 5))],
        ),
        child: Row(children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: Color(state.colorFor(card)), borderRadius: BorderRadius.circular(11), border: Border.all(color: d.ink, width: 2)),
            child: Text(card.label.isEmpty ? '+' : card.label.split(' ').last.substring(0, 1), style: display(18, Colors.white)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('New card: ${card.label} · ${card.model.isEmpty ? card.brand : card.model}', style: display(19, d.ink)),
              Text('Added to this shoot. It’ll copy after the others.', style: body(14, d.soft)),
            ]),
          ),
          OutlinedButton(
            onPressed: () => state.removeFromShoot(card),
            style: OutlinedButton.styleFrom(foregroundColor: d.ink, side: BorderSide(color: d.ink, width: 2)),
            child: const Text('Not this shoot'),
          ),
        ]),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.label, required this.path, required this.fraction, required this.right, required this.color});
  final String label;
  final String path;
  final double fraction;
  final String right;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Text(label, style: body(15, c.ink, weight: FontWeight.w700)),
        const SizedBox(width: 10),
        Expanded(child: Text(path, overflow: TextOverflow.ellipsis, style: body(13, c.muted))),
        const SizedBox(width: 10),
        Text(right, style: mono(14, c.ink)),
      ]),
      const SizedBox(height: 8),
      ShimmerBar(fraction: fraction, color: color),
    ]);
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return InkBox(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: body(12, c.muted, weight: FontWeight.w600)),
        const SizedBox(height: 2),
        FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: display(28, c.ink))),
      ]),
    );
  }
}

class _FileList extends StatelessWidget {
  const _FileList({required this.jobs});
  final List<CopyJob> jobs;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final problems = jobs.where((j) => j.status == FileStatus.failed).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 12),
        child: Row(children: [
          const MonoLabel('Every file'),
          const Spacer(),
          Text(problems == 0 ? '0 problems' : '$problems problem${problems == 1 ? '' : 's'}',
              style: body(13, problems == 0 ? c.muted : c.danger, weight: FontWeight.w600)),
        ]),
      ),
      Expanded(
        child: FollowingList(
          itemCount: jobs.length,
          itemExtent: 54,
          current: jobs.indexWhere((j) => j.status == FileStatus.copying || j.status == FileStatus.verifying),
          itemBuilder: (context, i) => _FileRow(job: jobs[i]),
        ),
      ),
    ]);
  }
}

class _FileRow extends StatelessWidget {
  const _FileRow({required this.job});
  final CopyJob job;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final (String mark, Color bg, Color fg, String text, Color tagBg, Color tagFg) = switch (job.status) {
      FileStatus.done => ('✓', c.success, c.panel, 'Copied + checked', c.successSoft, c.successInk),
      FileStatus.copied => ('✓', c.ink, c.inkOnInk, 'Copied', c.bg, c.soft),
      FileStatus.copying => ('↓', c.accent, c.onAccent, 'Copying ${(job.progress * 100).floor()}%', c.accentSoft, c.ink),
      FileStatus.verifying => ('⟳', c.accent, c.onAccent, 'Checking', c.accentSoft, c.ink),
      FileStatus.waiting => ('·', c.lineSoft, c.muted, 'Waiting', c.bg, c.soft),
      FileStatus.skipped => ('=', c.line, c.soft, 'Already there', c.bg, c.soft),
      FileStatus.failed => ('!', c.danger, c.panel, 'Problem', c.bg, c.danger),
    };
    return Tooltip(
      message: job.error ?? job.relativeTarget,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 22),
        decoration: BoxDecoration(border: Border(top: BorderSide(color: c.lineSoft))),
        child: Row(children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
            child: Text(mark, style: body(15, fg, weight: FontWeight.w700)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(job.file.name, overflow: TextOverflow.ellipsis, style: mono(13, c.ink, weight: FontWeight.w600)),
              Text('${formatBytes(job.size)} · ${job.file.details ?? job.file.kind.label}',
                  overflow: TextOverflow.ellipsis, style: body(12, c.muted)),
            ]),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: tagBg, borderRadius: BorderRadius.circular(999)),
            child: Text(text, style: body(12, tagFg, weight: FontWeight.w600)),
          ),
        ]),
      ),
    );
  }
}
