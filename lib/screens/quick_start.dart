import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../app_scope.dart';
import '../app_state.dart';
import '../services/room.dart';
import '../services/settings.dart';
import '../services/system.dart';
import '../services/updater.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/ffmpeg_card.dart';
import '../widgets/motion.dart';

enum _Check { ok, warn, waiting }

class _CheckLine {
  _CheckLine(this.state, this.title, this.detail);
  final _Check state;
  final String title;
  final String detail;
}

enum _Step { welcome, room, folders, backup, presets, pin, updates, extras, test }

extension on _Step {
  String get title => switch (this) {
        _Step.welcome => 'Welcome',
        _Step.room => 'This room',
        _Step.folders => 'Server folders',
        _Step.backup => 'Backup drive',
        _Step.presets => 'Presets',
        _Step.pin => 'Staff PIN',
        _Step.updates => 'Updates',
        _Step.extras => 'Extras',
        _Step.test => 'Test offload',
      };
  String get sub => switch (this) {
        _Step.welcome => 'Room or staff computer',
        _Step.room => 'Name, courses + bookings',
        _Step.folders => 'Footage + staff stats',
        _Step.backup => 'Second copy of everything',
        _Step.presets => 'What students can choose',
        _Step.pin => 'Locks settings',
        _Step.updates => 'Automatic, ask, or off',
        _Step.extras => 'FFmpeg (optional)',
        _Step.test => 'Try it with any card',
      };
}

/// The guided first-time setup, with checks that update as you go.
class QuickStart extends StatefulWidget {
  const QuickStart({super.key});
  @override
  State<QuickStart> createState() => _QuickStartState();
}

class _QuickStartState extends State<QuickStart> {
  int _i = 0;
  AppState? _state;
  Timer? _recheck;

  final Map<String, List<_CheckLine>> _checks = {};
  bool _checking = false;

  late final TextEditingController _room;
  late final TextEditingController _courses;
  late final TextEditingController _bookings;
  final _pin1 = TextEditingController();
  final _pin2 = TextEditingController();

  Settings get s => _state!.settings;

  List<_Step> get _steps => s.deviceMode == 'staff'
      ? const [_Step.welcome, _Step.folders, _Step.updates]
      : _Step.values;

