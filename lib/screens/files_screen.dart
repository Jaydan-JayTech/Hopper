// Files (1.15): a simple file browser, like Offload's.
//
// Apprenticeship and staff computers see everything; room computers
// (students) see plugged-in drives plus Movies, Documents and Downloads.
// Everyone can copy, move, rename and make folders. Delete is only on
// full-access computers, and goes to the Trash or the server's _Deleted.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../app_scope.dart';
import '../services/file_ops.dart';
import '../services/migrate.dart';
import '../services/system.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/hands_off.dart';

class FilesScreen extends StatefulWidget {
  const FilesScreen({super.key, this.opsForTest});

  /// Tests pass their own places in.
  final FileOps? opsForTest;

  @override
  State<FilesScreen> createState() => _FilesScreenState();
}

class _FilesScreenState extends State<FilesScreen> {
  FileOps? _ops;
  String? _dir;
  List<FileEntry> _items = [];
  final Set<String> _selected = {};
  String? _error;

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
  }

  Future<void> _load() async {
    final ops = widget.opsForTest ?? await AppScope.of(context).fileOps();
    if (!mounted) return;
    setState(() => _ops = ops);
    final places = ops.places();
    if (_dir == null && places.isNotEmpty) _open(places.first.path);
  }

  void _open(String dir) {
    final ops = _ops!;
    try {
      final items = ops.list(dir);
      setState(() {
        _dir = dir;
        _items = items;
        _selected.clear();
        _error = null;
      });
    } on FileOpError catch (e) {
      setState(() => _error = e.message);
    }
  }

  void _refresh() {
    if (_dir != null) _open(_dir!);
  }

  bool get _atTop {
    final root = _ops?.rootOf(_dir ?? '');
    return _dir == null || root == null || p.equals(root, _dir!);
  }

  void _up() {
    if (!_atTop) _open(p.dirname(_dir!));
  }

  void _tap(FileEntry e) {
    final multi = HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed;
    setState(() {
      if (multi) {
        _selected.contains(e.path) ? _selected.remove(e.path) : _selected.add(e.path);
      } else {
        _selected
          ..clear()
          ..add(e.path);
      }
    });
  }

  Future<void> _newFolder() async {
    final name = await askName(context, title: 'New folder', start: 'New folder', button: 'Make folder');
    if (name == null || !mounted) return;
    _run(() => _ops!.newFolder(_dir!, name));
  }

  Future<void> _rename() async {
    final path = _selected.first;
    final name = await askName(context, title: 'Rename', start: p.basename(path), button: 'Rename');
    if (name == null || !mounted) return;
    _run(() => _ops!.rename(path, name));
  }

  Future<void> _delete() async {
    final paths = _selected.toList();
    final ok = await confirmDelete(context, _ops!, paths);
    if (!ok || !mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      String where = '';
      for (final path in paths) {
        where = await _ops!.delete(path);
      }
      messenger?.showSnackBar(SnackBar(content: Text('Moved to $where.')));
    } on FileOpError catch (e) {
      setState(() => _error = e.message);
    }
    _refresh();
  }

  Future<void> _copyTo({required bool move}) async {
    final state = AppScope.of(context);
    final job = await askCopyTo(context, _ops!, _selected.toList(), move: move);
    if (job == null || !mounted) return;
    final problem = await state.startMigration(job);
    if (problem != null) {
      setState(() => _error = problem);
    } else {
      state.openTool('migrate');
    }
  }

  void _run(void Function() action) {
    try {
      action();
      _refresh();
    } on FileOpError catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final ops = _ops;
    final one = _selected.length == 1;
    final any = _selected.isNotEmpty;
    return Container(
      color: c.bg,
      child: Column(children: [
        ToolTopBar(
          title: 'Files',
          badge: ops == null
              ? null
              : ops.full
                  ? (state.isApprenticePc ? 'Apprenticeship computer · full access' : 'Full access')
                  : 'Student view',
          trailing: ChunkyButton(label: 'Move a lot of footage', height: 38, onPressed: () => state.openTool('migrate')),
        ),
        Expanded(
          child: ops == null
              ? const Center(child: CircularProgressIndicator())
              : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _Places(ops: ops, current: _dir, onOpen: _open, onFind: state.isRoom ? () {
                    state.closeTool();
                    state.startFind();
                  } : null),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 24, 20),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Row(children: [
                          _ToolButton(label: 'Up', icon: Icons.arrow_upward, onTap: _atTop ? null : _up),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(_crumb(ops), maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, c.soft, weight: FontWeight.w600)),
                          ),
                          const SizedBox(width: 10),
                          _ToolButton(label: 'New folder', icon: Icons.create_new_folder_outlined, onTap: _dir == null ? null : _newFolder),
                          _ToolButton(label: 'Rename', icon: Icons.drive_file_rename_outline, onTap: one ? _rename : null),
                          if (ops.canDelete) _ToolButton(label: 'Delete', icon: Icons.delete_outline, danger: true, onTap: any ? _delete : null),
                          _ToolButton(label: 'Copy to…', icon: Icons.copy_outlined, onTap: any ? () => _copyTo(move: false) : null),
                          _ToolButton(label: 'Move to…', icon: Icons.drive_file_move_outline, onTap: any ? () => _copyTo(move: true) : null),
                        ]),
                        if (_error != null) ...[
                          const SizedBox(height: 10),
                          _ErrorLine(text: _error!, onClose: () => setState(() => _error = null)),
                        ],
                        const SizedBox(height: 12),
                        Expanded(child: _Table(items: _items, selected: _selected, onTap: _tap, onOpen: (e) => _open(e.path))),
                        const SizedBox(height: 8),
                        Text(
                          ops.canDelete
                              ? 'Delete goes to the ${Platform.isWindows ? 'Recycle Bin' : 'Trash'}. On the server it’s kept 30 days in Hopper’s Deleted folder.'
                              : 'Copy and Move check every file. Ask staff if something needs deleting.',
                          style: body(12.5, c.muted),
                        ),
                      ]),
                    ),
                  ),
                ]),
        ),
      ]),
    );
  }

  String _crumb(FileOps ops) {
    final dir = _dir;
    if (dir == null) return '';
    final root = ops.rootOf(dir);
    if (root == null) return dir;
    final place = ops.places().where((e) => p.equals(e.path, root)).firstOrNull;
    final rel = p.relative(dir, from: root);
    final parts = [place?.name ?? p.basename(root), if (rel != '.') ...p.split(rel)];
    return parts.join('  ›  ');
  }
}

