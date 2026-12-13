// Staff tools on a shoot in the footage browser: fix it, and check it again.
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../services/library.dart';
import '../services/settings.dart';
import '../services/shoot_tools.dart';
import '../services/system.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// "Fix this shoot": move it, change its day, or fix its title.
/// Pops true when something moved, so the browser reloads.
Future<bool> showFixShootDialog(BuildContext context, Settings settings,
    Shoot shoot, List<String> parents) async {
  final moved = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) =>
        _FixShootDialog(settings: settings, shoot: shoot, parents: parents),
  );
  return moved == true;
}

class _FixShootDialog extends StatefulWidget {
  const _FixShootDialog(
      {required this.settings, required this.shoot, required this.parents});
  final Settings settings;
  final Shoot shoot;
  final List<String> parents;
  @override
  State<_FixShootDialog> createState() => _FixShootDialogState();
}

class _FixShootDialogState extends State<_FixShootDialog> {
  late String _parent;
  late int _day;
  late final TextEditingController _title;
  bool _busy = false;
  String? _error;

  String get _root => widget.settings.mainDestination;
  String get _currentParent {
    final r = p.relative(p.dirname(widget.shoot.path), from: _root);
    return r == '.' ? '' : r;
  }

  @override
  void initState() {
    super.initState();
    _parent = _currentParent;
    final m = RegExp(r'^Day (\d+) - ').firstMatch(widget.shoot.name);
    _day = m == null ? 0 : int.parse(m.group(1)!);
    _title = TextEditingController(text: widget.shoot.title)
      ..addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  String get _newName =>
      renamedShootFolder(widget.shoot.name, day: _day, title: _title.text);
  String _show(String parent, String name) =>
      [if (parent.isNotEmpty) ...p.split(parent), name].join(' / ');

  Future<void> _move() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = await moveShoot(
      mainRoot: _root,
      backupRoot: widget.settings.backupDestination,
      shootPath: widget.shoot.path,
      toParentRel: _parent,
      newName: _newName,
    );
    if (!mounted) return;
    if (err == null) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _busy = false;
        _error = err;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final parents = {...widget.parents, _currentParent}.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final before = _show(_currentParent, widget.shoot.name);
    final after = _show(_parent, _newName);
    final changed = before != after;

    Widget label(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 6, top: 14),
        child: Text(t, style: body(13, c.muted, weight: FontWeight.w600)));

    return AlertDialog(
      title: Text('Fix this shoot', style: display(24, c.ink)),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                    'The shoot code stays ${widget.shoot.code}, so students can still find it.',
                    style: body(14, c.soft)),
                label('Where it goes'),
                DropdownButtonFormField<String>(
                  initialValue: _parent,
                  isExpanded: true,
                  items: [
                    for (final x in parents)
                      DropdownMenuItem(
                          value: x,
                          child: Text(x.isEmpty
                              ? '(top of the footage folder)'
                              : x.replaceAll(RegExp(r'[\\/]'), ' / ')))
                  ],
                  onChanged: _busy
                      ? null
                      : (v) => setState(() => _parent = v ?? _parent),
                ),
                label('Day'),
                DropdownButtonFormField<int>(
                  initialValue: _day,
                  items: [
                    const DropdownMenuItem(
                        value: 0, child: Text('No day number')),
                    for (var d = 1; d <= 20; d++)
                      DropdownMenuItem(value: d, child: Text('Day $d')),
                  ],
                  onChanged:
                      _busy ? null : (v) => setState(() => _day = v ?? _day),
                ),
                label('Title (no names)'),
                TextField(
                    controller: _title,
                    enabled: !_busy,
                    decoration:
                        const InputDecoration(hintText: 'e.g. Interviews')),
                label('Before → after'),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      color: c.bg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: c.line)),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(before,
                            style: body(13, c.muted).copyWith(
                                decoration: changed
                                    ? TextDecoration.lineThrough
                                    : null)),
                        const SizedBox(height: 6),
                        Text(after,
                            style: body(13, changed ? c.success : c.ink,
                                weight: FontWeight.w700)),
                      ]),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      color: c.warnBg, borderRadius: BorderRadius.circular(10)),
                  child: Text(
                      'Moves the folder on the server${widget.settings.backupDestination.isEmpty ? '' : ' and the backup'}. Nothing is copied again or deleted.',
                      style: body(13, c.warnInk, weight: FontWeight.w600)),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!,
                      style: body(14, c.danger, weight: FontWeight.w600)),
                ],
              ]),
        ),
      ),
      actions: [
        ChunkyButton(
            label: 'Cancel',
            kind: ButtonStyleKind.quiet,
            onPressed: _busy ? null : () => Navigator.pop(context, false)),
        ChunkyButton(
            label: _busy ? 'Moving…' : 'Move it',
            kind: ButtonStyleKind.primary,
            onPressed: changed && !_busy ? _move : null),
      ],
    );
  }
}

/// "Check it again": reads every file Hopper copied into the shoot and
/// compares it with the receipt.
Future<void> showCheckShootDialog(
        BuildContext context, Settings settings, Shoot shoot) =>
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CheckShootDialog(settings: settings, shoot: shoot),
    );

class _CheckShootDialog extends StatefulWidget {
  const _CheckShootDialog({required this.settings, required this.shoot});
  final Settings settings;
  final Shoot shoot;
  @override
  State<_CheckShootDialog> createState() => _CheckShootDialogState();
}

class _CheckShootDialogState extends State<_CheckShootDialog> {
  List<RecordedFile> _record = [];
  List<CheckedFile>? _result;
  int _done = 0, _bytes = 0;
  bool _stop = false;
  bool _restoring = false;
  String? _note;

