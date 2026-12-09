import 'package:flutter/material.dart';

import '../services/settings.dart';
import '../services/system.dart';
import '../services/updater.dart';
import 'update_dialog.dart';
import '../theme.dart';
import '../widgets/common.dart';

class SettingsDialog extends StatefulWidget {
  const SettingsDialog({super.key, required this.settings, this.updater});
  final Settings settings;
  final Updater? updater;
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
  };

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
                  section('Extras'),
                  Text(
                    SystemTools.ffmpeg != null
                        ? 'FFmpeg found: clip thumbnails, details and proxies are on.'
                        : 'FFmpeg not found. Install it to get video thumbnails, clip details and proxies (photos preview without it).',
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