/// The bar at the top of Files and Migrate: Back, the title, a note.
class ToolTopBar extends StatelessWidget {
  const ToolTopBar({super.key, required this.title, this.badge, this.trailing});
  final String title;
  final String? badge;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line, width: c.pro ? 1 : 2))),
      child: Row(children: [
        ChunkyButton(label: 'Back', icon: Icons.arrow_back, height: 38, kind: ButtonStyleKind.quiet, onPressed: state.migrateBusy ? null : state.closeTool),
        const SizedBox(width: 16),
        Text(title, style: display(24, c.ink)),
        if (badge != null) ...[
          const SizedBox(width: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(borderRadius: rad(10), border: Border.all(color: c.line)),
            child: Text(badge!, style: body(12.5, c.soft, weight: FontWeight.w600)),
          ),
        ],
        const Spacer(),
        if (trailing != null) trailing!,
      ]),
    );
  }
}

class _Places extends StatelessWidget {
  const _Places({required this.ops, required this.current, required this.onOpen, this.onFind});
  final FileOps ops;
  final String? current;
  final void Function(String) onOpen;
  final VoidCallback? onFind;
  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final places = ops.places();
    final drives = places.where((e) => e.kind == PlaceKind.drive).toList();
    final here = places.where((e) => e.kind == PlaceKind.folder || e.kind == PlaceKind.computer).toList();
    final server = places.where((e) => e.kind == PlaceKind.server).toList();
    final root = current == null ? null : ops.rootOf(current!);

