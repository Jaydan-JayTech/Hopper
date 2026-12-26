// Migrate (1.15): move a lot of footage. Pick from and to, then it copies,
// checks every file, keeps every folder, and carries on if interrupted.
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../app_scope.dart';
import '../services/file_ops.dart';
import '../services/migrate.dart';
import '../services/system.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/hands_off.dart';
import 'files_screen.dart';

class MigrateScreen extends StatelessWidget {
  const MigrateScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final m = state.migration;
    return Container(
      color: c.bg,
      child: Column(children: [
        ToolTopBar(
          title: 'Migrate',
          badge: m == null
              ? null
              : (m.running ? 'Running · screen stays on' : 'Finished'),
          trailing: m == null
              ? ChunkyButton(
                  label: 'Files',
                  height: 38,
                  onPressed: () => state.openTool('files'))
              : null,
        ),
        Expanded(child: m == null ? const _Setup() : _Running(m: m)),
      ]),
    );
  }
}

class _Setup extends StatefulWidget {
  const _Setup();
  @override
  State<_Setup> createState() => _SetupState();
}

class _SetupState extends State<_Setup> {
  FileOps? _ops;
  String? _from;
  String? _to;
  bool _move = false;
  int? _bytes;
  int _files = 0;
  (int, int)? _space;
  String? _error;

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    AppScope.of(context).fileOps().then((o) {
      if (mounted) setState(() => _ops = o);
    });
  }

  Future<void> _pickFrom() async {
    final d = await pickFolder(context, _ops!,
        title: 'Copy from which folder or drive?');
    if (d == null || !mounted) return;
    setState(() {
      _from = d;
      _bytes = null;
    });
    final (files, bytes) = await countFiles([d]);
    if (mounted) {
      setState(() {
        _files = files;
        _bytes = bytes;
      });
    }
  }

  Future<void> _pickTo() async {
    final d = await pickFolder(context, _ops!, title: 'Copy to which folder?');
    if (d == null || !mounted) return;
    setState(() {
      _to = d;
      _space = null;
    });
    final s = await SystemTools.diskSpace(d);
    if (mounted) setState(() => _space = s);
  }

  Future<void> _start(MigrateJob job) async {
    final problem = await AppScope.of(context).startMigration(job);
    if (mounted && problem != null) setState(() => _error = problem);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final ops = _ops;
    final unfinished = state.unfinishedMigration;
    final job = _from == null || _to == null
        ? null
        : MigrateJob(sources: [_from!], dest: _to!, move: _move);
    final problem = job == null ? null : Migration.problemWith(job);
    final fits = _space == null || _bytes == null || _space!.$2 > _bytes!;
    final ready = job != null && problem == null && fits && _bytes != null;
    final estimate = _bytes == null ? null : state.migrateEstimate(_bytes! * 2);

    Widget pickBox(
            String label, String? path, VoidCallback onPick, String sub) =>
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
                color: c.panel,
                borderRadius: rad(14),
                border:
                    c.pro ? c.border() : Border.all(color: c.line, width: 2)),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              MonoLabel(label),
              const SizedBox(height: 8),
              Text(path == null ? 'Not picked yet' : p.basename(path),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: display(24, path == null ? c.muted : c.ink)),
              const SizedBox(height: 4),
              Text(sub, maxLines: 2, style: body(13.5, c.soft)),
              const SizedBox(height: 12),
              ChunkyButton(
                  label: path == null ? 'Choose' : 'Change',
                  height: 40,
                  onPressed: ops == null ? null : onPick),
            ]),
          ),
        );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(40, 28, 40, 28),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (unfinished != null) ...[
              UnfinishedMigrationCard(job: unfinished),
              const SizedBox(height: 24),
            ],
            Text('Move a lot of footage', style: display(36, c.ink)),
            const SizedBox(height: 6),
            Text(
                'For big jobs: a whole project, a drive, a term’s footage. Keeps every folder, checks every file, carries on if it’s interrupted.',
                style: body(16, c.soft, height: 1.45)),
            if (ops != null && !ops.full) ...[
              const SizedBox(height: 8),
              Text(
                  'Students can migrate too, between the places they can see: plugged-in drives and cards, Movies, Documents and Downloads.',
                  style: body(14, c.muted, height: 1.4)),
            ],
            const SizedBox(height: 22),
            IntrinsicHeight(
              child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    pickBox(
                        'From',
                        _from,
                        _pickFrom,
                        _from == null
                            ? 'A folder or a drive'
                            : (_bytes == null
                                ? 'Counting…'
                                : '${formatBytes(_bytes!)} · $_files file${_files == 1 ? '' : 's'}')),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Center(
                          child: Icon(Icons.arrow_forward,
                              color: c.accent, size: 28, semanticLabel: 'to')),
                    ),
                    pickBox(
                        'To',
                        _to,
                        _pickTo,
                        _to == null
                            ? 'Where it all goes'
                            : (_space == null
                                ? 'Checking space…'
                                : '${formatBytes(_space!.$2)} free')),
                  ]),
            ),
            const SizedBox(height: 16),
            Row(children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Copy')),
                  ButtonSegment(value: true, label: Text('Move'))
                ],
                selected: {_move},
                onSelectionChanged: (v) => setState(() => _move = v.first),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  _move
                      ? 'Copies and checks everything first, then removes the originals.'
                      : 'The originals stay where they are.',
                  style: body(14, c.soft),
                ),
              ),
            ]),
            const SizedBox(height: 20),
            if (problem != null || !fits || _error != null) ...[
              Text(
                  _error ??
                      problem ??
                      'Not enough room: ${formatBytes(_space!.$2)} free, needs ${formatBytes(_bytes!)}.',
                  style: body(15, c.danger, weight: FontWeight.w600)),
              const SizedBox(height: 12),
            ],
            Row(children: [
              ChunkyButton(
                label: estimate == null || !ready
                    ? 'Start'
                    : 'Start: ${aboutLeft(estimate).replaceFirst(' left', '').replaceFirst('About', 'about')}',
                kind: ButtonStyleKind.primary,
                height: 56,
                fontSize: 19,
                onPressed: ready ? () => _start(job) : null,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  state.settings.migrateSpeed > 0
                      ? 'Estimate from this computer’s last migration (${formatBytes(state.settings.migrateSpeed)}/s).'
                      : 'A rough guess until Hopper has timed a migration on this computer.',
                  style: body(13, c.muted),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// "A migration didn't finish": Carry on / Not now.
class UnfinishedMigrationCard extends StatelessWidget {
  const UnfinishedMigrationCard(
      {super.key, required this.job, this.compact = false});
  final MigrateJob job;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
            color: c.panel,
            borderRadius: rad(14),
            border: Border.all(color: c.accent, width: c.pro ? 1 : 2)),
        child: Row(children: [
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('A migration didn’t finish',
                  style: body(17, c.ink, weight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(
                  '${job.label}. Files already copied and checked are kept; the one it was on gets copied again.',
                  style: body(14, c.soft, height: 1.4)),
            ]),
          ),
          const SizedBox(width: 14),
          TextButton(
            onPressed: () {
              if (compact) {
                state.migrateLater();
              } else {
                state.forgetMigration();
              }
            },
            child: Text(compact ? 'Not now' : 'Forget it',
                style: body(14, c.soft, weight: FontWeight.w600)),
          ),
          const SizedBox(width: 8),
          ChunkyButton(
            label: 'Carry on',
            kind: ButtonStyleKind.primary,
            height: 44,
            onPressed: () async {
              final problem = await state.startMigration(job);
              if (problem != null && context.mounted) {
                ScaffoldMessenger.maybeOf(context)
                    ?.showSnackBar(SnackBar(content: Text(problem)));
              }
            },
          ),
        ]),
      ),
    );
  }
}