  String? get _backupShoot {
    final root = widget.settings.mainDestination,
        backup = widget.settings.backupDestination;
    if (backup.isEmpty || !p.isWithin(root, widget.shoot.path)) return null;
    return p.join(backup, p.relative(widget.shoot.path, from: root));
  }

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    _record = readShootRecord(widget.shoot.path);
    setState(() {
      _result = null;
      _done = 0;
      _bytes = 0;
    });
    if (_record.isEmpty) {
      setState(() => _result = []);
      return;
    }
    final res = await checkShoot(
      widget.shoot.path,
      _record,
      onProgress: (f, b) {
        if (mounted) {
          setState(() {
            _done = f;
            _bytes = b;
          });
        }
      },
      cancelled: () => _stop,
    );
    if (mounted) setState(() => _result = res);
  }

  Future<void> _restore() async {
    final b = _backupShoot;
    final res = _result;
    if (b == null || res == null) return;
    setState(() => _restoring = true);
    final n = await restoreFromBackup(widget.shoot.path, b, res);
    if (!mounted) return;
    setState(() {
      _restoring = false;
      _note = n == 0
          ? 'The backup didn’t have good copies of those files.'
          : 'Put back $n file${n == 1 ? '' : 's'} from the backup. Checking again…';
    });
    if (n > 0) await _run();
  }

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final res = _result;
    final total = _record.length;
    final totalBytes = _record.fold(0, (a, f) => a + (f.size < 0 ? 0 : f.size));

    Widget content;
    List<Widget> actions;
    if (res == null) {
      content = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
                'Reading every file again and comparing it with what Hopper checked on the day.',
                style: body(14, c.soft)),
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: LinearProgressIndicator(
                  value: totalBytes == 0 ? null : _bytes / totalBytes,
                  minHeight: 10,
                  backgroundColor: c.lineSoft,
                  color: c.accent),
            ),
            const SizedBox(height: 8),
            Semantics(
                liveRegion: true,
                child: Text(
                    '$_done of $total files · ${formatBytes(_bytes)} of ${formatBytes(totalBytes)}',
                    style: body(13, c.soft))),
          ]);
      actions = [
        ChunkyButton(
            label: 'Stop',
            kind: ButtonStyleKind.quiet,
            onPressed: () => setState(() => _stop = true))
      ];
    } else if (total == 0) {
      content = Text(
          'This shoot has no Hopper receipt (the CSV in “_Hopper Reports”), so there’s nothing to compare against.',
          style: body(14, c.soft));
      actions = [
        ChunkyButton(
            label: 'Close',
            kind: ButtonStyleKind.primary,
            onPressed: () => Navigator.pop(context))
      ];
    } else {
      final problems = res.where((x) => x.problem).toList();
      final sizeOnly = res.where((x) => x.state == CheckState.sizeOnly).length;
      final same = res.length - problems.length;
      final stopped = res.length < total;
      content = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Icon(problems.isEmpty ? Icons.check_circle : Icons.error_outline,
                  color: problems.isEmpty ? c.success : c.danger),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  problems.isEmpty
                      ? (stopped
                          ? 'Stopped. $same of $total checked so far, all fine.'
                          : 'All $total files match.')
                      : '$same of ${res.length} files match. ${problems.length} need a look.',
                  style: display(20, c.ink),
                ),
              ),
            ]),
            if (sizeOnly > 0) ...[
              const SizedBox(height: 6),
              Text(
                  '$sizeOnly file${sizeOnly == 1 ? '' : 's'} had no checksum recorded, so only the size was compared.',
                  style: body(13, c.muted)),
            ],
            if (problems.isNotEmpty) ...[
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 220),
                child: ListView(shrinkWrap: true, children: [
                  for (final x in problems)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(children: [
                        Expanded(
                            child: Text(x.file.relPath,
                                overflow: TextOverflow.ellipsis,
                                style: body(13, c.ink))),
                        const SizedBox(width: 10),
                        Text(
                            x.state == CheckState.missing
                                ? '! Missing'
                                : '! Changed',
                            style: body(13, c.danger, weight: FontWeight.w700)),
                      ]),
                    ),
                ]),
              ),
              const SizedBox(height: 8),
              Text(
                _backupShoot == null
                    ? 'There’s no backup folder set, so Hopper can’t put these back.'
                    : 'If the backup still has good copies, Hopper can put them back. A changed file is kept beside it, not deleted.',
                style: body(13, c.soft),
              ),
            ],
            if (_note != null) ...[
              const SizedBox(height: 8),
              Text(_note!, style: body(13, c.ink, weight: FontWeight.w600))
            ],
          ]);
      actions = [
        ChunkyButton(
          label: 'Save as a report',
          kind: ButtonStyleKind.quiet,
          onPressed: () {
            final path = saveCheckReport(widget.shoot.path, res);
            setState(() => _note = path == null
                ? 'Couldn’t save the report.'
                : 'Saved in _Hopper Reports.');
          },
        ),
        if (problems.isNotEmpty && _backupShoot != null)
          ChunkyButton(
              label: _restoring ? 'Putting back…' : 'Put back from the backup',
              onPressed: _restoring ? null : _restore),
        ChunkyButton(
            label: 'Close',
            kind: ButtonStyleKind.primary,
            onPressed: _restoring ? null : () => Navigator.pop(context)),
      ];
    }

    return AlertDialog(
      title:
          Text('Check ${widget.shoot.code} again', style: display(24, c.ink)),
      content: SizedBox(width: 560, child: content),
      actions: actions,
    );
  }
}