  _Step get _step => _steps[_i.clamp(0, _steps.length - 1)];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_state == null) {
      _state = AppScope.of(context);
      _room = TextEditingController(text: s.roomName);
      _courses = TextEditingController(text: s.courses.join(', '));
      _bookings = TextEditingController(text: s.bookings);
      _recheck = Timer.periodic(const Duration(seconds: 4), (_) => _runChecks());
      _runChecks();
    }
  }

  @override
  void dispose() {
    _recheck?.cancel();
    for (final c in [_room, _courses, _bookings, _pin1, _pin2]) {
      c.dispose();
    }
    super.dispose();
  }

  // ---------- Live checks ----------

  Future<List<_CheckLine>> _folderChecks(String path, {bool speed = false}) async {
    final out = <_CheckLine>[];
    if (path.isEmpty) return [_CheckLine(_Check.waiting, 'Choose a folder', 'Use Browse to pick it')];
    final d = Directory(path);
    if (!await d.exists()) return [_CheckLine(_Check.warn, 'Folder not found', 'Is the server connected? Check the path.')];
    final space = await SystemTools.diskSpace(path);
    out.add(_CheckLine(_Check.ok, 'Folder found', space == null ? path : '${formatBytes(space.$2)} free'));
    final test = File(p.join(path, '.hopper_setup_${DateTime.now().microsecondsSinceEpoch}'));
    try {
      if (speed) {
        final data = Uint8List(32 * 1024 * 1024);
        final sw = Stopwatch()..start();
        await test.writeAsBytes(data, flush: true);
        sw.stop();
        await test.delete();
        out.add(_CheckLine(_Check.ok, 'This computer can write there', 'test file made and removed'));
        final mbps = 32 / (sw.elapsedMilliseconds / 1000).clamp(0.001, 1e9);
        out.add(_CheckLine(mbps >= 40 ? _Check.ok : _Check.warn, mbps >= 40 ? 'Fast enough' : 'A bit slow',
            '${mbps.round()} MB/s${mbps >= 40 ? '' : '. Copies will take longer. Wired network is best.'}'));
      } else {
        await test.writeAsString('ok');
        await test.delete();
        out.add(_CheckLine(_Check.ok, 'This computer can write there', 'test file made and removed'));
      }
    } catch (e) {
      out.add(_CheckLine(_Check.warn, 'Can’t write there', 'Ask IT for read + write access for this computer'));
    }
    return out;
  }

  Future<void> _runChecks() async {
    if (_checking || !mounted || _state == null) return;
    _checking = true;
    try {
      switch (_step) {
        case _Step.folders:
          if (s.deviceMode != 'staff') {
            _checks['footage'] = await _folderChecks(s.mainDestination, speed: (_checks['footage'] ?? []).isEmpty);
          } else if (s.mainDestination.isNotEmpty) {
            _checks['footage'] = await _folderChecks(s.mainDestination);
          }
          final stats = await _folderChecks(s.statsFolder);
          if (s.statsFolder.isNotEmpty && stats.every((c) => c.state == _Check.ok)) {
            final rooms = await _state!.stats.readStatuses();
            stats.add(_CheckLine(_Check.ok, rooms.isEmpty ? 'Ready, no rooms reporting yet' : '${rooms.length} room${rooms.length == 1 ? '' : 's'} reporting',
                rooms.isEmpty ? 'Room computers appear once they’re set up' : rooms.map((r) => r.room).join(', ')));
          }
          _checks['stats'] = stats;
        case _Step.backup:
          _checks['backup'] = s.backupDestination.isEmpty
              ? [_CheckLine(_Check.waiting, 'No backup drive', 'Optional, but strongly recommended')]
              : await _folderChecks(s.backupDestination);
        case _Step.updates:
          break;
        default:
          break;
      }
    } finally {
      _checking = false;
    }
    if (mounted) setState(() {});
  }

  // ---------- Navigation ----------

  String? get _blocker {
    switch (_step) {
      case _Step.folders:
        if (s.deviceMode != 'staff' && s.mainDestination.isEmpty) return 'Choose the footage folder';
        if (s.deviceMode == 'staff' && s.statsFolder.isEmpty) return 'Choose the stats folder';
        final f = _checks['footage'] ?? [];
        if (s.deviceMode != 'staff' && f.any((c) => c.title == 'Can’t write there' || c.title == 'Folder not found')) {
          return 'Fix the footage folder first';
        }
        return null;
      case _Step.pin:
        return s.staffPinHash.isEmpty ? 'Set a PIN to carry on' : null;
      default:
        return null;
    }
  }

  void _saveRoom() {
    s.update((x) {
      x.roomName = _room.text.trim().isEmpty ? 'Media Room' : _room.text.trim();
      x.courses = _courses.text.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
      x.bookings = _bookings.text;
    });
  }

  void _next() {
    if (_step == _Step.room) _saveRoom();
    if (_i >= _steps.length - 1) {
      s.update((x) => x.setupDone = true);
      return;
    }
    setState(() => _i++);
    _runChecks();
  }

  void _back() {
    if (_step == _Step.room) _saveRoom();
    if (_i > 0) setState(() => _i--);
    _runChecks();
  }

  Future<void> _pick(void Function(String) save) async {
    final path = await getDirectoryPath(confirmButtonText: 'Use this folder');
    if (path == null) return;
    save(path);
    _checks.remove('footage');
    await _runChecks();
  }

  // ---------- UI ----------

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final d = HopperColors.dark;
    final steps = _steps;
    final last = _i >= steps.length - 1;
    final blocker = _blocker;

    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        width: 280,
        color: d.bg,
        padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const LogoMark(),
            const SizedBox(width: 10),
            Text('Quick start', style: display(22, d.ink)),
          ]),
          const SizedBox(height: 22),
          for (var k = 0; k < steps.length; k++) ...[
            _RailItem(step: steps[k], index: k, current: _i, onTap: k < _i ? () => setState(() => _i = k) : null),
            const SizedBox(height: 6),
          ],
          const Spacer(),
          Text('About 10 minutes. You can stop and come back, it remembers where you got to.', style: body(12, d.muted, height: 1.5)),
          const SizedBox(height: 10),
          TextButton(
            onPressed: () => s.update((x) => x.setupDone = true),
            child: Text('Skip setup for now', style: body(13, d.soft, weight: FontWeight.w600)),
          ),
        ]),
      ),
      Expanded(
        child: Column(children: [
          LinearProgressIndicator(value: (_i + 1) / steps.length, minHeight: 6, color: c.accent, backgroundColor: c.line),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(40, 32, 40, 26),
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    MonoLabel('Step ${_i + 1} of ${steps.length}'),
                    const SizedBox(height: 6),
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: Motion.d(context, 320),
                        transitionBuilder: Motion.screenTransition,
                        layoutBuilder: (current, previous) => Stack(alignment: Alignment.topLeft, children: [...previous, if (current != null) current]),
                        child: SingleChildScrollView(key: ValueKey(_step), child: _content(state, c)),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(children: [
                      if (_i > 0) ChunkyButton(label: 'Back', height: 52, onPressed: _back),
                      const Spacer(),
                      if (blocker != null) ...[
                        Text(blocker, style: body(13, c.muted)),
                        const SizedBox(width: 14),
                      ],
                      ChunkyButton(
                        label: last ? 'Finish' : 'Next: ${steps[_i + 1].title.toLowerCase()}',
                        icon: last ? Icons.check : Icons.arrow_forward,
                        trailingIcon: true,
                        kind: ButtonStyleKind.primary,
                        height: 56,
                        fontSize: 20,
                        onPressed: blocker == null ? _next : null,
                      ),
                    ]),
                  ]),
                ),
                const SizedBox(width: 32),
                SizedBox(width: 360, child: _side(state, c)),
              ]),
            ),
          ),
        ]),
      ),
    ]);
  }

  Widget _h(String title, String sub, HopperColors c) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: display(38, c.ink)),
        const SizedBox(height: 8),
        Text(sub, style: body(16, c.soft, height: 1.45)),
        const SizedBox(height: 22),
      ]);

  Widget _folderField(String label, String path, VoidCallback onBrowse, HopperColors c, {VoidCallback? onClear}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: body(14, c.muted, weight: FontWeight.w600)),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(
              child: Container(
                height: 50,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.centerLeft,
                decoration: BoxDecoration(color: c.panel, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.ink, width: 2)),
                child: Text(path.isEmpty ? 'Not chosen yet' : path, overflow: TextOverflow.ellipsis, style: mono(14, path.isEmpty ? c.muted : c.ink)),
              ),
            ),
            const SizedBox(width: 10),
            ChunkyButton(label: 'Browse…', height: 50, onPressed: onBrowse),
            if (onClear != null && path.isNotEmpty) ...[
              const SizedBox(width: 8),
              ChunkyButton(label: 'Remove', height: 50, kind: ButtonStyleKind.quiet, onPressed: onClear),
            ],
          ]),
        ]),
      );

  Widget _checkBox(String title, List<_CheckLine>? lines, HopperColors c) {
    final items = lines ?? [_CheckLine(_Check.waiting, 'Checking…', '')];
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 6),
      decoration: BoxDecoration(color: c.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.ink, width: 2)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        MonoLabel(title),
        const SizedBox(height: 4),
        for (final l in items)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 9),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: c.lineSoft))),
            child: Row(children: [
              Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: switch (l.state) { _Check.ok => c.success, _Check.warn => const Color(0xFFFFC94D), _Check.waiting => c.line },
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(switch (l.state) { _Check.ok => '✓', _Check.warn => '!', _Check.waiting => '·' },
                    style: body(13, l.state == _Check.ok ? c.panel : const Color(0xFF16130F), weight: FontWeight.w700)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: l.title, style: body(15, c.ink, weight: FontWeight.w600)),
                  if (l.detail.isNotEmpty) TextSpan(text: '  ${l.detail}', style: body(14, c.muted)),
                ])),
              ),
            ]),
          ),
      ]),
    );
  }

  Widget _content(AppState state, HopperColors c) {
    switch (_step) {
      case _Step.welcome:
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _h('What’s this computer for?', 'One Hopper app, set up differently on each computer. You can change it later in Settings. Each step checks itself as you go.', c),
          Segmented<String>(
            options: const [('ingest', 'Ingest station'), ('edit', 'Edit station'), ('staff', 'Staff computer')],
            value: s.deviceMode == 'staff' ? 'staff' : (s.roomType == 'edit' ? 'edit' : 'ingest'),
            onChanged: (v) => setState(() => s.update((x) {
                  x.deviceMode = v == 'staff' ? 'staff' : 'room';
                  if (v != 'staff') x.roomType = v;
                })),
            pill: false,
            height: 48,
            expand: true,
          ),
          const SizedBox(height: 16),
          Text(
            s.deviceMode == 'staff'
                ? 'Staff computer: live rooms, today’s offloads, the footage browser and the trial report, from any office. Students never use it.'
                : s.roomType == 'edit'
                    ? 'Edit station: no card copying. Students find their footage with their code and take it to this computer or their own drive to edit, ready for Premiere or Resolve.'
                    : 'Ingest station: students put cards in and Hopper copies them to the server and checks every file. Find my footage and Take it home are here too. No names, no logins.',
            style: body(15, c.soft, height: 1.5),
          ),
        ]);
      case _Step.room:
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _h('About this room', 'Shown at the top of the room screen and on the staff dashboard.', c),
          HopperTextField(controller: _room, label: 'Room name', hint: 'e.g. Media Room M2.14'),
          const SizedBox(height: 14),
          HopperTextField(controller: _courses, label: 'Courses students can pick (comma separated, optional)'),
          const SizedBox(height: 14),
          Text('Bookings, one per line (optional). Used for “Room free until 15:00”.', style: body(14, c.muted, weight: FontWeight.w600)),
          const SizedBox(height: 6),
          TextField(
            controller: _bookings,
            minLines: 4,
            maxLines: 8,
            style: mono(14, c.ink),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              filled: true,
              fillColor: c.panel,
              hintText: 'Mon 15:00-17:00 L3 Media Y1\nWed 09:00-12:00 Creative Media L2',
              hintStyle: mono(14, c.muted),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c.ink, width: 2)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c.ink, width: 2)),
            ),
          ),
          const SizedBox(height: 8),
          Text('Right now the room screen would say: “${roomAvailability(_bookings.text, DateTime.now()).$2}”', style: body(13, c.muted)),
        ]);
      case _Step.folders:
        final staff = s.deviceMode == 'staff';
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _h(staff ? 'Where are the stats?' : 'Where should footage go?',
              staff
                  ? 'Pick the same staff-only stats folder the room computers use. Add the footage folder too if you want to use the footage browser.'
                  : 'Pick the folder on the college server for footage, and a staff-only folder for stats.',
              c),
          _folderField(staff ? 'Footage folder (optional, for the browser)' : 'Footage folder', s.mainDestination,
              () => _pick((p) => s.update((x) => x.mainDestination = p)), c),
          if (!staff || s.mainDestination.isNotEmpty) _checkBox('Footage folder checks', _checks['footage'], c),
          _folderField('Staff stats folder${staff ? '' : ' (recommended)'}', s.statsFolder, () => _pick((p) => s.update((x) => x.statsFolder = p)), c,
              onClear: () => setState(() => s.update((x) => x.statsFolder = ''))),
          _checkBox('Stats folder checks', _checks['stats'], c),
        ]);
      case _Step.backup:
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _h('A second copy', 'Hopper can copy to a backup drive at the same time, e.g. an external SSD or a second server share. Optional, but it means one broken drive can’t lose anyone’s work.', c),
          _folderField('Backup folder', s.backupDestination, () => _pick((p) => s.update((x) => x.backupDestination = p)), c,
              onClear: () {
                s.update((x) => x.backupDestination = '');
                _runChecks();
              }),
          _checkBox('Backup checks', _checks['backup'], c),
          ToggleRow(
            label: 'Check every file after copying',
            hint: 'needed for “safe to format”',
            value: s.verify,
            onChanged: (v) => setState(() => s.update((x) => x.verify = v)),
          ),
        ]);
      case _Step.presets:
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _h('What can students choose?', 'Each one saves into its own folder. Normal footage is always a good default.', c),
          for (final pr in Preset.values)
            ToggleRow(
              label: pr.label,
              hint: pr.description,
              value: s.presets.contains(pr.label),
              onChanged: (v) => setState(() => s.update((x) {
                    final list = [...x.presets]..remove(pr.label);
                    if (v) list.add(pr.label);
                    x.presets = list.isEmpty ? ['Normal footage'] : list;
                  })),
            ),
        ]);
      case _Step.pin:
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _h('Staff PIN', 'Needed for Settings, the Pro screen and the dashboard on the room computer, so students can’t change anything.', c),
          if (s.staffPinHash.isNotEmpty) ...[
            _checkBox('PIN', [_CheckLine(_Check.ok, 'PIN is set', 'You can change it below')], c),
          ],
          Row(children: [
            Expanded(child: _pinField(_pin1, 'New PIN (4–8 numbers)', c)),
            const SizedBox(width: 12),
            Expanded(child: _pinField(_pin2, 'Type it again', c)),
          ]),
          const SizedBox(height: 14),
          Align(
            alignment: Alignment.centerLeft,
            child: ChunkyButton(
              label: 'Save PIN',
              kind: ButtonStyleKind.dark,
              height: 48,
              onPressed: () {
                final a = _pin1.text, b = _pin2.text;
                String? err;
                if (a.length < 4) err = 'The PIN needs at least 4 numbers';
                if (a != b) err = 'The two PINs don’t match';
                if (err != null) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
                  return;
                }
                s.update((x) => x.staffPinHash = Settings.hashPin(a));
                _pin1.clear();
                _pin2.clear();
                setState(() {});
              },
            ),
          ),
        ]);
      case _Step.updates:
        final opts = [
          ('auto', 'Automatic', 'Installs new versions by itself overnight while nobody’s using it, then reopens.', true),
          ('ask', 'Ask staff first', 'Downloads the update, but waits until a member of staff presses Install.', false),
          ('off', 'Off', 'Never checks by itself. Staff update by hand from Settings.', false),
        ];
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _h('How should updates happen?', 'Updates never interrupt a copy. You can change this any time in Settings.', c),
          for (final (id, title, text, rec) in opts)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Material(
                color: c.panel,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: s.updateMode == id ? c.ink : c.line, width: 2),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => setState(() => s.update((x) => x.updateMode = id)),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(children: [
                      Icon(s.updateMode == id ? Icons.radio_button_checked : Icons.radio_button_off, color: s.updateMode == id ? c.accent : c.ink),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            Text(title, style: display(20, c.ink)),
                            if (rec) ...[
                              const SizedBox(width: 10),
                              Tag('RECOMMENDED', bg: c.successSoft, fg: c.successInk),
                            ],
                          ]),
                          const SizedBox(height: 3),
                          Text(text, style: body(14, c.soft, height: 1.4)),
                        ]),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          if (s.updateMode == 'auto')
            Row(children: [
              Expanded(child: Text('Install between', style: body(15, c.ink, weight: FontWeight.w600))),
              _Hour(value: s.updateStartHour, onChanged: (h) => setState(() => s.update((x) => x.updateStartHour = h))),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Text('and', style: body(14, c.muted))),
              _Hour(value: s.updateEndHour, onChanged: (h) => setState(() => s.update((x) => x.updateEndHour = h))),
            ]),
          ToggleRow(
            label: 'Undo a bad update',
            hint: 'goes back if the new version won’t open',
            value: s.undoBadUpdate,
            onChanged: (v) => setState(() => s.update((x) => x.undoBadUpdate = v)),
          ),
          ToggleRow(
            label: 'Beta versions',
            hint: 'try new features early',
            value: s.betaUpdates,
            onChanged: (v) => setState(() => s.update((x) => x.betaUpdates = v)),
          ),
          ToggleRow(
            label: 'Show “what’s new”',
            hint: 'small note on the room screen',
            value: s.showWhatsNew,
            onChanged: (v) => setState(() => s.update((x) => x.showWhatsNew = v)),
          ),
        ]);
      case _Step.extras:
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _h('Extras (optional)', 'FFmpeg lets Hopper show video thumbnails and clip details, check sound for clipping and silent clips, and make proxies. You can skip this and add it later in Settings.', c),
          FfmpegCard(installer: state.ffmpeg),
        ]);
      case _Step.test:
        final cards = state.cards;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _h('Try it with any card', 'Put any camera card in. When it shows up here with its files, everything works. You don’t need to copy anything.', c),
          if (cards.isEmpty)
            Container(
              height: 160,
              alignment: Alignment.center,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: c.line, width: 2)),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.sd_card_outlined, size: 40, color: c.muted),
                const SizedBox(height: 8),
                Text('Waiting for a card…', style: body(16, c.muted, weight: FontWeight.w600)),
              ]),
            )
          else
            _checkBox(
              'Cards found',
              [
                for (final card in cards)
                  _CheckLine(card.scanning ? _Check.waiting : card.files.isEmpty ? _Check.warn : _Check.ok, '${card.cameraName} (${card.volumeName})',
                      card.scanning ? 'reading…' : '${card.files.length} files · ${formatBytes(card.mediaBytes)}'),
              ],
              c,
            ),
          const SizedBox(height: 8),
          Text('Press Finish to open the room screen.', style: body(14, c.muted)),
        ]);
    }
  }

  Widget _pinField(TextEditingController ctl, String label, HopperColors c) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: body(14, c.muted, weight: FontWeight.w600)),
        const SizedBox(height: 6),
        TextField(
          controller: ctl,
          obscureText: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(8)],
          style: display(24, c.ink),
          decoration: InputDecoration(
            filled: true,
            fillColor: c.panel,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c.ink, width: 2)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c.ink, width: 2)),
          ),
        ),
      ]);

  /// Right-hand panel: what to do now, or a live status.
  Widget _side(AppState state, HopperColors c) {
    String? title;
    String? text;
    String? message;
    switch (_step) {
      case _Step.folders:
        final stats = _checks['stats'] ?? [];
        final footage = _checks['footage'] ?? [];
        if (footage.any((l) => l.title == 'Can’t write there')) {
          title = 'This computer can’t save footage there';
          text = 'Send this to IT, then come back. The ticks update by themselves.';
          message = 'Hi IT, please give the media room computer read + write access to\n${s.mainDestination}\nfor the Hopper offload trial. Thanks!';
        } else if (s.statsFolder.isNotEmpty || stats.isNotEmpty) {
          title = 'Make the stats folder staff-only';
          text = 'Hopper can’t see who else can open a folder, so please ask IT to lock it down. Students shouldn’t be able to open it.';
          message = 'Hi IT, please make\n${s.statsFolder.isEmpty ? '<stats folder>' : s.statsFolder}\nread + write for Media staff and the media room computer(s), with no student access. It’s for the Hopper trial. Thanks!';
        }
      case _Step.updates:
        final u = state.updater;
        return _panel(c, 'LIVE CHECK', 'Hopper $appVersion', [
          u.enabled ? '✓ Built by GitHub, so updates work' : '! Updates only work in builds made by GitHub Actions',
          switch (u.stage) {
            UpdateStage.upToDate => '✓ This is the newest version',
            UpdateStage.available => '! Version ${u.available!.version} is available',
            UpdateStage.failed => '! Couldn’t reach GitHub. Is this computer online?',
            UpdateStage.checking => '… Checking now',
            _ => '· Not checked yet',
          },
          '· Leave the computer on overnight for automatic updates',
        ], action: ('Check now', state.checkForUpdatesNow));
      default:
        break;
    }
    if (title != null) {
      return Container(
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: c.panel,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: c.ink, width: 2),
          boxShadow: [BoxShadow(color: c.accent, offset: const Offset(5, 5))],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Container(width: 10, height: 10, decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle)),
            const SizedBox(width: 10),
            Text('DO THIS NOW', style: mono(12, c.ink, weight: FontWeight.w700, letterSpacing: 1)),
          ]),
          const SizedBox(height: 12),
          Text(title, style: display(22, c.ink, height: 1.2)),
          const SizedBox(height: 8),
          Text(text!, style: body(14, c.soft, height: 1.5)),
          if (message != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(10)),
              child: SelectableText(message, style: mono(12, c.ink)),
            ),
            const SizedBox(height: 12),
            ChunkyButton(
              label: 'Copy message',
              kind: ButtonStyleKind.dark,
              height: 46,
              expand: true,
              onPressed: () {
                Clipboard.setData(ClipboardData(text: message!));
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied. Paste it into an email or ticket to IT.')));
              },
            ),
          ],
          const SizedBox(height: 14),
          Text('Hopper only reads folders. It never changes permissions itself.', style: body(13, c.muted, height: 1.4)),
        ]),
      );
    }
    return _panel(c, 'WHY THIS STEP', _step.title, [
      switch (_step) {
        _Step.welcome => 'Room screens are for students. Staff mode is for your office or your manager’s.',
        _Step.room => 'Bookings are optional. Without them the room screen just says “Room free”.',
        _Step.backup => 'Every file is written to both places at once, then checked on both.',
        _Step.presets => 'Turn off anything your students don’t film, to keep the screen simple.',
        _Step.pin => 'Without a PIN anyone could open Settings from the room screen.',
        _Step.test => 'Hopper never changes or wipes a card during this test.',
        _Step.extras => 'FFmpeg is free and open source. It downloads in a minute or two on the college network.',
        _ => '',
      },
    ]);
  }

  Widget _panel(HopperColors c, String label, String title, List<String> lines, {(String, Future<void> Function())? action}) {
    final d = HopperColors.dark;
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(color: d.bg, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text(label, style: mono(12, d.muted, weight: FontWeight.w700, letterSpacing: 1)),
        const SizedBox(height: 10),
        Text(title, style: display(22, d.ink)),
        const SizedBox(height: 10),
        for (final l in lines)
          Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(l, style: body(14, d.soft, height: 1.45))),
        if (action != null) ...[
          const SizedBox(height: 6),
          OutlinedButton(
            onPressed: () => action.$2(),
            style: OutlinedButton.styleFrom(foregroundColor: d.ink, side: BorderSide(color: d.ink, width: 2)),
            child: Text(action.$1),
          ),
        ],
      ]),
    );
  }
}