class _Running extends StatelessWidget {
  const _Running({required this.m});
  final Migration m;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final pct = (m.overall * 100).floor();
    final done = m.phase == MigratePhase.finished;
    final left = m.timeLeft;
    final waiting = m.phase == MigratePhase.waitingForDrive;
    final failed =
        m.files.where((f) => f.status == MigrateStatus.failed).toList();

    String headline;
    String sub;
    if (done && m.cancelled) {
      headline = 'Stopped';
      sub =
          'Files already copied and checked are kept. You can carry on later.';
    } else if (done) {
      headline = failed.isEmpty
          ? 'All copied and checked'
          : 'Finished, with ${failed.length} problem${failed.length == 1 ? '' : 's'}';
      sub =
          '${m.checkedFiles} file${m.checkedFiles == 1 ? '' : 's'} · ${formatBytes(m.totalBytes)}'
          '${m.job.move ? ' · ${m.originalsRemoved} original${m.originalsRemoved == 1 ? '' : 's'} removed' : ''}';
    } else if (waiting) {
      headline = 'Waiting for ${m.waitingFor}';
      sub =
          'Plug it back in (or reconnect the server). Hopper carries on by itself.';
    } else if (m.phase == MigratePhase.removingOriginals) {
      headline = 'Removing the originals';
      sub = 'Everything is copied and checked.';
    } else {
      headline = m.paused ? 'Paused' : '$pct%';
      sub = '${left == null ? 'Working it out…' : aboutLeft(left)} · '
          '${formatBytes((m.copiedBytes + m.checkedBytes) ~/ 2)} of ${formatBytes(m.totalBytes)}'
          '${m.speed > 0 ? ' · ${formatBytes(m.speed ~/ 2)}/s' : ''} · ${failed.length} problem${failed.length == 1 ? '' : 's'}';
    }

