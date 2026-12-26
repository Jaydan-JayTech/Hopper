import '../app_scope.dart';
import 'bookings_dialog.dart';
import 'clear_out_screens.dart';
import '../services/clear_out.dart';
import '../services/shared_setup.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../services/ffmpeg_installer.dart';
import '../services/keep_open.dart';
import '../services/room.dart';
import '../services/settings.dart';
import '../services/stats_store.dart';
import '../services/system.dart';
import '../services/updater.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/ffmpeg_card.dart';
import '../widgets/motion.dart';
import 'staff_pin.dart';
import 'update_dialog.dart';

class SettingsDialog extends StatefulWidget {
  const SettingsDialog({super.key, required this.settings, this.updater, this.ffmpeg});
  final Settings settings;
  final Updater? updater;
  final FfmpegInstaller? ffmpeg;
  @override
  State<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<SettingsDialog> {
  Settings get s => widget.settings;

  late final Map<String, TextEditingController> _text = {
    'media': TextEditingController(text: s.mediaFolder),
    'video': TextEditingController(text: s.videoFolder),
    'photos': TextEditingController(text: s.photosFolder),
    'audio': TextEditingController(text: s.audioFolder),
    'raw': TextEditingController(text: s.rawFolder),
    'jpeg': TextEditingController(text: s.jpegFolder),
    'template': TextEditingController(text: s.newProjectFolders.join(', ')),
    'date': TextEditingController(text: s.dateFormat),
    'room': TextEditingController(text: s.roomName),
    'bookings': TextEditingController(text: s.bookings),
    'courses': TextEditingController(text: s.courses.join(', ')),
    'projects': TextEditingController(text: s.projects.join('\n')),
  };
  String? _statsCheck;

  @override
  void dispose() {
    for (final c in _text.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _saveText() {
    String v(String k, String fallback) => _text[k]!.text.trim().isEmpty ? fallback : _text[k]!.text.trim();
    s.update((x) {
      x.mediaFolder = v('media', '03. Media');
      x.videoFolder = v('video', '01. Video');
      x.photosFolder = v('photos', '02. Photos');
      x.audioFolder = v('audio', '03. Audio');
      x.rawFolder = v('raw', 'RAW');
      x.jpegFolder = v('jpeg', 'JPEG');
      x.newProjectFolders =
          _text['template']!.text.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
      x.dateFormat = v('date', 'DD-MM-YYYY');
      x.roomName = v('room', 'Media Room');
      x.bookings = _text['bookings']!.text;
      x.courses = _text['courses']!.text.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
      x.projects = _text['projects']!.text.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    });
  }

  String _page = 'computer';

  static const _pages = [
    ('computer', Icons.computer_outlined, 'This computer', 'What this computer is for and what it’s called.'),
    ('footage', Icons.folder_outlined, 'Footage & folders', 'Where shoots go and how they’re laid out.'),
    ('room', Icons.school_outlined, 'Room screen', 'What students see and can do.'),
    ('staff', Icons.lock_outline, 'Staff & security', 'PIN, stats and what Hopper remembers.'),
    ('look', Icons.palette_outlined, 'Look & sound', 'How Hopper looks and sounds.'),
    ('updates', Icons.system_update_alt, 'Updates', 'How Hopper keeps itself up to date.'),
    ('about', Icons.info_outline, 'About & help', 'Version and FFmpeg.'),
  ];

  void _close() {
    _saveText();
    // Settings are staff-only (behind the PIN), so share them for other
    // Hopper computers to copy when they join.
    if (s.setupDone) SharedSetup.publish(s);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final size = MediaQuery.sizeOf(context);
    final page = _pages.firstWhere((p) => p.$1 == _page);
    const d = HopperColors.dark;
    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(borderRadius: rad(24), side: c.side(c.pro ? 2 : 3)),
      clipBehavior: Clip.antiAlias,
      backgroundColor: c.bg,
      child: SizedBox(
        width: size.width.clamp(720.0, 1180.0),
        height: size.height.clamp(560.0, 800.0) - 48,
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // ---------- sidebar ----------
          Container(
            width: 250,
            color: d.bg,
            padding: const EdgeInsets.fromLTRB(14, 22, 14, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 18),
                child: Row(children: [
                  const LogoMark(),
                  const SizedBox(width: 10),
                  Text('Settings', style: display(24, d.ink)),
                ]),
              ),
              for (final (id, icon, label, _) in _pages)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Material(
                    color: _page == id ? d.accent : Colors.transparent,
                    borderRadius: rad(12),
                    child: InkWell(
                      borderRadius: rad(12),
                      onTap: () {
                        _saveText();
                        setState(() => _page = id);
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                        child: Row(children: [
                          Icon(icon, size: 20, color: _page == id ? d.onAccent : d.ink),
                          const SizedBox(width: 12),
                          Expanded(child: Text(label, style: body(15, _page == id ? d.onAccent : d.ink, weight: FontWeight.w600))),
                        ]),
                      ),
                    ),
                  ),
                ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: const Color(0xFF26221C), borderRadius: rad(12)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('THIS COMPUTER', style: mono(11, d.accent, weight: FontWeight.w700, letterSpacing: 1)),
                  const SizedBox(height: 4),
                  Text('${_typeLabel()} · ${s.roomName}', style: body(12, d.soft, height: 1.4)),
                  Text('Hopper $appVersion', style: body(12, d.soft, height: 1.4)),
                ]),
              ),
            ]),
          ),
          // ---------- page ----------
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(
                padding: const EdgeInsets.fromLTRB(30, 24, 24, 14),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line, width: 2))),
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(page.$3, style: display(32, c.ink)),
                      const SizedBox(height: 2),
                      Text(page.$4, style: body(14, c.soft)),
                    ]),
                  ),
                  ChunkyButton(label: 'Done', kind: ButtonStyleKind.primary, height: 46, onPressed: _close),
                ]),
              ),
              Expanded(
                child: ListenableBuilder(
                  listenable: s,
                  builder: (context, _) => SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(30, 20, 30, 28),
                    child: AnimatedSwitcher(
                      duration: Motion.d(context, 200),
                      child: KeyedSubtree(
                        key: ValueKey(_page),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _pageContent(c)),
                      ),
                    ),
                  ),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  String _typeLabel() => switch (s.deviceMode) {
        'staff' => 'Staff computer',
        'room' => s.roomType == 'edit' ? 'Edit station' : 'Ingest station',
        _ => 'Just me',
      };

  // ---------- building blocks ----------

  /// One setting: title + explanation on the left, the control on the right.
  Widget _item(HopperColors c, String title, String sub, Widget? control) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
          decoration: BoxDecoration(color: c.panel, borderRadius: rad(14), border: Border.all(color: c.lineSoft, width: 2)),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: body(15, c.ink, weight: FontWeight.w700)),
                if (sub.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(sub, style: body(13, c.soft, height: 1.35)),
                ],
              ]),
            ),
            if (control != null) ...[const SizedBox(width: 14), control],
          ]),
        ),
      );

  /// A setting whose control is wide (folder, text box, choice): control underneath.
  Widget _block(HopperColors c, String title, String sub, Widget control) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
          decoration: BoxDecoration(color: c.panel, borderRadius: rad(14), border: Border.all(color: c.lineSoft, width: 2)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: body(15, c.ink, weight: FontWeight.w700)),
            if (sub.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(sub, style: body(13, c.soft, height: 1.35)),
            ],
            const SizedBox(height: 10),
            control,
          ]),
        ),
      );

  Widget _switch(bool value, ValueChanged<bool> onChanged) => Switch(value: value, onChanged: onChanged);

  Widget _heading(HopperColors c, String t) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 10),
        child: MonoLabel(t),
      );

  InputDecoration _boxDecoration(HopperColors c, String hint) => InputDecoration(
        filled: true,
        fillColor: c.bg,
        hintText: hint,
        border: OutlineInputBorder(borderRadius: rad(10), borderSide: c.side(2)),
        enabledBorder: OutlineInputBorder(borderRadius: rad(10), borderSide: c.side(2)),
      );

  // ---------- pages ----------

  List<Widget> _pageContent(HopperColors c) {
    switch (_page) {
      case 'computer':
        return [
          _block(
            c,
            'Computer type',
            switch (_typeLabel()) {
              'Ingest station' => 'Cards in, copied to the server and checked. Find my footage and Take it home too.',
              'Edit station' => 'No card copying. Students find their footage and take it to this computer or their drive.',
              'Staff computer' => 'Live rooms, footage browser and the trial report, from any office.',
              _ => 'Hopper for one person, without the room screens.',
            },
            Segmented<String>(
              options: const [('ingest', 'Ingest station'), ('edit', 'Edit station'), ('staff', 'Staff'), ('classic', 'Just me')],
              value: s.deviceMode.isEmpty || s.deviceMode == 'classic'
                  ? 'classic'
                  : s.deviceMode == 'staff'
                      ? 'staff'
                      : (s.roomType == 'edit' ? 'edit' : 'ingest'),
              onChanged: (v) => s.update((x) {
                x.deviceMode = switch (v) { 'staff' => 'staff', 'classic' => 'classic', _ => 'room' };
                if (v == 'ingest' || v == 'edit') x.roomType = v;
              }),
              pill: false,
              height: 42,
              expand: true,
            ),
          ),
          _block(c, 'Room name', 'Shown at the top of the screen and on the staff dashboard.',
              HopperTextField(controller: _text['room']!)),
          if (s.deviceMode == 'room') ...[
            _item(c, 'Apprenticeship computer', 'For the apprenticeship team. Skips the big shoot code screen; the code is still saved with the footage.',
                _switch(s.apprenticePc, (v) => s.update((x) => x.apprenticePc = v))),
            _heading(c, 'Keep Hopper open'),
            _item(c, 'Closing Hopper needs the staff PIN', '✕, Cmd+Q and Alt+F4 ask for the PIN first.',
                _switch(s.keepOpen, (v) => s.update((x) => x.keepOpen = v))),
            _item(c, 'Start Hopper at login', 'From the next time someone logs in.', _switch(s.startAtLogin, (v) {
              s.update((x) => x.startAtLogin = v);
              KeepOpen.apply(s);
            })),
            _item(c, 'Reopen Hopper if it’s force quit', 'Comes back within a few seconds. Staff closing it with the PIN stays closed.',
                _switch(s.reopenIfClosed, (v) {
              s.update((x) => x.reopenIfClosed = v);
              KeepOpen.apply(s);
            })),
          ],
          _heading(c, 'Setup'),
          _item(
            c,
            'Run the quick start again',
            'Walks through the setup from the beginning, with live checks.',
            ChunkyButton(
              label: 'Start',
              icon: Icons.restart_alt,
              height: 40,
              onPressed: () {
                _saveText();
                s.update((x) => x.setupDone = false);
                Navigator.pop(context);
              },
            ),
          ),
        ];
      case 'footage':
        final classic = s.deviceMode != 'room' && s.deviceMode != 'staff';
        return [
          _block(c, 'Footage folder', 'Where shoots are saved, usually on the college server.',
              _FolderRow(label: '', path: s.mainDestination, onPick: (p) => s.update((x) => x.mainDestination = p))),
          _block(
            c,
            'Backup folder',
            'Optional second copy. Every file is checked on both.',
            _FolderRow(
              label: '',
              path: s.backupDestination,
              onPick: (p) => s.update((x) => x.backupDestination = p),
              onClear: () => s.update((x) => x.backupDestination = ''),
            ),
          ),
          if (s.deviceMode == 'room')
            _block(
              c,
              'If the server is down',
              'Optional. A folder on this computer (or a drive plugged into it) where students can keep a copy for now. '
                  'Hopper moves it to the footage folder and checks it again when the server is back. Leave empty to tell students to get staff instead.',
              _FolderRow(
                label: '',
                path: s.holdingFolder,
                onPick: (p) => s.update((x) => x.holdingFolder = p),
                onClear: () => s.update((x) => x.holdingFolder = ''),
              ),
            ),
          if (!classic) ...[
            _block(
              c,
              'Layout for course shoots',
              layoutDescriptions[s.courseLayout] ?? '',
              Segmented<String>(
                options: const [('simple', 'Simple'), ('organised', 'Sorted by type'), ('editor', 'Editor-ready')],
                value: s.courseLayout == 'days' ? 'simple' : s.courseLayout,
                onChanged: (v) => s.update((x) => x.courseLayout = v),
                pill: false,
                height: 40,
                expand: true,
              ),
            ),
            _block(c, 'Courses students can pick', 'Separate them with commas.',
                HopperTextField(controller: _text['courses']!, hint: 'L3 Media Y1, L3 Media Y2')),
            _block(
              c,
              'Apprenticeship projects',
              'One per line. Delete a line to archive it. Each project picks its own layout on the room screen.',
              TextField(controller: _text['projects'], minLines: 2, maxLines: 6, style: body(14, c.ink), decoration: _boxDecoration(c, 'BCT Showreel 2027')),
            ),
          ],
          if (classic) ...[
            _heading(c, 'Folders inside a project (Just me)'),
            Row(children: [
              Expanded(child: HopperTextField(controller: _text['media']!, label: 'Media folder')),
              const SizedBox(width: 10),
              Expanded(child: HopperTextField(controller: _text['video']!, label: 'Video')),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: HopperTextField(controller: _text['photos']!, label: 'Photos')),
              const SizedBox(width: 10),
              Expanded(child: HopperTextField(controller: _text['audio']!, label: 'Audio')),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: HopperTextField(controller: _text['raw']!, label: 'RAW photos (inside Photos)')),
              const SizedBox(width: 10),
              Expanded(child: HopperTextField(controller: _text['jpeg']!, label: 'JPEG photos (inside Photos)')),
            ]),
            const SizedBox(height: 10),
            _item(c, 'A folder per camera', 'e.g. Video/Canon R6 II', _switch(s.splitByCamera, (v) => s.update((x) => x.splitByCamera = v))),
            _item(c, 'A folder per shoot day', 'Day 1, Day 2…', _switch(s.splitByDay, (v) => s.update((x) => x.splitByDay = v))),
            _block(c, 'Folders made in every new project', 'Separate them with commas.', HopperTextField(controller: _text['template']!)),
            _item(
              c,
              'Start names with the date',
              'Today looks like: ${formatDate(DateTime.now(), _text['date']!.text.isEmpty ? 'DD-MM-YYYY' : _text['date']!.text)}',
              _switch(s.datePrefix, (v) => s.update((x) => x.datePrefix = v)),
            ),
            _block(c, 'Date format', '', HopperTextField(controller: _text['date']!)),
          ],
        ];
      case 'room':
        return [
          _heading(c, 'ON AIR'),
          _item(c, 'Show the Go on air button', 'For rooms where people record, like the podcast room. Hopper Board turns the door and corridor screens red.',
              _switch(s.onAirButton, (v) => s.update((x) => x.onAirButton = v))),
          if (s.onAirButton) ...[
            _item(c, 'Turn off after 2 hours', 'In case someone forgets to press Stop.', _switch(s.onAirAutoOff, (v) => s.update((x) => x.onAirAutoOff = v))),
            _item(c, 'Turn off when a card goes in', 'Copying means recording has finished.', _switch(s.onAirOffOnCard, (v) => s.update((x) => x.onAirOffOnCard = v))),
            _item(c, '3-second countdown first', 'Gives people a moment to get ready. Skipped when Reduce motion is on.',
                _switch(s.onAirCountdown, (v) => s.update((x) => x.onAirCountdown = v))),
            _item(c, 'Ask for the staff PIN to go on air', 'Off: anyone in the room can press it.', _switch(s.onAirNeedsPin, (v) => s.update((x) => x.onAirNeedsPin = v))),
          ],
          _heading(c, 'Students'),
          _item(c, 'Find my footage', 'Students get shoots back with their code.', _switch(s.findFootage, (v) => s.update((x) => x.findFootage = v))),
          _item(c, '“Open in File Explorer” in Find my footage', 'Off = students can only view files or take them home. The security review suggests off on room computers.',
              _switch(s.allowOpenFolder, (v) => s.update((x) => x.allowOpenFolder = v))),
          _item(c, 'Students can add a folder', 'From plugged-in drives only, never the server.', _switch(s.allowAddFolder, (v) => s.update((x) => x.allowAddFolder = v))),
          _item(c, 'Leave HOPPER-CODE.txt on cards', 'Helps students who forget their code.', _switch(s.writeCodeFile, (v) => s.update((x) => x.writeCodeFile = v))),
          _item(
            c,
            'Room bookings',
            _bookingSummary(s.bookings),
            ChunkyButton(
              label: 'Open the timetable',
              icon: Icons.calendar_month_outlined,
              height: 40,
              onPressed: () async {
                _saveText();
                await showBookings(context);
                if (mounted) setState(() => _text['bookings']!.text = s.bookings);
              },
            ),
          ),
        ];
      case 'staff':
        return [
          _item(
            c,
            'Server clear-out',
            AppScope.of(context).clearPolicy.on
                ? 'On. Course shoots leave after ${ClearOutPolicy.describe(AppScope.of(context).clearPolicy.keepDays)}, via _Deleted for 30 days.'
                : 'Off. Shoots stay on the server until someone deletes them.',
            ChunkyButton(label: 'Set up', icon: Icons.auto_delete_outlined, height: 40, onPressed: () => showClearOutSettings(context)),
          ),
          _item(
            c,
            'Staff PIN',
            s.staffPinHash.isEmpty ? 'Not set. Without a PIN anyone can open Settings from the room screen.' : 'Set. Locks for a while after 5 wrong tries.',
            ChunkyButton(
              label: s.staffPinHash.isEmpty ? 'Set PIN' : 'Change',
              icon: Icons.lock_outline,
              height: 40,
              kind: s.staffPinHash.isEmpty ? ButtonStyleKind.primary : ButtonStyleKind.secondary,
              onPressed: () => setStaffPin(context, s),
            ),
          ),
          _block(
            c,
            'Stats folder',
            'A staff-only folder on the server. Room computers write codes, sizes and status there. Never names or footage. Deleted after ${s.keepLogsDays} days.',
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _FolderRow(
                label: '',
                path: s.statsFolder,
                onPick: (p) async {
                  s.update((x) => x.statsFolder = p);
                  final err = await StatsStore(s).test();
                  if (mounted) setState(() => _statsCheck = err ?? 'ok');
                },
                onClear: () => s.update((x) => x.statsFolder = ''),
              ),
              if (_statsCheck != null) ...[
                const SizedBox(height: 6),
                Text(_statsCheck == 'ok' ? '✓ This computer can read and write there' : '! $_statsCheck',
                    style: body(13, _statsCheck == 'ok' ? c.success : c.danger, weight: FontWeight.w600)),
              ],
            ]),
          ),
          _heading(c, 'What Hopper remembers'),
          _item(
            c,
            'Card names and codes',
            '${s.cardNames.length} cards remembered on this computer (Cam A, Cam B… and their last shoot code).',
            ChunkyButton(
              label: 'Forget',
              height: 40,
              kind: ButtonStyleKind.quiet,
              onPressed: s.cardNames.isEmpty && s.cardCodes.isEmpty
                  ? null
                  : () => s.update((x) {
                        x.cardNames = {};
                        x.cardCodes = {};
                        x.cardCopiedAt = {};
                      }),
            ),
          ),
          _item(
            c,
            'Copied files',
            'Hopper remembers every file it has checked, so it can say when a card is safe to format.',
            ChunkyButton(
              label: 'Forget all',
              height: 40,
              onPressed: () async {
                await s.clearHistory();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Card memory cleared')));
                }
              },
            ),
          ),
          _heading(c, 'Drives that aren’t cards'),
          _item(c, 'Show drives bigger than 1 TB as cards', 'Off: hard drives are ignored. Turn on if you use 2 TB CFexpress cards.',
              _switch(s.showBigDrives, (v) => s.update((x) => x.showBigDrives = v))),
          _item(
            c,
            'Hidden drives',
            s.ignoredDrives.isEmpty
                ? 'None. Staff can hide a drive with “Not a card?” on the room screen.'
                : s.ignoredDrives.map((k) => k.split('|').first).join(', '),
            ChunkyButton(
              label: 'Show again',
              height: 40,
              kind: ButtonStyleKind.quiet,
              onPressed: s.ignoredDrives.isEmpty ? null : () => s.update((x) => x.ignoredDrives = []),
            ),
          ),
          _heading(c, 'Testing only'),
          _item(c, 'Show test folders as cards', 'Plain folders in /Volumes on a Mac.', _switch(s.showTestFolders, (v) => s.update((x) => x.showTestFolders = v))),
          _item(c, 'Footage drive as a take-home destination', 'For home testing with one drive. Turns itself off after 24 hours.',
              _switch(s.testDriveActive, (v) => s.update((x) => x.testDriveUntil = v ? DateTime.now().add(const Duration(hours: 24)).millisecondsSinceEpoch : 0))),
        ];
      case 'look':
        final pro = s.design == 'pro';
        return [
          _block(
            c,
            'Design',
            'Changes straight away. Each computer remembers its own choice.',
            Row(children: [
              Expanded(
                child: _DesignChoice(
                  title: 'Classic',
                  sub: 'Cream and orange with chunky buttons. Light or dark.',
                  preview: const _DesignPreview(pro: false),
                  selected: !pro,
                  onTap: () => s.update((x) => x.design = 'classic'),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: _DesignChoice(
                  title: 'Pro',
                  sub: 'Dark, calm and clean, like an editing app. The waiting screen becomes a dashboard.',
                  preview: const _DesignPreview(pro: true),
                  selected: pro,
                  onTap: () => s.update((x) => x.design = 'pro'),
                ),
              ),
            ]),
          ),
          _block(
            c,
            'Light or dark',
            pro ? 'Pro is always dark.' : 'Follows the computer unless you pick one.',
            IgnorePointer(
              ignoring: pro,
              child: Opacity(
                opacity: pro ? 0.5 : 1,
                child: Segmented<ThemeMode>(
                  options: const [(ThemeMode.system, 'Match computer'), (ThemeMode.light, 'Light'), (ThemeMode.dark, 'Dark')],
                  value: pro ? ThemeMode.dark : s.themeMode,
                  onChanged: (v) => s.update((x) => x.themeMode = v),
                  pill: false,
                  height: 42,
                  expand: true,
                ),
              ),
            ),
          ),
          _item(c, 'Reduce motion', 'Fewer animations.', _switch(s.reduceMotion, (v) => s.update((x) => x.reduceMotion = v))),
          _item(c, 'Play a sound when finished', '', _switch(s.sounds, (v) => s.update((x) => x.sounds = v))),
          _item(c, 'Open in Easy mode', 'Just me screens only.', _switch(s.startInEasyMode, (v) => s.update((x) => x.startInEasyMode = v))),
        ];
      case 'updates':
        return [
          if (widget.updater != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: UpdateRow(updater: widget.updater!)),
          _block(
            c,
            'Automatic updates',
            switch (s.updateMode) {
              'auto' => 'Installs new versions by itself while nobody’s using it, inside the hours below. Never during a copy.',
              'ask' => 'Shows an orange Update button. Nothing installs until someone presses it.',
              _ => 'Never checks by itself.',
            },
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Segmented<String>(
                options: const [('auto', 'Automatic'), ('ask', 'Ask staff first'), ('off', 'Off')],
                value: s.updateMode,
                onChanged: (v) => s.update((x) => x.updateMode = v),
                pill: false,
                height: 42,
                expand: true,
              ),
              if (s.updateMode == 'auto') ...[
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: Text('Install between', style: body(14, c.ink, weight: FontWeight.w600))),
                  _HourPicker(value: s.updateStartHour, onChanged: (h) => s.update((x) => x.updateStartHour = h)),
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Text('and', style: body(14, c.muted))),
                  _HourPicker(value: s.updateEndHour, onChanged: (h) => s.update((x) => x.updateEndHour = h)),
                ]),
              ],
            ]),
          ),
          _item(c, 'Undo a bad update', 'Puts the old version back if a new one won’t open.', _switch(s.undoBadUpdate, (v) => s.update((x) => x.undoBadUpdate = v))),
          _item(c, 'Beta versions', 'Try new features early.', _switch(s.betaUpdates, (v) => s.update((x) => x.betaUpdates = v))),
          _item(c, 'Show “what’s new”', 'A small note on the room screen after an update.', _switch(s.showWhatsNew, (v) => s.update((x) => x.showWhatsNew = v))),
          if (widget.updater != null && widget.updater!.enabled)
            _item(
              c,
              'Go back to an older version',
              'Needs the staff PIN. Your PIN keeps working.',
              ChunkyButton(label: 'Choose…', icon: Icons.history, height: 40, onPressed: () => showRollbackDialog(context, s, widget.updater!)),
            ),
        ];
      default:
        return [
          if (widget.ffmpeg != null)
            Padding(padding: const EdgeInsets.only(bottom: 10), child: FfmpegCard(installer: widget.ffmpeg!))
          else
            _item(c, 'FFmpeg', SystemTools.ffmpeg != null ? 'Found. Used for previews and sound checks.' : 'Not found.', null),
          _item(c, 'Hopper $appVersion', githubRepo.isEmpty ? '' : 'github.com/$githubRepo', null),
          _item(c, 'Your privacy', 'No names, logins or emails. Logs keep codes, rooms and camera models, and are deleted after ${s.keepLogsDays} days.', null),
        ];
    }
  }
}

