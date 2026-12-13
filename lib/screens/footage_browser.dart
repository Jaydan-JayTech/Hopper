import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../app_state.dart';
import '../services/library.dart';
import '../services/shoot_tools.dart';
import 'shoot_tools_dialogs.dart';
import '../services/media_info.dart';
import '../services/room.dart';
import '../services/scanner.dart';
import '../services/stats_store.dart';
import '../services/system.dart';
import '../theme.dart';
import '../widgets/common.dart';

enum _Section { all, needsLook, preset, course }

/// Hopper's own explorer for the footage folder, organised by shoot.
/// Staff only: students only ever reach a shoot by its code.
class FootageBrowser extends StatefulWidget {
  const FootageBrowser({super.key, required this.state, required this.records});
  final AppState state;
  final List<OffloadRecord> records;
  @override
  State<FootageBrowser> createState() => _FootageBrowserState();
}

class _FootageBrowserState extends State<FootageBrowser> {
  final _search = TextEditingController();
  List<Shoot> _shoots = [];
  bool _loading = true;
  _Section _section = _Section.all;
  String _sectionValue = '';
  Shoot? _selected;
  List<File> _files = [];
  File? _previewFile;
  String? _previewImage;
  bool _previewLoading = false;
  LibraryQuery _query = LibraryQuery();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant FootageBrowser old) {
    super.didUpdateWidget(old);
    // Fresh stats → re-attach health/feedback to shoots.
    final byCode = {for (final r in widget.records) if (r.code.isNotEmpty) r.code: r};
    for (final s in _shoots) {
      s.record = byCode[s.code] ?? s.record;
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final shoots = await findShoots(widget.state.settings.mainDestination, widget.records);
    if (!mounted) return;
    setState(() {
      _shoots = shoots;
      _loading = false;
    });
    // Fill in sizes and previews in the background, newest first.
    for (final s in shoots.take(300)) {
      await summarise(s);
      if (!mounted) return;
      setState(() {});
    }
  }

  List<Shoot> get _visible {
    return _shoots.where((s) {
      switch (_section) {
        case _Section.all:
          break;
        case _Section.needsLook:
          if (!s.needsLook) return false;
        case _Section.preset:
          if (s.preset != _sectionValue) return false;
        case _Section.course:
          if (s.course != _sectionValue) return false;
      }
      return _query.matches(s);
    }).toList();
  }

  Future<void> _select(Shoot s) async {
    setState(() {
      _selected = s;
      _files = [];
      _previewFile = null;
      _previewImage = null;
    });
    final files = <File>[];
    try {
      await for (final e in Directory(s.path).list(recursive: true, followLinks: false)) {
        if (e is! File) continue;
        final rel = p.relative(e.path, from: s.path);
        if (p.split(rel).first.startsWith('_') || p.basename(e.path).startsWith('.')) continue;
        if (kindOf(e.path) == null) continue;
        files.add(e);
        if (files.length >= 400) break;
      }
    } catch (_) {}
    files.sort((a, b) => a.path.compareTo(b.path));
    if (!mounted || _selected != s) return;
    setState(() => _files = files);
    final first = files.where((f) => kindOf(f.path)?.name == 'video').firstOrNull ??
        files.where((f) => kindOf(f.path)?.name == 'jpeg').firstOrNull;
    if (first != null) await _preview(first);
  }

  Future<void> _preview(File f) async {
    setState(() {
      _previewFile = f;
      _previewLoading = true;
    });
    final img = await MediaInfo.thumbnailFor(f.path);
    if (!mounted || _previewFile != f) return;
    setState(() {
      _previewImage = img;
      _previewLoading = false;
    });
  }

  /// Puts the code big on screen for a student who forgot it, and logs it.
  Future<void> _showCode(Shoot s) async {
    final st = widget.state;
    unawaited(st.stats.logLookup(
      room: st.settings.roomName.isEmpty ? 'Staff' : st.settings.roomName,
      kind: 'staff-showed',
      code: s.code,
    ));
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final c = HopperColors.of(ctx);
        return Dialog(
          backgroundColor: HopperColors.dark.bg,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(40, 34, 40, 28),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('YOUR SHOOT CODE', style: mono(14, HopperColors.dark.muted, weight: FontWeight.w600, letterSpacing: 2)),
              const SizedBox(height: 10),
              FittedBox(child: Text(s.code, style: display(84, HopperColors.dark.accent))),
              const SizedBox(height: 8),
              Text(
                '${s.title.isEmpty ? '' : '${s.title} · '}${s.date.day}/${s.date.month}/${s.date.year}',
                style: body(18, HopperColors.dark.soft),
              ),
              const SizedBox(height: 18),
              Text('Take a photo of this, then tap Find my footage on any room computer.', textAlign: TextAlign.center, style: body(15, HopperColors.dark.ink)),
              const SizedBox(height: 22),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text('Close', style: body(16, c.accent, weight: FontWeight.w700)),
              ),
            ]),
          ),
        );
      },
    );
  }

  Future<void> _copyToComputer(Shoot s) async {
    final dest = await getDirectoryPath(confirmButtonText: 'Copy here');
    if (dest == null || !mounted) return;
    final target = Directory(p.join(dest, s.name));
    final progress = ValueNotifier<double>(0);
    var cancelled = false;
    unawaited(showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        final c = HopperColors.of(ctx);
        return AlertDialog(
          title: Text('Copying ${s.code}', style: display(22, c.ink)),
          content: SizedBox(
            width: 380,
            child: ValueListenableBuilder<double>(
              valueListenable: progress,
              builder: (_, v, __) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                LinearProgressIndicator(value: v, minHeight: 10, color: c.accent, backgroundColor: c.line),
                const SizedBox(height: 10),
                Text('${(v * 100).floor()}%', style: mono(14, c.ink)),
              ]),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                cancelled = true;
                Navigator.pop(ctx);
              },
              child: const Text('Cancel'),
            ),
          ],
        );
      },
    ));
    try {
      final all = await Directory(s.path).list(recursive: true, followLinks: false).where((e) => e is File).cast<File>().toList();
      var total = 0;
      for (final f in all) {
        total += await f.length();
      }
      var done = 0;
      for (final f in all) {
        if (cancelled) break;
        final out = File(p.join(target.path, p.relative(f.path, from: s.path)));
        await out.parent.create(recursive: true);
        await f.copy(out.path);
        done += await f.length();
        progress.value = total == 0 ? 1 : done / total;
      }
      if (!cancelled && mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        await SystemTools.openFolder(target.path);
      }
    } catch (e) {
      if (mounted && !cancelled) {
        Navigator.of(context, rootNavigator: true).pop();
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Couldn’t copy: $e')));
      }
    }
  }

  Future<void> _openReceipt(Shoot s) async {
    try {
      final dir = Directory(p.join(s.path, '_Hopper Reports'));
      final pdf = dir.listSync().whereType<File>().where((f) => f.path.toLowerCase().endsWith('.pdf')).firstOrNull;
      if (pdf != null) {
        await SystemTools.openFile(pdf.path);
        return;
      }
    } catch (_) {}
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No receipt found for this shoot')));
  }

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final root = widget.state.settings.mainDestination;
    if (root.isEmpty) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Choose the footage folder', style: display(32, c.ink)),
          const SizedBox(height: 8),
          Text('The same folder the room computers save shoots into.', style: body(16, c.soft)),
          const SizedBox(height: 20),
          ChunkyButton(
            label: 'Choose folder',
            icon: Icons.folder_open_outlined,
            kind: ButtonStyleKind.primary,
            onPressed: () async {
              final path = await getDirectoryPath(confirmButtonText: 'Use this folder');
              if (path != null) {
                widget.state.settings.update((s) => s.mainDestination = path);
                _load();
              }
            },
          ),
        ]),
      );
    }

    final visible = _visible;
    final courses = {for (final s in _shoots) if (s.course.isNotEmpty) s.course}.toList()..sort();
    final presetCounts = <String, int>{};
    for (final s in _shoots) {
      presetCounts[s.preset] = (presetCounts[s.preset] ?? 0) + 1;
    }

    return Column(children: [
      // Search bar
      Container(
        padding: const EdgeInsets.fromLTRB(24, 14, 24, 14),
        decoration: BoxDecoration(border: Border(bottom: c.side(2))),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: _search,
              style: body(15, c.ink, weight: FontWeight.w500),
              onChanged: (v) => setState(() => _query = parseQuery(v, widget.state.settings.courses, DateTime.now())),
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: Icon(Icons.search, color: c.muted),
                hintText: 'Search in plain English: “podcasts last week with problems”, “L3 Y2 this month”, “ORANGE-FOX-42”',
                hintStyle: body(14, c.muted),
                filled: true,
                fillColor: c.panel,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: c.side(2)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: c.side(2)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c.accent, width: 2)),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Text('${visible.length} shoot${visible.length == 1 ? '' : 's'}', style: mono(13, c.muted)),
          const SizedBox(width: 12),
          SquareIconButton(icon: Icons.refresh, tooltip: 'Look for new shoots', onPressed: _load),
        ]),
      ),
      Expanded(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // Library sections
          Container(
            width: 232,
            decoration: BoxDecoration(border: Border(right: c.side(2))),
            child: ListView(padding: const EdgeInsets.fromLTRB(14, 18, 14, 18), children: [
              const Padding(padding: EdgeInsets.fromLTRB(10, 0, 10, 6), child: MonoLabel('Library')),
              _nav('All shoots', _shoots.length, _section == _Section.all, () => setState(() => _section = _Section.all), c),
              _nav('Needs a look', _shoots.where((s) => s.needsLook).length, _section == _Section.needsLook,
                  () => setState(() => _section = _Section.needsLook), c),
              const SizedBox(height: 12),
              const Padding(padding: EdgeInsets.fromLTRB(10, 0, 10, 6), child: MonoLabel('Type')),
              for (final pr in Preset.values)
                if ((presetCounts[pr.label] ?? 0) > 0)
                  _nav(pr.label, presetCounts[pr.label]!, _section == _Section.preset && _sectionValue == pr.label, () {
                    setState(() {
                      _section = _Section.preset;
                      _sectionValue = pr.label;
                    });
                  }, c),
              if (courses.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Padding(padding: EdgeInsets.fromLTRB(10, 0, 10, 6), child: MonoLabel('Course')),
                for (final co in courses)
                  _nav(co, _shoots.where((s) => s.course == co).length, _section == _Section.course && _sectionValue == co, () {
                    setState(() {
                      _section = _Section.course;
                      _sectionValue = co;
                    });
                  }, c),
              ],
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: c.line, width: 2)),
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: 'Students ', style: body(12, c.ink, weight: FontWeight.w700)),
                  TextSpan(text: 'never see this. They find a shoot by its code on any college computer.', style: body(12, c.soft, height: 1.45)),
                ])),
              ),
            ]),
          ),
          // Shoot list
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (_query.chips.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 14, 22, 0),
                  child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Text('Hopper understood:', style: body(13, c.muted)),
                    for (final chip in _query.chips)
                      Container(
                        height: 30,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: c.ink, borderRadius: BorderRadius.circular(999)),
                        child: Text(chip, style: body(13, c.inkOnInk, weight: FontWeight.w600)),
                      ),
                  ]),
                ),
              Expanded(
                child: _loading
                    ? Center(child: CircularProgressIndicator(color: c.accent))
                    : visible.isEmpty
                        ? Center(child: Text(_shoots.isEmpty ? 'No shoots yet in $root' : 'Nothing matches', style: body(16, c.muted)))
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(22, 14, 22, 22),
                            itemCount: visible.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 12),
                            itemBuilder: (context, i) => _ShootCard(shoot: visible[i], selected: visible[i] == _selected, onTap: () => _select(visible[i])),
                          ),
              ),
            ]),
          ),
          // Detail panel
          Container(
            width: 440,
            decoration: BoxDecoration(color: c.panel, border: Border(left: c.side(2))),
            child: _selected == null ? Center(child: Text('Pick a shoot to see inside', style: body(15, c.muted))) : _detail(_selected!, c),
          ),
        ]),
      ),
    ]);
  }

  Widget _nav(String label, int count, bool on, VoidCallback onTap, HopperColors c) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Material(
          color: on ? c.panel : Colors.transparent,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9), side: BorderSide(color: on ? c.ink : Colors.transparent, width: 2)),
          child: InkWell(
            borderRadius: BorderRadius.circular(9),
            onTap: onTap,
            child: Container(
              height: 38,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(children: [
                Expanded(child: Text(label, overflow: TextOverflow.ellipsis, style: body(14, c.ink, weight: FontWeight.w600))),
                Text('$count', style: mono(12, c.muted)),
              ]),
            ),
          ),
        ),
      );

  Widget _detail(Shoot s, HopperColors c) {
    final pf = _previewFile;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        height: 240,
        decoration: BoxDecoration(color: c.tints[2], border: Border(bottom: c.side(2))),
        child: Stack(fit: StackFit.expand, children: [
          if (_previewImage != null)
            Image.file(File(_previewImage!), fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox())
          else
            Center(
              child: _previewLoading
                  ? CircularProgressIndicator(color: c.accent)
                  : Icon(Icons.movie_outlined, size: 44, color: c.ink.withValues(alpha: 0.5)),
            ),
          if (pf != null)
            Positioned(
              left: 12,
              top: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(color: c.ink, borderRadius: BorderRadius.circular(4)),
                child: Text(p.relative(pf.path, from: s.path).replaceAll('\\', '/'), style: mono(11, c.inkOnInk)),
              ),
            ),
          if (pf != null)
            Center(
              child: Material(
                color: c.accent,
                shape: CircleBorder(side: c.side(2)),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => SystemTools.openFile(pf.path),
                  child: SizedBox(width: 64, height: 64, child: Icon(Icons.play_arrow_rounded, size: 36, color: c.onAccent, semanticLabel: 'Play')),
                ),
              ),
            ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(s.code, style: display(22, c.ink))),
            Text('${s.preset} · ${twoDigits(s.date.day)}/${twoDigits(s.date.month)}', style: body(13, c.muted)),
          ]),
          const SizedBox(height: 4),
          Text(
            [
              if (s.title.isNotEmpty) s.title,
              if (s.course.isNotEmpty) s.course,
              if (s.record != null) s.record!.room,
              if (s.summarised) '${formatBytes(s.bytes)} · ${s.files} files',
            ].join(' · '),
            style: body(13, c.soft),
          ),
          for (final w in s.warnings)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: c.warnBg, borderRadius: BorderRadius.circular(999)),
                child: Text(w, style: body(12, c.warnInk, weight: FontWeight.w700)),
              ),
            ),
        ]),
      ),
      Expanded(
        child: _files.isEmpty
            ? Center(child: Text('Reading…', style: body(14, c.muted)))
            : ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: _files.length,
                itemExtent: 40,
                itemBuilder: (context, i) {
                  final f = _files[i];
                  final rel = p.relative(f.path, from: s.path);
                  final parts = p.split(rel);
                  final on = f.path == pf?.path;
                  return InkWell(
                    onTap: () => _preview(f),
                    child: Container(
                      decoration: BoxDecoration(border: Border(top: BorderSide(color: c.lineSoft))),
                      child: Row(children: [
                        Container(
                          width: 26,
                          height: 18,
                          decoration: BoxDecoration(
                            color: on ? c.accent : c.tints[parts.length > 1 ? parts[1].length % c.tints.length : 0],
                            borderRadius: BorderRadius.circular(4),
                            border: c.border(2),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(child: Text(p.basename(f.path), overflow: TextOverflow.ellipsis, style: mono(13, c.ink, weight: FontWeight.w600))),
                        Text(parts.length > 2 ? '${parts[0]} · ${parts[1]}' : parts.first, overflow: TextOverflow.ellipsis, style: body(12, c.muted)),
                      ]),
                    ),
                  );
                },
              ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
        child: Column(children: [
          Row(children: [
            Expanded(
              child: ChunkyButton(
                label: 'Open folder',
                icon: Icons.folder_open_outlined,
                kind: ButtonStyleKind.primary,
                height: 46,
                fontSize: 14,
                expand: true,
                onPressed: () => SystemTools.openFolder(s.path),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ChunkyButton(label: 'Copy to this computer', height: 46, fontSize: 14, expand: true, onPressed: () => _copyToComputer(s)),
            ),
          ]),
          const SizedBox(height: 10),
          ChunkyButton(
            label: 'Show code to student',
            icon: Icons.badge_outlined,
            kind: ButtonStyleKind.dark,
            height: 46,
            fontSize: 14,
            expand: true,
            onPressed: () => _showCode(s),
          ),
          const SizedBox(height: 10),
          // Staff tools: add footage, fix the shoot, check it again.
          Row(children: [
            Expanded(
              child: ChunkyButton(
                label: 'Add footage',
                icon: Icons.sd_card_outlined,
                height: 46,
                fontSize: 14,
                expand: true,
                onPressed: () {
                  final err = widget.state.staffAddToShoot(s);
                  if (err != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ChunkyButton(
                label: 'Fix this shoot',
                icon: Icons.build_outlined,
                height: 46,
                fontSize: 14,
                expand: true,
                onPressed: () async {
                  final root = widget.state.settings.mainDestination;
                  final moved = await showFixShootDialog(context, widget.state.settings, s, shootParents(root, _shoots.map((x) => x.path)));
                  if (moved && mounted) {
                    setState(() => _selected = null);
                    await _load();
                  }
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ChunkyButton(
                label: 'Check it again',
                icon: Icons.fact_check_outlined,
                height: 46,
                fontSize: 14,
                expand: true,
                onPressed: () => showCheckShootDialog(context, widget.state.settings, s),
              ),
            ),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: ChunkyButton(label: 'Receipt (PDF)', height: 46, fontSize: 14, expand: true, onPressed: () => _openReceipt(s))),
            const SizedBox(width: 10),
            Expanded(
              child: ChunkyButton(
                label: 'Play clip',
                height: 46,
                fontSize: 14,
                expand: true,
                onPressed: pf == null ? null : () => SystemTools.openFile(pf.path),
              ),
            ),
          ]),
        ]),
      ),
    ]);
  }
}

class _ShootCard extends StatelessWidget {
  const _ShootCard({required this.shoot, required this.selected, required this.onTap});
  final Shoot shoot;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final s = shoot;
    final counts = [
      if (s.videos > 0) '${s.videos} clips',
      if (s.photos > 0) '${s.photos} photos',
      if (s.audio > 0) '${s.audio} audio',
    ];
    final meta = [
      if (s.course.isNotEmpty) s.course,
      '${twoDigits(s.date.day)}/${twoDigits(s.date.month)}/${s.date.year}',
      if (s.cameras.isNotEmpty) s.cameras.take(3).join(' + '),
      if (s.summarised) formatBytes(s.bytes),
    ].join(' · ');
    return Material(
      color: c.panel,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: selected ? c.ink : c.line, width: 2)),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: selected
              ? BoxDecoration(color: c.panel, borderRadius: BorderRadius.circular(14), boxShadow: [BoxShadow(color: c.accent, offset: const Offset(4, 4))])
              : null,
          child: Row(children: [
            SizedBox(
              width: 236,
              child: Row(children: [
                for (var i = 0; i < 4; i++) ...[
                  if (i > 0) const SizedBox(width: 4),
                  Expanded(
                    child: AspectRatio(
                      aspectRatio: 16 / 10,
                      child: Container(
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          color: c.tints[(s.code.length + i) % c.tints.length],
                          borderRadius: BorderRadius.circular(6),
                          border: c.border(2),
                        ),
                        child: i < s.previewImages.length
                            ? Image.file(File(s.previewImages[i]), fit: BoxFit.cover, cacheWidth: 160, errorBuilder: (_, __, ___) => const SizedBox())
                            : null,
                      ),
                    ),
                  ),
                ],
              ]),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Text(s.code, style: mono(15, c.ink, weight: FontWeight.w700)),
                  const SizedBox(width: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(999)),
                    child: Text(s.preset, style: body(12, c.ink, weight: FontWeight.w700)),
                  ),
                  if (s.title.isNotEmpty) ...[
                    const SizedBox(width: 10),
                    Flexible(child: Text(s.title, overflow: TextOverflow.ellipsis, style: body(14, c.ink, weight: FontWeight.w600))),
                  ],
                ]),
                const SizedBox(height: 4),
                Text(meta, overflow: TextOverflow.ellipsis, style: body(13, c.soft)),
                const SizedBox(height: 4),
                if (s.needsLook)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(color: s.hasProblem ? c.danger : c.warnBg, borderRadius: BorderRadius.circular(999)),
                    child: Text(s.hasProblem ? 'Copy problem' : s.warnings.first,
                        style: body(12, s.hasProblem ? c.panel : c.warnInk, weight: FontWeight.w700)),
                  )
                else
                  Text(counts.isEmpty ? (s.summarised ? 'Empty' : '…') : counts.join(' · '), style: body(12, c.muted)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