    Widget item(Place pl) {
      final on = root != null && p.equals(root, pl.path);
      final icon = switch (pl.kind) {
        PlaceKind.drive => Icons.sd_storage_outlined,
        PlaceKind.server => Icons.dns_outlined,
        PlaceKind.computer => Icons.computer,
        PlaceKind.folder => Icons.folder_outlined,
      };
      return Semantics(
        button: true,
        selected: on,
        child: Material(
          color: on ? (c.pro ? c.line : c.ink) : Colors.transparent,
          borderRadius: rad(10),
          child: InkWell(
            borderRadius: rad(10),
            onTap: () => onOpen(pl.path),
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(children: [
                ExcludeSemantics(child: Icon(icon, size: 18, color: on ? (c.pro ? c.accent : c.inkOnInk) : c.soft)),
                const SizedBox(width: 10),
                Expanded(child: Text(pl.name, style: body(14, on && !c.pro ? c.inkOnInk : c.ink, weight: FontWeight.w600))),
              ]),
            ),
          ),
        ),
      );
    }

    return Container(
      width: 240,
      decoration: BoxDecoration(color: c.pro ? c.panel : null, border: Border(right: BorderSide(color: c.line, width: c.pro ? 1 : 2))),
      child: ListView(padding: const EdgeInsets.all(14), children: [
        const MonoLabel('Cards and drives'),
        const SizedBox(height: 6),
        if (drives.isEmpty) Padding(padding: const EdgeInsets.fromLTRB(12, 4, 12, 8), child: Text('Nothing plugged in', style: body(13, c.muted))),
        for (final d in drives) item(d),
        const SizedBox(height: 14),
        const MonoLabel('This computer'),
        const SizedBox(height: 6),
        for (final h in here) item(h),
        if (server.isNotEmpty) ...[
          const SizedBox(height: 14),
          const MonoLabel('Server'),
          const SizedBox(height: 6),
          for (final s in server) item(s),
        ],
        if (!ops.full) ...[
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(borderRadius: rad(10), border: Border.all(color: c.line)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Your footage on the server is in Find my footage, with your code.', style: body(13, c.soft, height: 1.4)),
              if (onFind != null) ...[
                const SizedBox(height: 8),
                ChunkyButton(label: 'Find my footage', height: 38, onPressed: onFind),
              ],
            ]),
          ),
        ],
      ]),
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({required this.label, required this.icon, required this.onTap, this.danger = false});
  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool danger;
  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final on = onTap != null;
    final fg = !on ? c.muted : (danger ? c.danger : c.ink);
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: Semantics(
        button: true,
        enabled: on,
        label: label,
        child: Material(
          color: Colors.transparent,
          shape: RoundedRectangleBorder(borderRadius: rad(10), side: BorderSide(color: on ? c.line : c.lineSoft)),
          child: InkWell(
            borderRadius: rad(10),
            onTap: onTap,
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: ExcludeSemantics(
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icon, size: 17, color: fg),
                  const SizedBox(width: 6),
                  Text(label, maxLines: 1, style: body(13.5, fg, weight: FontWeight.w600)),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ErrorLine extends StatelessWidget {
  const _ErrorLine({required this.text, required this.onClose});
  final String text;
  final VoidCallback onClose;
  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
        decoration: BoxDecoration(borderRadius: rad(10), border: Border.all(color: c.danger)),
        child: Row(children: [
          Icon(Icons.error_outline, size: 18, color: c.danger, semanticLabel: 'Problem'),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: body(14, c.ink))),
          IconButton(onPressed: onClose, icon: Icon(Icons.close, size: 18, color: c.soft, semanticLabel: 'Close')),
        ]),
      ),
    );
  }
}