class _FolderRow extends StatelessWidget {
  const _FolderRow({required this.label, required this.path, required this.onPick, this.onClear});
  final String label;
  final String path;
  final ValueChanged<String> onPick;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (label.isNotEmpty) ...[
        Text(label, style: body(12, c.muted, weight: FontWeight.w600)),
        const SizedBox(height: 4),
      ],
      Row(children: [
        Expanded(
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(color: c.panel, borderRadius: rad(8), border: c.border(2)),
            child: Text(path.isEmpty ? 'Not chosen' : path, overflow: TextOverflow.ellipsis, style: mono(13, path.isEmpty ? c.muted : c.ink)),
          ),
        ),
        const SizedBox(width: 8),
        ChunkyButton(
          label: 'Choose',
          height: 44,
          onPressed: () async {
            final p = await getDirectoryPath(confirmButtonText: 'Use this folder');
            if (p != null) onPick(p);
          },
        ),
        if (onClear != null && path.isNotEmpty) ...[
          const SizedBox(width: 8),
          ChunkyButton(label: 'Clear', height: 44, kind: ButtonStyleKind.quiet, onPressed: onClear),
        ],
      ]),
    ]);
  }
}

class _HourPicker extends StatelessWidget {
  const _HourPicker({required this.value, required this.onChanged});
  final int value;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(color: c.panel, borderRadius: rad(8), border: c.border(2)),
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

/// Go back to an older Hopper from GitHub Releases. Pauses automatic updates
/// first (by switching to "Ask staff first") so it doesn't jump straight back.
Future<void> showRollbackDialog(BuildContext context, Settings settings, Updater updater) async {
  final pin = await askStaffPinText(context, settings);
  if (pin == null || !context.mounted) return;
  final releases = await updater.listReleases();
  if (!context.mounted) return;
  await showDialog<void>(context: context, builder: (_) => _RollbackDialog(settings: settings, updater: updater, releases: releases, pin: pin));
}

class _RollbackDialog extends StatefulWidget {
  const _RollbackDialog({required this.settings, required this.updater, required this.releases, required this.pin});
  final Settings settings;
  final Updater updater;
  final List<UpdateInfo> releases;
  final String pin;
  @override
  State<_RollbackDialog> createState() => _RollbackDialogState();
}

class _RollbackDialogState extends State<_RollbackDialog> {
  UpdateInfo? _pick;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final u = widget.updater;
    return ListenableBuilder(
      listenable: u,
      builder: (context, _) => AlertDialog(
        backgroundColor: c.bg,
        title: Text('Go back to an older version', style: display(24, c.ink)),
        content: SizedBox(
          width: 520,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('You’re on $appVersion. Settings, logs and footage are kept.', style: body(14, c.soft)),
            const SizedBox(height: 12),
            if (widget.releases.isEmpty)
              Text('Couldn’t get the list of versions. Is this computer online?', style: body(14, c.warnInk, weight: FontWeight.w600))
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: ListView(shrinkWrap: true, children: [
                  for (final r in widget.releases)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: InkWell(
                        borderRadius: rad(12),
                        onTap: r.version == appVersion || u.busy ? null : () => setState(() => _pick = r),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: c.panel,
                            borderRadius: rad(12),
                            border: Border.all(color: _pick == r ? c.ink : c.line, width: _pick == r ? 3 : 2),
                          ),
                          child: Row(children: [
                            SizedBox(width: 70, child: Text(r.version, style: display(18, c.ink))),
                            Expanded(child: Text(r.notes, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(13, c.soft))),
                            if (r.version == appVersion) Text('This version', style: body(12, c.successInk, weight: FontWeight.w700)),
                          ]),
                        ),
                      ),
                    ),
                ]),
              ),
            if (u.busy) ...[
              const SizedBox(height: 10),
              LinearProgressIndicator(value: u.stage == UpdateStage.downloading ? u.progress : null, color: c.accent, backgroundColor: c.line),
              const SizedBox(height: 6),
              Text(u.stage == UpdateStage.downloading ? 'Downloading…' : 'Installing… Hopper will restart.', style: body(13, c.soft)),
            ],
            if (u.error != null) ...[
              const SizedBox(height: 8),
              Text(u.error!, style: body(13, c.warnInk, weight: FontWeight.w600)),
            ],
            const SizedBox(height: 10),
            Text('Automatic updates switch to “Ask staff first”, so it stays on this version until someone updates it. Your staff PIN keeps working.',
                style: body(12, c.muted, height: 1.4)),
            if (_pick != null && Updater.isNewer('1.7.2', _pick!.version)) ...[
              const SizedBox(height: 6),
              Text('Versions before 1.7.2 don’t have the newer safety fixes (see the security review).',
                  style: body(12, c.warnInk, weight: FontWeight.w600, height: 1.4)),
            ],
          ]),
        ),
        actions: [
          TextButton(onPressed: u.busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: _pick == null || u.busy
                ? null
                : () async {
                    final target = _pick!;
                    widget.settings.update((x) {
                      x.updateMode = 'ask';
                      // Versions before 1.7.2 only understand the old PIN format, so
                      // save it that way just before going back (it upgrades again later).
                      if (widget.pin.isNotEmpty && Updater.isNewer('1.7.2', target.version)) {
                        x.staffPinHash = Settings.legacyPinHash(widget.pin);
                      }
                    });
                    await u.installVersion(target);
                  },
            child: Text(_pick == null ? 'Pick a version' : 'Go back to ${_pick!.version}'),
          ),
        ],
      ),
    );
  }
}

