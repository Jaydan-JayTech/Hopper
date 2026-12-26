// The new setup (1.16): fewer steps, live checks, joins the other Hopper
// computers. Replaces the mode chooser and the old quick start.
//
//   Welcome → 1 What's this computer for → 2 Join the others →
//   3 Checking everything → 4 Ready
import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../app_scope.dart';
import '../app_state.dart';
import '../services/settings.dart';
import '../services/shared_setup.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Lets tests choose folders without a system dialog.
typedef FolderChooser = Future<String?> Function();

class SetupWizard extends StatefulWidget {
  const SetupWizard({super.key, this.chooseFolder, this.startStep = 0});
  final FolderChooser? chooseFolder;
  final int startStep;
  @override
  State<SetupWizard> createState() => _SetupWizardState();
}

enum _Kind { room, apprentice, staff }

enum _Pill { good, slow, problem, checking, info }

class _CheckRow {
  _CheckRow(this.name, this.pill, this.result, this.fix);
  final String name;
  final _Pill pill;
  final String result;
  final String fix;
}

class _SetupWizardState extends State<SetupWizard> {
  late int _step = widget.startStep; // 0 welcome, 1–4
  _Kind? _kind;
  FoundSetup? _found;
  bool _joined = false;
  bool _scratch = false;
  final _room = TextEditingController();
  final _pin1 = TextEditingController();
  final _pin2 = TextEditingController();
  String? _pinProblem;
  List<_CheckRow> _checks = [];
  bool _checking = false;
  AppState? _state;