class _Table extends StatelessWidget {
  const _Table({required this.items, required this.selected, required this.onTap, required this.onOpen});
  final List<FileEntry> items;
  final Set<String> selected;
  final void Function(FileEntry) onTap;
  final void Function(FileEntry) onOpen;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    Widget head(String t, {int flex = 1, TextAlign align = TextAlign.left}) =>
        Expanded(flex: flex, child: Text(t, textAlign: align, style: body(12.5, c.muted, weight: FontWeight.w600)));
    return Container(
      decoration: BoxDecoration(color: c.panel, borderRadius: rad(14), border: c.pro ? c.border() : Border.all(color: c.line, width: 2)),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
          child: Row(children: [
            head('Name', flex: 5),
            head('Kind', flex: 2),
            head('Size', flex: 2, align: TextAlign.right),
            const SizedBox(width: 24),
            head('Changed', flex: 2),
          ]),
        ),
        Divider(height: 1, color: c.line),
        Expanded(
          child: items.isEmpty
              ? Center(child: Text('This folder is empty.', style: body(15, c.muted)))
              : ListView.builder(
                  itemExtent: 44,
                  itemCount: items.length,
                  itemBuilder: (_, i) {
                    final e = items[i];
                    final on = selected.contains(e.path);
                    return Semantics(
                      button: true,
                      selected: on,
                      label: '${e.name}, ${e.kind}${e.isDir ? '' : ', ${formatBytes(e.size)}'}',
                      child: Material(
                        color: on ? c.accentSoft : Colors.transparent,
                        child: InkWell(
                          onTap: () => onTap(e),
                          onDoubleTap: e.isDir ? () => onOpen(e) : null,
                          child: ExcludeSemantics(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16),
                              child: Row(children: [
                                Expanded(
                                  flex: 5,
                                  child: Row(children: [
                                    Icon(e.isDir ? Icons.folder : Icons.insert_drive_file_outlined, size: 18, color: e.isDir ? c.accent : c.soft),
                                    const SizedBox(width: 10),
                                    Expanded(child: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, c.ink, weight: FontWeight.w600))),
                                  ]),
                                ),
                                Expanded(flex: 2, child: Text(e.kind, maxLines: 1, style: body(13.5, c.soft))),
                                Expanded(
                                  flex: 2,
                                  child: Text(e.isDir ? '—' : formatBytes(e.size),
                                      textAlign: TextAlign.right,
                                      style: body(13.5, c.soft).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                                ),
                                const SizedBox(width: 24),
                                Expanded(flex: 2, child: Text(_when(e.modified), maxLines: 1, style: body(13.5, c.soft))),
                              ]),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ]),
    );
  }

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  static String _when(DateTime d) {
    final now = DateTime.now();
    final time = '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    if (d.year == now.year && d.month == now.month && d.day == now.day) return 'Today $time';
    return '${d.day} ${_months[d.month - 1]}${d.year == now.year ? '' : ' ${d.year}'}';
  }
}

// ---------------------------------------------------------------------------
// Dialogs
// ---------------------------------------------------------------------------

/// Asks for a name. Null if cancelled.
Future<String?> askName(BuildContext context, {required String title, required String start, required String button}) {
  return showDialog<String>(context: context, builder: (_) => _NameDialog(title: title, start: start, button: button));
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.title, required this.start, required this.button});
  final String title, start, button;
  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _t = TextEditingController(text: widget.start)
    ..selection = TextSelection(baseOffset: 0, extentOffset: p.basenameWithoutExtension(widget.start).length);
  String? _problem;

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  void _ok() {
    final problem = FileOps.nameProblem(_t.text);
    if (problem != null) {
      setState(() => _problem = problem);
      return;
    }
    Navigator.of(context).pop(_t.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 380,
        child: TextField(
          controller: _t,
          autofocus: true,
          onSubmitted: (_) => _ok(),
          decoration: InputDecoration(errorText: _problem),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: _ok, child: Text(widget.button)),
      ],
    );
  }
}

/// "Delete “Music”?" True only if Delete was pressed.
Future<bool> confirmDelete(BuildContext context, FileOps ops, List<String> paths, {(int, int)? counted}) async {
  final c = HopperColors.of(context);
  final name = paths.length == 1 ? '“${p.basename(paths.first)}”' : '${paths.length} items';
  final (files, bytes) = counted ?? await countFiles(paths);
  final server = paths.any(ops.isOnServer);
  if (!context.mounted) return false;
  final until = FileOps.keptUntil(DateTime.now());
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: Text('Delete $name?'),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$files file${files == 1 ? '' : 's'} · ${formatBytes(bytes)}${server ? ', on the server' : ''}', style: body(14, c.soft)),
          const SizedBox(height: 14),
          if (server) ...[
            Text('It goes to Hopper’s Deleted folder for 30 days', style: body(15, c.ink, weight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text('The server has no Recycle Bin, so Hopper keeps it in _Deleted until ${until.day} ${months[until.month - 1]}. Staff can put it back any time before then.',
                style: body(14, c.soft, height: 1.4)),
          ] else
            Text('It goes to the ${Platform.isWindows ? 'Recycle Bin' : 'Trash'}, so you can still get it back.', style: body(14, c.soft, height: 1.4)),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: c.danger),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text('Delete $name'),
        ),
      ],
    ),
  );
  return ok == true;
}

