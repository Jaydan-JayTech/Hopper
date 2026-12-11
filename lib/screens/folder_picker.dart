import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../app_state.dart';
import '../services/system.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Hopper's own folder picker for room screens. It only shows drives that
/// are plugged in (never the server, the backup or this computer's disk),
/// and you can't go above a drive's top folder.
Future<String?> pickFolderFromDrives(BuildContext context, AppState state) async {
  final drives = await state.pluggedInDrives();
  if (!context.mounted) return null;
  return showDialog<String>(context: context, builder: (_) => _FolderPicker(drives: drives));
}

class _FolderPicker extends StatefulWidget {
  const _FolderPicker({required this.drives});
  final List<Volume> drives;
  @override
  State<_FolderPicker> createState() => _FolderPickerState();
}

class _FolderPickerState extends State<_FolderPicker> {
  Volume? _drive;
  String _dir = '';
  String? _chosen; // a folder inside _dir, or null = _dir itself
  List<String> _folders = [];

  @override
  void initState() {
    super.initState();
    if (widget.drives.isNotEmpty) _open(widget.drives.first, widget.drives.first.path);
  }

  void _open(Volume drive, String dir) {
    // Never leave the drive.
    if (!(p.equals(dir, drive.path) || p.isWithin(drive.path, dir))) return;
    var list = <String>[];
    try {
      list = Directory(dir)
          .listSync(followLinks: false)
          .whereType<Directory>()
          .map((d) => d.path)
          .where((d) {
            final n = p.basename(d);
            return !n.startsWith('.') && !n.startsWith(r'$') && n != 'System Volume Information';
          })
          .toList()
        ..sort((a, b) => p.basename(a).toLowerCase().compareTo(p.basename(b).toLowerCase()));
    } catch (_) {}
    setState(() {
      _drive = drive;
      _dir = dir;
      _chosen = null;
      _folders = list;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final drive = _drive;
    final atTop = drive == null || p.equals(_dir, drive.path);
    final crumb = drive == null ? '' : [drive.name, ...p.split(p.relative(_dir, from: drive.path)).where((x) => x != '.')].join('  /  ');
    final use = _chosen ?? _dir;
    return Dialog(
      backgroundColor: c.bg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: c.ink, width: 3)),
      child: SizedBox(
        width: 860,
        height: 600,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(26, 22, 22, 14),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Pick a folder', style: display(30, c.ink)),
                  Text('Only drives that are plugged in show here. The server and this computer are hidden.', style: body(14, c.soft)),
                ]),
              ),
              ChunkyButton(label: 'Cancel', height: 42, onPressed: () => Navigator.pop(context)),
            ]),
          ),
          Container(height: 2, color: c.ink),
          Expanded(
            child: widget.drives.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(30),
                      child: Text('No drives plugged in. Plug in your USB stick, SSD or phone, then try again.',
                          textAlign: TextAlign.center, style: display(22, c.soft)),
                    ),
                  )
                : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Container(
                      width: 240,
                      color: c.panel,
                      padding: const EdgeInsets.all(14),
                      child: ListView(children: [
                        const MonoLabel('Plugged in'),
                        const SizedBox(height: 8),
                        for (final d in widget.drives)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Material(
                              color: _drive == d ? c.ink : Colors.transparent,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: _drive == d ? c.ink : c.lineSoft, width: 2)),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () => _open(d, d.path),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                                  child: Row(children: [
                                    Icon(Icons.usb, size: 18, color: _drive == d ? c.inkOnInk : c.ink),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(d.name, overflow: TextOverflow.ellipsis, style: body(14, _drive == d ? c.inkOnInk : c.ink, weight: FontWeight.w600)),
                                    ),
                                  ]),
                                ),
                              ),
                            ),
                          ),
                      ]),
                    ),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Container(
                          height: 46,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.lineSoft))),
                          child: Row(children: [
                            IconButton(
                              tooltip: 'Up a folder',
                              onPressed: atTop || drive == null ? null : () => _open(drive, p.dirname(_dir)),
                              icon: const Icon(Icons.arrow_upward, size: 18),
                            ),
                            Expanded(child: Text(crumb, overflow: TextOverflow.ellipsis, style: mono(13, c.soft))),
                          ]),
                        ),
                        Expanded(
                          child: _folders.isEmpty
                              ? Center(child: Text('No folders in here. You can still use this one.', style: body(14, c.muted)))
                              : ListView.builder(
                                  padding: const EdgeInsets.all(10),
                                  itemCount: _folders.length,
                                  itemBuilder: (_, i) {
                                    final f = _folders[i];
                                    final on = _chosen == f;
                                    return Padding(
                                      padding: const EdgeInsets.only(bottom: 4),
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(10),
                                        onTap: () => setState(() => _chosen = on ? null : f),
                                        onDoubleTap: drive == null ? null : () => _open(drive, f),
                                        child: Container(
                                          height: 46,
                                          padding: const EdgeInsets.symmetric(horizontal: 12),
                                          decoration: BoxDecoration(
                                            color: on ? c.accentSoft : null,
                                            borderRadius: BorderRadius.circular(10),
                                            border: Border.all(color: on ? c.ink : Colors.transparent, width: 2),
                                          ),
                                          child: Row(children: [
                                            const Text('📁', style: TextStyle(fontSize: 20)),
                                            const SizedBox(width: 12),
                                            Expanded(child: Text(p.basename(f), overflow: TextOverflow.ellipsis, style: body(15, c.ink, weight: FontWeight.w600))),
                                            if (drive != null)
                                              TextButton(onPressed: () => _open(drive, f), child: const Text('Open')),
                                          ]),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                        ),
                        Container(
                          padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
                          decoration: BoxDecoration(border: Border(top: BorderSide(color: c.lineSoft, width: 2))),
                          child: Row(children: [
                            Expanded(
                              child: Text(
                                drive == null ? '' : 'Use “${p.equals(use, drive.path) ? drive.name : p.basename(use)}”',
                                overflow: TextOverflow.ellipsis,
                                style: body(14, c.soft),
                              ),
                            ),
                            ChunkyButton(
                              label: 'Use this folder',
                              kind: ButtonStyleKind.primary,
                              height: 52,
                              onPressed: drive == null ? null : () => Navigator.pop(context, use),
                            ),
                          ]),
                        ),
                      ]),
                    ),
                  ]),
          ),
        ]),
      ),
    );
  }
}