  Settings get s => _state!.settings;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_state != null) return;
    _state = AppScope.of(context);
    _room.text = s.roomName;
    _kind = switch (s.deviceMode) {
      'room' => s.apprenticePc ? _Kind.apprentice : _Kind.room,
      'staff' => _Kind.staff,
      _ => null,
    };
    if (s.mainDestination.isNotEmpty) _look();
  }

  @override
  void dispose() {
    for (final t in [_room, _pin1, _pin2]) {
      t.dispose();
    }
    super.dispose();
  }

  // ---------- Step 1 ----------

  void _pickKind(_Kind k) {
    setState(() => _kind = k);
    s.update((x) {
      x.deviceMode = k == _Kind.staff ? 'staff' : 'room';
      x.apprenticePc = k == _Kind.apprentice;
      x.design = 'pro'; // Pro is the default look (Classic stays in Settings)
      if (k == _Kind.apprentice && x.roomName == 'Media Room') {
        x.roomName = 'Apprenticeship';
      }
      if (k == _Kind.staff) x.roomType = 'ingest';
    });
    _room.text = s.roomName;
  }

  // ---------- Step 2 ----------

  Future<void> _chooseServer() async {
    final path = widget.chooseFolder != null
        ? await widget.chooseFolder!()
        : await getDirectoryPath(confirmButtonText: 'Use this folder');
    if (path == null || !mounted) return;
    s.update((x) => x.mainDestination = path);
    _look();
  }

  void _look() {
    setState(() {
      _found = SharedSetup.find(s.mainDestination);
      _joined = false;
      _scratch = _found == null || !_found!.any;
    });
  }

  void _useTheirs() {
    final f = _found;
    if (f == null) return;
    if (f.setup != null) {
      SharedSetup.apply(f.setup!, s, statsFolder: f.statsFolder);
    } else if (f.statsFolder.isNotEmpty) {
      s.statsFolder = f.statsFolder;
    }
    _saveRoomName();
    s.update((_) {});
    setState(() {
      _joined = true;
      // Without their setup (the stats folder can't be read from here), a PIN is still needed.
      _scratch = s.staffPinHash.isEmpty;
    });
    if (!_scratch) _go(3);
  }

  void _saveRoomName() {
    final name = _room.text.trim();
    if (_kind != _Kind.staff && name.isNotEmpty) s.roomName = name;
  }

  Future<void> _chooseStats() async {
    final path = widget.chooseFolder != null
        ? await widget.chooseFolder!()
        : await getDirectoryPath(confirmButtonText: 'Use this folder');
    if (path == null || !mounted) return;
    s.update((x) => x.statsFolder = path);
    setState(() {});
  }

  bool _scratchDone() {
    if (s.staffPinHash.isNotEmpty && _pin1.text.isEmpty) return true;
    final a = _pin1.text.trim(), b = _pin2.text.trim();
    if (!RegExp(r'^\d{4,8}$').hasMatch(a)) {
      setState(() => _pinProblem = 'Use 4 to 8 numbers.');
      return false;
    }
    if (a != b) {
      setState(() => _pinProblem = 'The two PINs don’t match.');
      return false;
    }
    s.staffPinHash = Settings.hashPin(a);
    setState(() => _pinProblem = null);
    return true;
  }

  String? get _step2Blocker {
    if (s.mainDestination.isEmpty) {
      return 'Pick the footage folder on the server';
    }
    if (_kind == _Kind.staff && s.statsFolder.isEmpty && _scratch) {
      return 'Pick the staff stats folder';
    }
    return null;
  }

  void _step2Next() {
    _saveRoomName();
    if (_scratch && !_scratchDone()) return;
    s.update((_) {});
    _go(3);
  }

  // ---------- Step 3 ----------

  Future<void> _runChecks() async {
    if (_checking) return;
    setState(() => _checking = true);
    final rows = <_CheckRow>[];
    final server = s.mainDestination;
    // Server folder: can this computer write there?
    var canWrite = false;
    try {
      final t = File(p.join(
          server, '.hopper_setup_${DateTime.now().microsecondsSinceEpoch}'));
      await t.writeAsString('ok');
      await t.delete();
      canWrite = true;
      rows.add(_CheckRow('Server folder', _Pill.good, 'can write',
          'Writes and deletes a test file.'));
    } catch (_) {
      rows.add(_CheckRow('Server folder', _Pill.problem, 'can’t write',
          'Ask IT for read and write access to this folder for this computer.'));
    }
    if (canWrite && _kind != _Kind.staff) {
      final mbps = await _writeSpeed(server);
      rows.add(mbps == null
          ? _CheckRow('Server speed', _Pill.problem, 'couldn’t test',
              'Check the network cable.')
          : mbps >= 60
              ? _CheckRow(
                  'Server speed',
                  _Pill.good,
                  '${mbps.round()} MB/s',
                  mbps >= 95
                      ? 'Wired, 1 Gb. As fast as this network goes.'
                      : 'Fine for copying.')
              : _CheckRow('Server speed', _Pill.slow, '${mbps.round()} MB/s',
                  'Slow. Use a wired network, not Wi-Fi, if you can.'));
    }
    if (_kind != _Kind.staff) {
      if (s.backupDestination.isEmpty) {
        rows.add(_CheckRow('Backup drive', _Pill.info, 'none',
            'Optional, but strongly recommended.'));
      } else {
        final mbps = await _writeSpeed(s.backupDestination);
        rows.add(mbps == null
            ? _CheckRow(
                'Backup drive', _Pill.problem, 'not found', 'Is it plugged in?')
            : mbps >= 80
                ? _CheckRow('Backup drive', _Pill.good, '${mbps.round()} MB/s',
                    'Fast enough.')
                : _CheckRow('Backup drive', _Pill.slow, '${mbps.round()} MB/s',
                    'It might be in a USB 2 port. Use a blue USB 3 or USB-C port.'));
      }
      final reader = await _cardSpeed();
      rows.add(reader == null
          ? _CheckRow('Card reader', _Pill.info, 'no card',
              'Put any card in to test it.')
          : reader >= 60
              ? _CheckRow('Card reader', _Pill.good, '${reader.round()} MB/s',
                  'Reading a card at full speed.')
              : _CheckRow('Card reader', _Pill.slow, '${reader.round()} MB/s',
                  'Slow. Try a USB 3 reader, or a different port.'));
    }
    final awake =
        Platform.isMacOS ? File('/usr/bin/caffeinate').existsSync() : true;
    rows.add(awake
        ? _CheckRow('Stay awake', _Pill.good, 'ready',
            'The screen stays on while copying.')
        : _CheckRow('Stay awake', _Pill.slow, 'not available',
            'The screen might sleep during long copies. Turn off sleep in System Settings.'));
    if (!mounted) return;
    setState(() {
      _checks = rows;
      _checking = false;
    });
  }

  /// Writes 32 MB, then removes it. MB/s, or null if it can't.
  Future<double?> _writeSpeed(String folder) async {
    try {
      final f = File(p.join(
          folder, '.hopper_speed_${DateTime.now().microsecondsSinceEpoch}'));
      final data = Uint8List(32 * 1024 * 1024);
      final sw = Stopwatch()..start();
      await f.writeAsBytes(data, flush: true);
      sw.stop();
      await f.delete();
      return 32 / (sw.elapsedMilliseconds / 1000).clamp(0.001, 1e9);
    } catch (_) {
      return null;
    }
  }

  /// Reads up to 64 MB from the biggest file near the top of the first card.
  Future<double?> _cardSpeed() async {
    try {
      final drives = await _state!.pluggedInDrives();
      for (final d in drives) {
        File? biggest;
        var size = 0;
        await for (final e in Directory(d.path)
            .list(recursive: true, followLinks: false)
            .take(400)) {
          if (e is File) {
            final n = e.lengthSync();
            if (n > size) {
              size = n;
              biggest = e;
            }
          }
        }
        if (biggest == null || size < 8 * 1024 * 1024) continue;
        final raf = biggest.openSync();
        final sw = Stopwatch()..start();
        var read = 0;
        try {
          while (read < 64 * 1024 * 1024) {
            final chunk = raf.readSync(8 * 1024 * 1024);
            if (chunk.isEmpty) break;
            read += chunk.length;
          }
        } finally {
          raf.closeSync();
        }
        sw.stop();
        return (read / 1024 / 1024) /
            (sw.elapsedMilliseconds / 1000).clamp(0.001, 1e9);
      }
    } catch (_) {}
    return null;
  }

  Future<void> _chooseBackup() async {
    final path = widget.chooseFolder != null
        ? await widget.chooseFolder!()
        : await getDirectoryPath(confirmButtonText: 'Use this folder');
    if (path == null || !mounted) return;
    s.update((x) => x.backupDestination = path);
    _runChecks();
  }

  // ---------- Finish ----------

  void _finish() {
    s.update((x) => x.setupDone = true);
    SharedSetup.register(s);
    SharedSetup.publish(s);
  }

  void _go(int step) {
    setState(() => _step = step);
    if (step == 3) _runChecks();
  }

  // ---------- UI ----------

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final Widget page = switch (_step) {
      0 => _welcome(c),
      1 => _what(c),
      2 => _join(c),
      3 => _check(c),
      _ => _ready(c),
    };
    return Container(
      color: c.bg,
      child: Column(children: [
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(48, 40, 48, 28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1000),
                child: AnimatedSwitcher(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 220),
                  child: KeyedSubtree(key: ValueKey(_step), child: page),
                ),
              ),
            ),
          ),
        ),
        if (_step >= 1 && _step <= 4) _Dots(on: _step - 1, n: 4),
        const SizedBox(height: 22),
      ]),
    );
  }

  Widget _stepLabel(HopperColors c, int n) =>
      Text('Step $n of 4', style: body(14, c.accent, weight: FontWeight.w700));

  Widget _welcome(HopperColors c) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Hopper', style: display(96, c.ink, height: 1)),
      const SizedBox(height: 10),
      Text('Copy every card. Check every file. Find it again.',
          style: body(22, c.soft, weight: FontWeight.w500)),
      const SizedBox(height: 40),
      ChunkyButton(
          label: 'Set up this computer',
          kind: ButtonStyleKind.primary,
          height: 60,
          fontSize: 20,
          onPressed: () => _go(1)),
      const SizedBox(height: 14),
      Text(
          'Takes about 2 minutes. Staff only: you’ll make or enter the staff PIN.',
          style: body(15, c.muted)),
      const SizedBox(height: 28),
      TextButton(
        onPressed: () => s.update((x) {
          x.deviceMode = 'classic';
          x.setupDone = true;
        }),
        child: Text('Just me, on my own computer',
            style: body(14, c.soft, weight: FontWeight.w600)),
      ),
    ]);
  }

  Widget _what(HopperColors c) {
    Widget tile(
        _Kind k, IconData icon, String title, String sub, List<String> points) {
      final on = _kind == k;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          label: '$title. $sub',
          child: Material(
            color: on ? c.accentSoft : c.panel,
            shape: RoundedRectangleBorder(
                borderRadius: rad(14),
                side: on ? BorderSide(color: c.accent, width: 2) : c.side()),
            child: InkWell(
              borderRadius: rad(14),
              onTap: () => _pickKind(k),
              child: Padding(
                padding: const EdgeInsets.all(22),
                child: ExcludeSemantics(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(icon, size: 30, color: on ? c.accent : c.soft),
                        const SizedBox(height: 14),
                        Text(title, style: display(24, c.ink)),
                        const SizedBox(height: 4),
                        Text(sub, style: body(14.5, c.soft)),
                        const SizedBox(height: 14),
                        for (final pt in points)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Padding(
                                      padding: const EdgeInsets.only(top: 2),
                                      child: Icon(Icons.check,
                                          size: 16,
                                          color: on ? c.accent : c.muted)),
                                  const SizedBox(width: 8),
                                  Expanded(
                                      child: Text(pt, style: body(14, c.ink))),
                                ]),
                          ),
                      ]),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _stepLabel(c, 1),
      const SizedBox(height: 6),
      Text('What’s this computer for?', style: display(44, c.ink)),
      const SizedBox(height: 24),
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          tile(_Kind.room, Icons.tv_outlined, 'Room PC',
              'Where students put cards in', [
            'Big room screen',
            'Hands-off lock while copying',
            'Student file view',
            'Shoot codes'
          ]),
          const SizedBox(width: 16),
          tile(_Kind.apprentice, Icons.school_outlined, 'Apprenticeship PC',
              'For the apprenticeship team', [
            'Full file browser',
            'Migrate and delete',
            'No big code screen'
          ]),
          const SizedBox(width: 16),
          tile(_Kind.staff, Icons.bar_chart, 'Staff office',
              'To watch the rooms', [
            'Live rooms and ON AIR',
            'Footage, clear-out, bookings',
            'Trial report',
            'No cards'
          ]),
        ]),
      ),
      const SizedBox(height: 26),
      Row(children: [
        TextButton(onPressed: () => _go(0), child: const Text('Back')),
        const Spacer(),
        ChunkyButton(
            label: 'Next',
            kind: ButtonStyleKind.primary,
            height: 52,
            onPressed: _kind == null ? null : () => _go(2)),
      ]),
    ]);
  }

  Widget _join(HopperColors c) {
    final f = _found;
    final server = s.mainDestination;
    final blocker = _step2Blocker;
    String type(String t) => switch (t) {
          'staff' => 'staff office',
          'apprentice' => 'apprenticeship',
          _ => 'room'
        };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _stepLabel(c, 2),
      const SizedBox(height: 6),
      Text('Join the other Hopper computers', style: display(44, c.ink)),
      const SizedBox(height: 6),
      Text(
          'Pick the footage folder on the server. If other Hopper PCs already use it, this one copies their setup.',
          style: body(16, c.soft, height: 1.45)),
      const SizedBox(height: 20),
      Container(
        padding: const EdgeInsets.fromLTRB(18, 12, 10, 12),
        decoration: BoxDecoration(
            color: c.panel, borderRadius: rad(14), border: c.border()),
        child: Row(children: [
          Icon(Icons.dns_outlined, color: c.soft, semanticLabel: 'Server'),
          const SizedBox(width: 12),
          Expanded(
            child: Text(server.isEmpty ? 'No folder picked yet' : server,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: body(15, server.isEmpty ? c.muted : c.ink,
                    weight: FontWeight.w600)),
          ),
          ChunkyButton(
              label: server.isEmpty ? 'Choose' : 'Change',
              height: 40,
              onPressed: _chooseServer),
        ]),
      ),
      const SizedBox(height: 16),
      if (f != null && f.any && !_joined) ...[
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
              color: c.panel,
              borderRadius: rad(14),
              border: Border.all(color: c.success)),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Found',
                style: body(13, c.successInk, weight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(
                '${f.computers.length} other Hopper computer${f.computers.length == 1 ? '' : 's'}: '
                '${f.computers.map((e) => e.name).join(', ')}',
                style: body(17, c.ink, weight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(
                f.computers
                    .map((e) => '${e.name} (${type(e.type)})')
                    .join(' · '),
                style: body(13, c.muted)),
            const SizedBox(height: 12),
            if (f.setup != null) ...[
              for (final line in [
                'Staff PIN, courses, apprenticeship projects',
                'Stats folder, folder layout and copying settings',
                'Look: ${f.setup!['design'] == 'pro' ? 'Pro' : 'Classic'}',
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text('✓ $line', style: body(14.5, c.ink)),
                ),
            ] else
              Text(
                  'Their setup is in the staff stats folder, which this computer can’t read yet. You’ll enter the staff PIN instead.',
                  style: body(14, c.soft, height: 1.4)),
          ]),
        ),
        const SizedBox(height: 16),
      ],
      if (f != null && !f.any && server.isNotEmpty) ...[
        Text(
            'No other Hopper computers use this folder yet, so this is the first.',
            style: body(15, c.soft)),
        const SizedBox(height: 16),
      ],
      if (_kind != _Kind.staff) ...[
        Text(
            _kind == _Kind.apprentice
                ? 'This computer’s name'
                : 'This room’s name',
            style: body(14, c.muted, weight: FontWeight.w600)),
        const SizedBox(height: 6),
        SizedBox(width: 360, child: HopperTextField(controller: _room)),
        const SizedBox(height: 16),
      ],
      if (_scratch && server.isNotEmpty) ...[
        Text(
            s.staffPinHash.isEmpty
                ? 'Make the staff PIN'
                : 'Staff PIN (already set, type a new one to change it)',
            style: body(14, c.muted, weight: FontWeight.w600)),
        const SizedBox(height: 6),
        Row(children: [
          SizedBox(width: 170, child: _pinField(_pin1, 'PIN')),
          const SizedBox(width: 10),
          SizedBox(width: 170, child: _pinField(_pin2, 'Again')),
          if (_pinProblem != null) ...[
            const SizedBox(width: 12),
            Expanded(
                child: Text(_pinProblem!,
                    style: body(14, c.danger, weight: FontWeight.w600))),
          ],
        ]),
        const SizedBox(height: 14),
        Text('Staff stats folder${_kind == _Kind.staff ? '' : ' (optional)'}',
            style: body(14, c.muted, weight: FontWeight.w600)),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: Text(
                s.statsFolder.isEmpty
                    ? 'Staff-only folder for stats and the shared setup'
                    : s.statsFolder,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: body(14, s.statsFolder.isEmpty ? c.muted : c.ink)),
          ),
          ChunkyButton(
              label: s.statsFolder.isEmpty ? 'Choose' : 'Change',
              height: 38,
              onPressed: _chooseStats),
        ]),
        const SizedBox(height: 16),
      ],
      Row(children: [
        TextButton(onPressed: () => _go(1), child: const Text('Back')),
        const Spacer(),
        if (blocker != null) Text(blocker, style: body(14, c.muted)),
        if (f != null && f.any && !_joined) ...[
          TextButton(
            onPressed: () => setState(() {
              _scratch = true;
              _joined = true;
            }),
            child: const Text('Set up from scratch'),
          ),
          const SizedBox(width: 10),
          ChunkyButton(
              label: 'Use their setup',
              kind: ButtonStyleKind.primary,
              height: 52,
              onPressed: _useTheirs),
        ] else
          ChunkyButton(
              label: 'Next',
              kind: ButtonStyleKind.primary,
              height: 52,
              onPressed: blocker == null ? _step2Next : null),
      ]),
    ]);
  }

  Widget _pinField(TextEditingController t, String hint) => TextField(
        controller: t,
        obscureText: true,
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(8)
        ],
        decoration:
            InputDecoration(hintText: hint, border: const OutlineInputBorder()),
      );

  Widget _check(HopperColors c) {
    Widget pill(_Pill k) {
      final (bg, fg, word) = switch (k) {
        _Pill.good => (c.successSoft, c.successInk, 'Good'),
        _Pill.slow => (c.accentSoft, c.accent, 'Slow'),
        _Pill.problem => (
            c.danger.withValues(alpha: 0.15),
            c.danger,
            'Problem'
          ),
        _Pill.checking => (c.lineSoft, c.soft, 'Checking…'),
        _Pill.info => (c.lineSoft, c.soft, 'Optional'),
      };
      return Container(
        width: 92,
        padding: const EdgeInsets.symmetric(vertical: 5),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: bg, borderRadius: rad(10)),
        child: Text(word, style: body(13, fg, weight: FontWeight.w700)),
      );
    }

    final serverBad = _checks
        .any((r) => r.name == 'Server folder' && r.pill == _Pill.problem);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _stepLabel(c, 3),
      const SizedBox(height: 6),
      Text('Checking everything', style: display(44, c.ink)),
      const SizedBox(height: 20),
      Container(
        decoration: BoxDecoration(
            color: c.panel, borderRadius: rad(14), border: c.border()),
        child: Column(children: [
          if (_checks.isEmpty)
            Padding(
              padding: const EdgeInsets.all(22),
              child: Row(children: [
                pill(_Pill.checking),
                const SizedBox(width: 14),
                Text('Testing the server, drives and card reader…',
                    style: body(15, c.soft))
              ]),
            ),
          for (var i = 0; i < _checks.length; i++) ...[
            if (i > 0) Divider(height: 1, color: c.lineSoft),
            Semantics(
              container: true,
              label:
                  '${_checks[i].name}: ${_checks[i].result}. ${_checks[i].fix}',
              child: ExcludeSemantics(
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  child: Row(children: [
                    pill(_checks[i].pill),
                    const SizedBox(width: 16),
                    SizedBox(
                        width: 150,
                        child: Text(_checks[i].name,
                            style: body(15, c.ink, weight: FontWeight.w700))),
                    SizedBox(
                        width: 110,
                        child: Text(_checks[i].result,
                            style: body(15, c.ink).copyWith(
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ]))),
                    Expanded(
                        child: Text(_checks[i].fix, style: body(14, c.soft))),
                    if (_checks[i].name == 'Backup drive')
                      TextButton(
                          onPressed: _chooseBackup,
                          child: Text(s.backupDestination.isEmpty
                              ? 'Choose'
                              : 'Change')),
                  ]),
                ),
              ),
            ),
          ],
        ]),
      ),
      const SizedBox(height: 12),
      Text(
          'Each problem says what to do in plain words. Nothing here stops you carrying on${serverBad ? ', but copies need the server folder to work' : ''}.',
          style: body(14, c.muted)),
      const SizedBox(height: 22),
      Row(children: [
        TextButton(onPressed: () => _go(2), child: const Text('Back')),
        const Spacer(),
        ChunkyButton(
            label: 'Check again',
            height: 52,
            onPressed: _checking ? null : _runChecks),
        const SizedBox(width: 10),
        ChunkyButton(
            label: 'Next',
            kind: ButtonStyleKind.primary,
            height: 52,
            onPressed: () => _go(4)),
      ]),
    ]);
  }

  Widget _ready(HopperColors c) {
    final others = _found?.computers.length ?? 0;
    final kind = switch (_kind) {
      _Kind.staff => 'Staff office',
      _Kind.apprentice => 'Apprenticeship PC',
      _ => 'Room PC'
    };
    final name = _kind == _Kind.staff ? 'This staff computer' : s.roomName;
    Widget line(String k, String v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(children: [
            SizedBox(
                width: 150,
                child:
                    Text(k, style: body(15, c.muted, weight: FontWeight.w600))),
            Expanded(
                child: Text(v,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: body(15, c.ink, weight: FontWeight.w600))),
          ]),
        );
    String two(int h) => '${h.toString().padLeft(2, '0')}:00';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Icon(Icons.check_circle,
          size: 48, color: c.success, semanticLabel: 'Done'),
      const SizedBox(height: 12),
      Text('$name is ready', style: display(48, c.ink)),
      const SizedBox(height: 6),
      Text(
          '$kind · ${_joined && others > 0 ? 'joined $others other Hopper computer${others == 1 ? '' : 's'}' : 'the first Hopper computer here'} · ${s.design == 'pro' ? 'Pro' : 'Classic'} look',
          style: body(17, c.soft)),
      const SizedBox(height: 22),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        decoration: BoxDecoration(
            color: c.panel, borderRadius: rad(14), border: c.border()),
        child: Column(children: [
          line('Copies go to',
              s.mainDestination.isEmpty ? 'Not set' : s.mainDestination),
          if (_kind != _Kind.staff)
            line(
                'Backup',
                s.backupDestination.isEmpty
                    ? 'None'
                    : p.basename(s.backupDestination)),
          line('Updates',
              'Overnight, ${two(s.updateStartHour)}–${two(s.updateEndHour)}'),
        ]),
      ),
      const SizedBox(height: 26),
      Row(children: [
        TextButton(onPressed: () => _go(3), child: const Text('Back')),
        const Spacer(),
        ChunkyButton(
          label: _kind == _Kind.staff
              ? 'Open the staff dashboard'
              : 'Open the room screen',
          kind: ButtonStyleKind.primary,
          height: 56,
          fontSize: 19,
          onPressed: _finish,
        ),
      ]),
    ]);
  }
}

class _Dots extends StatelessWidget {
  const _Dots({required this.on, required this.n});
  final int on, n;
  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return Semantics(
      label: 'Step ${on + 1} of $n',
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (var i = 0; i < n; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            margin: const EdgeInsets.symmetric(horizontal: 4),
            width: i == on ? 28 : 8,
            height: 8,
            decoration: BoxDecoration(
              color: i == on ? c.accent : (i < on ? c.soft : c.line),
              borderRadius: BorderRadius.circular(8),
            ),
          ),
      ]),
    );
  }
}