/// (files, bytes) in these files and folders.
Future<(int, int)> countFiles(List<String> paths) async {
  var files = 0, bytes = 0;
  for (final path in paths) {
    try {
      if (FileSystemEntity.isDirectorySync(path)) {
        await for (final e in Directory(path).list(recursive: true, followLinks: false)) {
          if (e is File && !p.basename(e.path).startsWith('.')) {
            files++;
            try {
              bytes += e.lengthSync();
            } catch (_) {}
          }
        }
      } else if (FileSystemEntity.isFileSync(path)) {
        files++;
        bytes += File(path).lengthSync();
      }
    } catch (_) {}
  }
  return (files, bytes);
}

/// "Copy “2026-12-18 Day 2” to…". Returns the job to start, or null.
Future<MigrateJob?> askCopyTo(BuildContext context, FileOps ops, List<String> sources, {required bool move}) async {
  final counted = await countFiles(sources);
  if (!context.mounted) return null;
  return showDialog<MigrateJob>(
    context: context,
    builder: (_) => _CopyToDialog(ops: ops, sources: sources, move: move, counted: counted),
  );
}

class _CopyToDialog extends StatefulWidget {
  const _CopyToDialog({required this.ops, required this.sources, required this.move, required this.counted});
  final FileOps ops;
  final List<String> sources;
  final bool move;
  final (int, int) counted;
  @override
  State<_CopyToDialog> createState() => _CopyToDialogState();
}

class _CopyToDialogState extends State<_CopyToDialog> {
  late bool _move = widget.move;
  String? _dest;
  (int, int)? _space;

  Future<void> _pick() async {
    final d = await pickFolder(context, widget.ops, title: 'Copy to which folder?');
    if (d == null || !mounted) return;
    setState(() {
      _dest = d;
      _space = null;
    });
    final s = await SystemTools.diskSpace(d);
    if (mounted) setState(() => _space = s);
  }

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final state = AppScope.of(context);
    final (files, bytes) = widget.counted;
    final name = widget.sources.length == 1 ? '“${p.basename(widget.sources.first)}”' : '${widget.sources.length} items';
    final job = _dest == null ? null : MigrateJob(sources: widget.sources, dest: _dest!, move: _move);
    final problem = job == null ? null : Migration.problemWith(job);
    final fits = _space == null || _space!.$2 > bytes;
    return AlertDialog(
      title: Text('${_move ? 'Move' : 'Copy'} $name to…'),
      content: SizedBox(
        width: 460,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${formatBytes(bytes)} · $files file${files == 1 ? '' : 's'}', style: body(14, c.soft)),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
            decoration: BoxDecoration(borderRadius: rad(10), border: Border.all(color: c.line)),
            child: Row(children: [
              Expanded(
                child: Text(_dest == null ? 'Pick a folder' : _pretty(widget.ops, _dest!),
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: body(14, _dest == null ? c.muted : c.ink, weight: FontWeight.w600)),
              ),
              TextButton(onPressed: _pick, child: Text(_dest == null ? 'Choose' : 'Change')),
            ]),
          ),
          const SizedBox(height: 12),
          SegmentedButton<bool>(
            segments: const [ButtonSegment(value: false, label: Text('Copy')), ButtonSegment(value: true, label: Text('Move'))],
            selected: {_move},
            onSelectionChanged: (v) => setState(() => _move = v.first),
          ),
          const SizedBox(height: 8),
          Text(
            _move
                ? 'Move copies everything, checks every file, and only then removes the originals.'
                : 'Copy checks every file. The originals stay where they are.',
            style: body(13, c.soft, height: 1.4),
          ),
          if (_dest != null) ...[
            const SizedBox(height: 12),
            Text(
              problem ??
                  (!fits
                      ? 'Not enough room: ${formatBytes(_space!.$2)} free, needs ${formatBytes(bytes)}.'
                      : _space == null
                          ? 'Checking space…'
                          : 'Fits. ${formatBytes(_space!.$2)} free · ${aboutLeft(state.migrateEstimate(bytes * 2)).replaceFirst(' left', '')}'),
              style: body(14, problem != null || !fits ? c.danger : c.successInk, weight: FontWeight.w600),
            ),
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          onPressed: job == null || problem != null || !fits ? null : () => Navigator.of(context).pop(job),
          child: Text(_move ? 'Move and check' : 'Copy and check'),
        ),
      ],
    );
  }
}