class _RailItem extends StatelessWidget {
  const _RailItem({required this.step, required this.index, required this.current, this.onTap});
  final _Step step;
  final int index;
  final int current;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final d = HopperColors.dark;
    final done = index < current;
    final now = index == current;
    return Opacity(
      opacity: index > current ? 0.7 : 1,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: now ? d.lineSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: now ? d.accent : Colors.transparent, width: 2),
          ),
          child: Row(children: [
            Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: done ? d.success : (now ? d.accent : Colors.transparent),
                shape: BoxShape.circle,
                border: done || now ? null : Border.all(color: d.line, width: 2),
              ),
              child: Text(done ? '✓' : '${index + 1}', style: body(13, done || now ? d.bg : d.soft, weight: FontWeight.w700)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(step.title, style: body(15, d.ink, weight: FontWeight.w600)),
                Text(step.sub, style: body(12, now ? d.accent : d.muted)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Hour extends StatelessWidget {
  const _Hour({required this.value, required this.onChanged});
  final int value;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return Container(
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(color: c.panel, borderRadius: BorderRadius.circular(9), border: Border.all(color: c.ink, width: 2)),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          value: value.clamp(0, 23),
          dropdownColor: c.panel,
          style: mono(14, c.ink),
          items: [for (var h = 0; h < 24; h++) DropdownMenuItem(value: h, child: Text('${twoDigits(h)}:00'))],
          onChanged: (h) {
            if (h != null) onChanged(h);
          },
        ),
      ),
    );
  }
}