/// One of the two designs in Look & sound, with a small preview.
class _DesignChoice extends StatelessWidget {
  const _DesignChoice({required this.title, required this.sub, required this.preview, required this.selected, required this.onTap});
  final String title;
  final String sub;
  final Widget preview;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: '$title design',
      child: Material(
        color: c.panel,
        shape: RoundedRectangleBorder(
          borderRadius: rad(16),
          side: selected ? BorderSide(color: c.accent, width: 3) : BorderSide(color: c.line, width: c.pro ? 1 : 2),
        ),
        child: InkWell(
          borderRadius: rad(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: ExcludeSemantics(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                preview,
                const SizedBox(height: 10),
                Row(children: [
                  Icon(selected ? Icons.radio_button_checked : Icons.radio_button_unchecked, size: 20, color: selected ? c.accent : c.muted),
                  const SizedBox(width: 8),
                  Expanded(child: Text(title, style: body(16, c.ink, weight: FontWeight.w700))),
                  if (selected) Text('In use', style: body(12, c.accent, weight: FontWeight.w700)),
                ]),
                const SizedBox(height: 4),
                Text(sub, style: body(13, c.soft, height: 1.4)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// A tiny drawing of each design's waiting screen.
class _DesignPreview extends StatelessWidget {
  const _DesignPreview({required this.pro});
  final bool pro;

  @override
  Widget build(BuildContext context) {
    final c = pro ? HopperColors.proDark : HopperColors.light;
    final outline = pro ? Border.all(color: c.edge) : Border.all(color: c.ink, width: 1.5);
    Widget block({double? w, double h = 8, Color? color}) =>
        Container(width: w, height: h, decoration: BoxDecoration(color: color ?? c.ink, borderRadius: rad(3)));
    Widget panel(Widget child) => Expanded(
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: c.panel,
              borderRadius: rad(8),
              border: outline,
              boxShadow: pro ? null : [BoxShadow(color: c.pro ? Colors.transparent : c.ink, offset: const Offset(3, 3))],
            ),
            child: child,
          ),
        );
    return Container(
      height: 120,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: c.bg, borderRadius: rad(10), border: outline),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [block(w: 10, h: 10, color: c.accent), const SizedBox(width: 6), block(w: 40, h: 6), const Spacer(), block(w: 26, h: 10)]),
        const SizedBox(height: 10),
        Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [block(w: 18, h: 22, color: c.accent), const Spacer(), block(w: 60, h: 6)])),
            const SizedBox(width: 8),
            panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [block(w: 40, h: 6), const Spacer(), block(h: 10, color: c.accent)])),
          ]),
        ),
      ]),
    );
  }
}

String _bookingSummary(String text) {
  final list = parseBookings(text);
  if (list.isEmpty) return 'None yet. The room screen just says “Room free”.';
  final weekly = list.where((b) => b.everyWeek).length;
  final once = list.length - weekly;
  return '$weekly every week${once == 0 ? '' : ', $once one-off'}. Used for “Room free until…” on the room screen.';
}