String _pretty(FileOps ops, String path) {
  final root = ops.rootOf(path);
  if (root == null) return path;
  final place = ops.places().where((e) => p.equals(e.path, root)).firstOrNull;
  final rel = p.relative(path, from: root);
  return [place?.name ?? p.basename(root), if (rel != '.') ...p.split(rel)].join(' › ');
}

/// Pick a folder from the places this computer can see. Null if cancelled.
Future<String?> pickFolder(BuildContext context, FileOps ops, {required String title}) {
  return showDialog<String>(context: context, builder: (_) => _PickFolder(ops: ops, title: title));
}

class _PickFolder extends StatefulWidget {
  const _PickFolder({required this.ops, required this.title});
  final FileOps ops;
  final String title;
  @override
  State<_PickFolder> createState() => _PickFolderState();
}

class _PickFolderState extends State<_PickFolder> {
  String? _dir;
  List<FileEntry> _folders = [];

  void _open(String d) {
    try {
      setState(() {
        _dir = d;
        _folders = widget.ops.list(d).where((e) => e.isDir).toList();
      });
    } on FileOpError catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final places = widget.ops.places();
    final root = _dir == null ? null : widget.ops.rootOf(_dir!);
    final atTop = _dir == null || root == null || p.equals(root, _dir!);
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 620,
        height: 380,
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            width: 190,
            child: ListView(children: [
              for (final pl in places)
                ListTile(
                  dense: true,
                  selected: root != null && p.equals(root, pl.path),
                  title: Text(pl.name, style: body(14, c.ink, weight: FontWeight.w600)),
                  onTap: () => _open(pl.path),
                ),
            ]),
          ),
          VerticalDivider(width: 20, color: c.line),
          Expanded(
            child: _dir == null
                ? Center(child: Text('Pick a place on the left.', style: body(14, c.muted)))
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      IconButton(
                        onPressed: atTop ? null : () => _open(p.dirname(_dir!)),
                        icon: Icon(Icons.arrow_upward, semanticLabel: 'Up', color: atTop ? c.muted : c.ink),
                      ),
                      Expanded(child: Text(_pretty(widget.ops, _dir!), maxLines: 1, overflow: TextOverflow.ellipsis, style: body(13.5, c.soft, weight: FontWeight.w600))),
                      TextButton.icon(
                        onPressed: () async {
                          final name = await askName(context, title: 'New folder', start: 'New folder', button: 'Make folder');
                          if (name == null) return;
                          try {
                            _open(widget.ops.newFolder(_dir!, name));
                          } on FileOpError catch (_) {}
                        },
                        icon: const Icon(Icons.create_new_folder_outlined, size: 18),
                        label: const Text('New folder'),
                      ),
                    ]),
                    Expanded(
                      child: _folders.isEmpty
                          ? Center(child: Text('No folders in here.', style: body(14, c.muted)))
                          : ListView(children: [
                              for (final f in _folders)
                                ListTile(
                                  dense: true,
                                  leading: Icon(Icons.folder, color: c.accent, size: 20),
                                  title: Text(f.name, style: body(14, c.ink)),
                                  onTap: () => _open(f.path),
                                ),
                            ]),
                    ),
                  ]),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: _dir == null ? null : () => Navigator.of(context).pop(_dir), child: const Text('Use this folder')),
      ],
    );
  }
}