    Widget stat(String label, String big, String small) => Expanded(
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
                color: c.panel,
                borderRadius: rad(14),
                border:
                    c.pro ? c.border() : Border.all(color: c.line, width: 2)),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              MonoLabel(label),
              const SizedBox(height: 6),
              Text(big,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: display(22, c.ink)),
              const SizedBox(height: 2),
              Text(small,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: body(13, c.soft)),
            ]),
          ),
        );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(40, 28, 40, 28),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${m.job.move ? 'Moving' : 'Copying'} · ${m.job.label}',
                style: body(15, c.soft, weight: FontWeight.w600)),
            const SizedBox(height: 6),
            Semantics(
              liveRegion: true,
              label: '$headline. $sub',
              child: ExcludeSemantics(
                child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.end,
                    spacing: 18,
                    runSpacing: 4,
                    children: [
                      Text(headline,
                          style: display(done || waiting ? 44 : 72, c.ink,
                                  height: 1)
                              .copyWith(fontFeatures: const [
                            FontFeature.tabularFigures()
                          ])),
                      Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(sub,
                              style:
                                  body(17, c.soft, weight: FontWeight.w500))),
                    ]),
              ),
            ),
            const SizedBox(height: 18),
            ClipRRect(
              borderRadius: rad(6),
              child: LinearProgressIndicator(
                value: done ? 1 : m.overall,
                minHeight: 10,
                backgroundColor: c.lineSoft,
                color: failed.isNotEmpty ? c.warnInk : c.accent,
              ),
            ),
            const SizedBox(height: 20),
            Row(children: [
              stat(
                  'Reading from',
                  m.job.sources.length == 1
                      ? p.basename(p.dirname(m.job.sources.first)).isEmpty
                          ? m.job.sources.first
                          : p.basename(m.job.sources.first)
                      : '${m.job.sources.length} items',
                  'The original'),
              const SizedBox(width: 14),
              stat('Writing to', p.basename(m.job.dest), 'Every folder kept'),
              const SizedBox(width: 14),
              stat('Checked', '${m.checkedFiles} of ${m.files.length} files',
                  'as they land'),
            ]),
            if (!done && m.currentFile.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text('Now: ${m.currentFile}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: body(14, c.muted)),
            ],
            if (failed.isNotEmpty) ...[
              const SizedBox(height: 18),
              const MonoLabel('Problems'),
              const SizedBox(height: 6),
              for (final f in failed.take(20))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text('${f.rel}: ${f.error ?? 'Couldn’t copy'}',
                      style: body(14, c.ink)),
                ),
              if (failed.length > 20)
                Text('…and ${failed.length - 20} more',
                    style: body(14, c.muted)),
            ],
            const SizedBox(height: 24),
            Row(children: [
              Expanded(
                child: Text(
                  done
                      ? (m.cancelled
                          ? 'Nothing was removed from the original.'
                          : 'Every file was read back and compared with the original.')
                      : 'Same as cards: if a drive or the server drops out, it waits for it to come back, then carries on.',
                  style: body(13.5, c.muted, height: 1.4),
                ),
              ),
              const SizedBox(width: 16),
              if (done)
                ChunkyButton(
                    label: 'Done',
                    kind: ButtonStyleKind.primary,
                    height: 48,
                    onPressed: () {
                      state.doneWithMigration();
                      state.closeTool();
                    })
              else ...[
                if (!state.isRoom || state.staffUnlocked) ...[
                  ChunkyButton(
                      label: m.paused ? 'Resume' : 'Pause',
                      height: 48,
                      onPressed: m.paused ? m.resume : m.pause),
                  const SizedBox(width: 10),
                ],
                ChunkyButton(
                  label: 'Stop',
                  height: 48,
                  onPressed: () async {
                    if (await confirmStop(context,
                        needsPin: state.isRoom && !state.staffUnlocked,
                        what: 'migrating')) {
                      m.cancel();
                    }
                  },
                ),
              ],
            ]),
          ]),
        ),
      ),
    );
  }
}
