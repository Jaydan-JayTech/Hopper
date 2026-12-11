import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../services/ffmpeg_installer.dart';
import '../services/room.dart';
import '../services/settings.dart';
import '../services/stats_store.dart';
import '../services/system.dart';
import '../services/updater.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/ffmpeg_card.dart';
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

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    Widget section(String t) => Padding(
          padding: const EdgeInsets.only(top: 22, bottom: 10),
          child: MonoLabel(t),
        );
    Widget field(String k, String label) => HopperTextField(controller: _text[k]!, label: label);

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 760),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 24, 20, 8),
            child: Row(children: [
              Text('Settings', style: display(28, c.ink)),
              const Spacer(),
              IconButton(
                tooltip: 'Close',
                onPressed: () {
                  _saveText();
                  Navigator.pop(context);
                },
                icon: Icon(Icons.close, color: c.ink),
              ),
            ]),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(28, 0, 28, 20),
              child: ListenableBuilder(
                listenable: s,
                builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  section('This computer'),
                  Segmented<String>(
                    options: const [('room', 'Room screen'), ('staff', 'Staff mode'), ('classic', 'Just me')],
                    value: s.deviceMode.isEmpty ? 'classic' : s.deviceMode,
                    onChanged: (v) => s.update((x) => x.deviceMode = v),
                    pill: false,
                    height: 42,
                    expand: true,
                  ),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(
                      child: ChunkyButton(
                        label: s.staffPinHash.isEmpty ? 'Set a staff PIN' : 'Change staff PIN',
                        icon: Icons.lock_outline,
                        height: 44,
                        expand: true,
                        kind: s.staffPinHash.isEmpty ? ButtonStyleKind.primary : ButtonStyleKind.secondary,
                        onPressed: () => setStaffPin(context, s),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: ChunkyButton(
                      label: 'Run the quick start again',
                      icon: Icons.restart_alt,
                      height: 44,
                      kind: ButtonStyleKind.quiet,
                      onPressed: () {
                        _saveText();
                        s.update((x) => x.setupDone = false);
                        Navigator.pop(context);
                      },
                    ),
                  ),
                  if (s.staffPinHash.isEmpty) ...[
                    const SizedBox(height: 6),
                    Text('Without a PIN, anyone can open Settings from the room screen.', style: body(13, c.danger, weight: FontWeight.w600)),
                  ],
                  section('Room screen'),
                  field('room', 'Room name (shown on screen and to staff)'),
                  const SizedBox(height: 10),
                  HopperTextField(controller: _text['courses']!, label: 'Courses students can pick (comma separated)'),
                  const SizedBox(height: 10),
                  Text('Apprenticeship projects, one per line (delete a line to archive it)', style: body(12, c.muted, weight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  TextField(
                    controller: _text['projects'],
                    minLines: 2,
                    maxLines: 6,
                    style: body(14, c.ink),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: c.panel,
                      hintText: 'BCT Showreel 2027',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: c.ink, width: 2)),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: c.ink, width: 2)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text('Folder layout for course shoots (media students)', style: body(12, c.muted, weight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Segmented<String>(
                    options: const [('simple', 'Simple'), ('organised', 'Sorted by type'), ('editor', 'Editor-ready')],
                    value: s.courseLayout == 'days' ? 'simple' : s.courseLayout,
                    onChanged: (v) => s.update((x) => x.courseLayout = v),
                    pill: false,
                    height: 40,
                    expand: true,
                  ),
                  const SizedBox(height: 4),
                  Text(layoutDescriptions[s.courseLayout] ?? '', style: body(12, c.soft)),
                  const SizedBox(height: 4),
                  Text('Apprenticeship projects pick their own layout on the room screen.', style: body(12, c.muted)),
                  const SizedBox(height: 8),
                  ToggleRow(
                    label: 'Leave HOPPER-CODE.txt on cards',
                    hint: 'helps students who forget their code',
                    value: s.writeCodeFile,
                    onChanged: (v) => s.update((x) => x.writeCodeFile = v),
                  ),
                  ToggleRow(
                    label: 'Find my footage: “Open in File Explorer”',
                    hint: 'off = students can only view files or take them home',
                    value: s.allowOpenFolder,
                    onChanged: (v) => s.update((x) => x.allowOpenFolder = v),
                  ),
                  ToggleRow(
                    label: 'Students can add a folder',
                    hint: 'from plugged-in drives only, never the server',
                    value: s.allowAddFolder,
                    onChanged: (v) => s.update((x) => x.allowAddFolder = v),
                  ),
                  ToggleRow(
                    label: 'Show test folders as cards',
                    hint: 'plain folders in /Volumes on a Mac',
                    value: s.showTestFolders,
                    onChanged: (v) => s.update((x) => x.showTestFolders = v),
                  ),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(child: Text('Remembered card names: ${s.cardNames.length}', style: body(13, c.muted))),
                    ChunkyButton(
                      label: 'Forget card names',
                      height: 40,
                      kind: ButtonStyleKind.quiet,
                      onPressed: s.cardNames.isEmpty && s.cardCodes.isEmpty
                          ? null
                          : () => s.update((x) {
                                x.cardNames = {};
                                x.cardCodes = {};
                              }),
                    ),
                  ]),
                  const SizedBox(height: 10),
                  Text('Bookings, one per line, e.g. "Mon 15:00-17:00 L3 Media Y1"', style: body(12, c.muted, weight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  TextField(
                    controller: _text['bookings'],
                    minLines: 3,
                    maxLines: 6,
                    style: mono(13, c.ink),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: c.panel,
                      hintText: 'Tue 10:00-12:00 Creative Media L2',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: c.ink, width: 2)),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: c.ink, width: 2)),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text('Used for “Room free until 15:00” at the top of the room screen.', style: body(12, c.muted)),
                  const SizedBox(height: 12),
                  _FolderRow(
                    label: 'Footage folder (where shoots are saved)',
                    path: s.mainDestination,
                    onPick: (p) => s.update((x) => x.mainDestination = p),
                  ),
                  const SizedBox(height: 8),
                  _FolderRow(
                    label: 'Backup folder (optional second copy)',
                    path: s.backupDestination,
                    onPick: (p) => s.update((x) => x.backupDestination = p),
                    onClear: () => s.update((x) => x.backupDestination = ''),
                  ),
                  section('Staff stats folder'),
                  Text('A staff-only folder on the college server. Room computers write codes, sizes and status there; staff mode reads it. Never names or footage.',
                      style: body(13, c.muted, height: 1.4)),
                  const SizedBox(height: 8),
                  _FolderRow(
                    label: 'Stats folder',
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
                  const SizedBox(height: 6),
                  Text('Delete stats older than ${s.keepLogsDays} days', style: body(13, c.muted)),
                  section('Look'),
                  Segmented<ThemeMode>(
                    options: const [(ThemeMode.system, 'Match computer'), (ThemeMode.light, 'Light'), (ThemeMode.dark, 'Dark')],
                    value: s.themeMode,
                    onChanged: (v) => s.update((x) => x.themeMode = v),
                    pill: false,
                    height: 42,
                    expand: true,
                  ),
                  const SizedBox(height: 8),
                  ToggleRow(
                    label: 'Open in Easy mode',
                    hint: 'best for students',
                    value: s.startInEasyMode,
                    onChanged: (v) => s.update((x) => x.startInEasyMode = v),
                  ),
                  ToggleRow(
                    label: 'Find my footage on room screens',
                    hint: 'students get shoots back by code',
                    value: s.findFootage,
                    onChanged: (v) => s.update((x) => x.findFootage = v),
                  ),
                  ToggleRow(
                    label: 'Reduce motion',
                    hint: 'fewer animations',
                    value: s.reduceMotion,
                    onChanged: (v) => s.update((x) => x.reduceMotion = v),
                  ),
                  ToggleRow(
                    label: 'Play a sound when finished',
                    value: s.sounds,
                    onChanged: (v) => s.update((x) => x.sounds = v),
                  ),
                  section('Folders inside a project'),
                  Row(children: [
                    Expanded(child: field('media', 'Media folder')),
                    const SizedBox(width: 10),
                    Expanded(child: field('video', 'Video')),
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: field('photos', 'Photos')),
                    const SizedBox(width: 10),
                    Expanded(child: field('audio', 'Audio')),
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: field('raw', 'RAW photos (inside Photos)')),
                    const SizedBox(width: 10),
                    Expanded(child: field('jpeg', 'JPEG photos (inside Photos)')),
                  ]),
                  const SizedBox(height: 8),
                  ToggleRow(
                    label: 'A folder per camera',
                    hint: 'e.g. Video/Canon R6 II',
                    value: s.splitByCamera,
                    onChanged: (v) => s.update((x) => x.splitByCamera = v),
                  ),
                  ToggleRow(
                    label: 'A folder per shoot day',
                    hint: 'Day 1, Day 2…',
                    value: s.splitByDay,
                    onChanged: (v) => s.update((x) => x.splitByDay = v),
                  ),
                  Text(
                    'Adding to an existing project? Hopper looks for folders with “media”, “video”, “photo” or “audio” in the name first, so other structures still work.',
                    style: body(13, c.muted, height: 1.4),
                  ),
                  section('New projects'),
                  field('template', 'Folders made in every new project (comma separated)'),
                  const SizedBox(height: 10),
                  Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Expanded(
                      child: ToggleRow(
                        label: 'Start names with the date',
                        value: s.datePrefix,
                        onChanged: (v) => s.update((x) => x.datePrefix = v),
                      ),
                    ),
                    const SizedBox(width: 16),
                    SizedBox(width: 160, child: field('date', 'Date format')),
                  ]),
                  const SizedBox(height: 4),
                  Text('Today looks like: ${formatDate(DateTime.now(), _text['date']!.text.isEmpty ? 'DD-MM-YYYY' : _text['date']!.text)}',
                      style: mono(12, c.muted)),
                  section('Card memory'),
                  Text(
                    'Hopper remembers every file it has copied and checked, so it can tell you when a card is safe to format.',
                    style: body(13, c.muted, height: 1.4),
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: ChunkyButton(
                      label: 'Forget all cards',
                      height: 44,
                      onPressed: () async {
                        await s.clearHistory();
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Card memory cleared')));
                        }
                      },
                    ),
                  ),
                  section('Updates'),
                  if (widget.updater != null) UpdateRow(updater: widget.updater!),
                  if (widget.updater != null && widget.updater!.enabled) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: ChunkyButton(
                        label: 'Go back to an older version…',
                        icon: Icons.history,
                        kind: ButtonStyleKind.quiet,
                        height: 40,
                        onPressed: () => showRollbackDialog(context, s, widget.updater!),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Segmented<String>(
                    options: const [('auto', 'Automatic'), ('ask', 'Ask staff first'), ('off', 'Off')],
                    value: s.updateMode,
                    onChanged: (v) => s.update((x) => x.updateMode = v),
                    pill: false,
                    height: 42,
                    expand: true,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    switch (s.updateMode) {
                      'auto' => 'Installs new versions by itself while nobody’s using it, inside the time window below. Never during a copy.',
                      'ask' => 'Shows an orange Update button. Nothing installs until someone presses it.',
                      _ => 'Never checks by itself. Use “Check now” above.',
                    },
                    style: body(13, c.muted, height: 1.4),
                  ),
                  if (s.updateMode == 'auto') ...[
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(child: Text('Install between', style: body(14, c.ink, weight: FontWeight.w600))),
                      _HourPicker(value: s.updateStartHour, onChanged: (h) => s.update((x) => x.updateStartHour = h)),
                      Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Text('and', style: body(14, c.muted))),
                      _HourPicker(value: s.updateEndHour, onChanged: (h) => s.update((x) => x.updateEndHour = h)),
                    ]),
                  ],
                  ToggleRow(
                    label: 'Undo a bad update',
                    hint: 'goes back if the new version won’t open',
                    value: s.undoBadUpdate,
                    onChanged: (v) => s.update((x) => x.undoBadUpdate = v),
                  ),
                  ToggleRow(
                    label: 'Beta versions',
                    hint: 'try new features early',
                    value: s.betaUpdates,
                    onChanged: (v) => s.update((x) => x.betaUpdates = v),
                  ),
                  ToggleRow(
                    label: 'Show “what’s new”',
                    hint: 'small note on the room screen',
                    value: s.showWhatsNew,
                    onChanged: (v) => s.update((x) => x.showWhatsNew = v),
                  ),
                  section('Extras'),
                  if (widget.ffmpeg != null)
                    FfmpegCard(installer: widget.ffmpeg!)
                  else
                    Text(
                      SystemTools.ffmpeg != null ? 'FFmpeg found.' : 'FFmpeg not found.',
                      style: body(13, c.muted, height: 1.4),
                    ),
                ]),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 8, 28, 24),
            child: Row(children: [
              Text('Hopper $appVersion', style: mono(12, c.muted)),
              const Spacer(),
              ChunkyButton(
                label: 'Done',
                kind: ButtonStyleKind.primary,
                onPressed: () {
                  _saveText();
                  Navigator.pop(context);
                },
              ),
            ]),
          ),
        ]),
      ),
    );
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
      Text(label, style: body(12, c.muted, weight: FontWeight.w600)),
      const SizedBox(height: 4),
      Row(children: [
        Expanded(
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(color: c.panel, borderRadius: BorderRadius.circular(8), border: Border.all(color: c.ink, width: 2)),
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
      decoration: BoxDecoration(color: c.panel, borderRadius: BorderRadius.circular(8), border: Border.all(color: c.ink, width: 2)),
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
  if (!await askStaffPin(context, settings) || !context.mounted) return;
  final releases = await updater.listReleases();
  if (!context.mounted) return;
  await showDialog<void>(context: context, builder: (_) => _RollbackDialog(settings: settings, updater: updater, releases: releases));
}

class _RollbackDialog extends StatefulWidget {
  const _RollbackDialog({required this.settings, required this.updater, required this.releases});
  final Settings settings;
  final Updater updater;
  final List<UpdateInfo> releases;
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
                        borderRadius: BorderRadius.circular(12),
                        onTap: r.version == appVersion || u.busy ? null : () => setState(() => _pick = r),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: c.panel,
                            borderRadius: BorderRadius.circular(12),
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
            Text('Automatic updates switch to “Ask staff first”, so it stays on this version until someone updates it.',
                style: body(12, c.muted, height: 1.4)),
          ]),
        ),
        actions: [
          TextButton(onPressed: u.busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: _pick == null || u.busy
                ? null
                : () async {
                    widget.settings.update((x) => x.updateMode = 'ask');
                    await u.installVersion(_pick!);
                  },
            child: Text(_pick == null ? 'Pick a version' : 'Go back to ${_pick!.version}'),
          ),
        ],
      ),
    );
  }
}
