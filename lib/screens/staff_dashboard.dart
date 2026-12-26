import 'clear_out_screens.dart';
import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../app_scope.dart';
import '../app_state.dart';
import '../services/server_space.dart';
import '../services/stats_store.dart';
import '../services/system.dart';
import '../services/updater.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/motion.dart';
import 'footage_browser.dart';
import 'settings_dialog.dart';

/// Staff mode: live rooms, today's feed and the trial so far, read from the
/// shared stats folder. Works from any office on the college network.
class StaffDashboard extends StatefulWidget {
  const StaffDashboard({super.key});
  @override
  State<StaffDashboard> createState() => _StaffDashboardState();
}

class _StaffDashboardState extends State<StaffDashboard> {
  Timer? _t;
  List<RoomStatus> _rooms = [];
  List<OffloadRecord> _records = [];
  DateTime? _updated;
  bool _loading = true;
  AppState? _state;
  int _tab = 0; // 0 = live, 1 = footage

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_state == null) {
      _state = AppScope.of(context);
      _refresh();
      _t = Timer.periodic(const Duration(seconds: 5), (_) => _refresh());
    }
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final s = _state;
    if (s == null) return;
    final rooms = await s.stats.readStatuses();
    final records = await s.stats.readRecords();
    if (!mounted) return;
    setState(() {
      _rooms = rooms;
      _records = records;
      _updated = DateTime.now();
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final now = DateTime.now();
    final today = _records.where((r) => r.time.year == now.year && r.time.month == now.month && r.time.day == now.day).toList();

    return Column(children: [
      Container(
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 28),
        color: HopperColors.dark.bg,
        child: Row(children: [
          const LogoMark(),
          const SizedBox(width: 10),
          Text('Hopper', style: display(24, HopperColors.dark.ink)),
          const SizedBox(width: 14),
          Container(
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: c.accent, borderRadius: rad(999)),
            child: Text('STAFF', style: body(13, c.onAccent, weight: FontWeight.w700)),
          ),
          const SizedBox(width: 16),
          _Tab(label: 'Live', on: _tab == 0, onTap: () => setState(() => _tab = 0)),
          const SizedBox(width: 4),
          _Tab(label: 'Footage', on: _tab == 1, onTap: () => setState(() => _tab = 1)),
          const SizedBox(width: 18),
          Expanded(
            child: Text(
              state.stats.enabled
                  ? 'Reading ${state.settings.statsFolder}${_updated == null ? '' : ' · updated ${twoDigits(_updated!.hour)}:${twoDigits(_updated!.minute)}:${twoDigits(_updated!.second)}'}'
                  : 'No stats folder set yet',
              overflow: TextOverflow.ellipsis,
              style: mono(12, HopperColors.dark.muted),
            ),
          ),
          if (state.updater.available != null) ...[
            Text('Update ${state.updater.available!.version} ready', style: body(13, c.accent, weight: FontWeight.w700)),
            const SizedBox(width: 12),
          ],
          _DarkButton(
            label: 'Settings',
            onTap: () async {
              await showDialog<void>(
                context: context,
                barrierDismissible: false,
                builder: (_) => SettingsDialog(settings: state.settings, updater: state.updater, ffmpeg: state.ffmpeg),
              );
              state.onSettingsChanged();
              _refresh();
            },
          ),
          const SizedBox(width: 10),
          _DarkButton(label: 'Files', onTap: () => state.openTool('files')),
          const SizedBox(width: 10),
          _DarkButton(label: 'Migrate', onTap: () => state.openTool('migrate')),
          if (state.isRoom) ...[
            const SizedBox(width: 10),
            _DarkButton(label: 'Pro offload', onTap: () => state.setShowDashboard(false)),
            const SizedBox(width: 10),
            _DarkButton(label: 'Lock (back to room)', onTap: state.lockStaff),
          ],
        ]),
      ),
      Expanded(
        child: _tab == 1
            ? FootageBrowser(state: state, records: _records)
            : !state.stats.enabled
            ? _NoFolder(state: state)
            : _loading
                ? Center(child: CircularProgressIndicator(color: c.accent))
                : Padding(
                    padding: const EdgeInsets.fromLTRB(36, 26, 36, 28),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                        Text('Rooms right now', style: display(30, c.ink)),
                        const Spacer(),
                        Text('${_rooms.length} room${_rooms.length == 1 ? '' : 's'} reporting', style: body(13, c.muted)),
                      ]),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 176,
                        child: _rooms.isEmpty
                            ? Container(
                                alignment: Alignment.center,
                                decoration: BoxDecoration(borderRadius: rad(16), border: Border.all(color: c.line, width: 2)),
                                child: Text('No room computers have reported yet. Set them to Room screen with this same stats folder.',
                                    textAlign: TextAlign.center, style: body(15, c.muted)),
                              )
                            : ListView.separated(
                                scrollDirection: Axis.horizontal,
                                itemCount: _rooms.length,
                                separatorBuilder: (_, __) => const SizedBox(width: 16),
                                itemBuilder: (context, i) => SizedBox(width: 380, child: _RoomCard(status: _rooms[i])),
                              ),
                      ),
                      const SizedBox(height: 22),
                      Expanded(
                        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                              if (state.clearPolicy.on) ...[
                                ConstrainedBox(
                                  constraints: const BoxConstraints(maxHeight: 280),
                                  child: const SingleChildScrollView(child: ClearOutWeek()),
                                ),
                                const SizedBox(height: 14),
                              ],
                              Expanded(child: _Feed(records: today)),
                            ]),
                          ),
                          const SizedBox(width: 22),
                          SizedBox(
                            width: 420,
                            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                              _SpacePanel(state: state, records: _records),
                              const SizedBox(height: 14),
                              Expanded(child: _TrialPanel(records: _records)),
                            ]),
                          ),
                        ]),
                      ),
                    ]),
                  ),
      ),
    ]);
  }
}

class _Tab extends StatelessWidget {
  const _Tab({required this.label, required this.on, required this.onTap});
  final String label;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    const d = HopperColors.dark;
    return Material(
      color: on ? d.ink : Colors.transparent,
      borderRadius: rad(8),
      child: InkWell(
        borderRadius: rad(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Text(label, style: body(14, on ? d.bg : d.soft, weight: FontWeight.w600)),
        ),
      ),
    );
  }
}

class _DarkButton extends StatelessWidget {
  const _DarkButton({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    const d = HopperColors.dark;
    return Material(
      color: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: rad(10), side: BorderSide(color: d.ink, width: 2)),
      child: InkWell(
        borderRadius: rad(10),
        onTap: onTap,
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          child: Text(label, style: body(14, d.ink, weight: FontWeight.w600)),
        ),
      ),
    );
  }
}

class _NoFolder extends StatelessWidget {
  const _NoFolder({required this.state});
  final AppState state;
  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Point Hopper at the stats folder', style: display(36, c.ink)),
          const SizedBox(height: 10),
          Text(
            'Room computers write a small file there every few seconds (codes, sizes and status, never names). '
            'Pick the same staff-only folder on the college server that the rooms use, e.g. \\\\server\\Hopper\\Stats.',
            style: body(16, c.soft, height: 1.5),
          ),
          const SizedBox(height: 24),
          ChunkyButton(
            label: 'Choose the stats folder',
            icon: Icons.folder_open_outlined,
            kind: ButtonStyleKind.primary,
            height: 56,
            onPressed: () async {
              final path = await getDirectoryPath(confirmButtonText: 'Use this folder');
              if (path != null) state.settings.update((s) => s.statsFolder = path);
            },
          ),
        ]),
      ),
    );
  }
}

class _RoomCard extends StatelessWidget {
  const _RoomCard({required this.status});
  final RoomStatus status;
  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final off = status.offline;
    final copying = !off && status.state == 'copying';
    final (tag, tagBg, tagFg) = off
        ? ('OFFLINE', c.bg, c.soft)
        : switch (status.state) {
            'copying' => ('COPYING', c.accentSoft, c.ink),
            'finished' => ('FINISHED', c.successSoft, c.successInk),
            'in use' => ('IN USE', c.warnBg, c.warnInk),
            _ => ('READY', c.successSoft, c.successInk),
          };
    final big = off ? '—' : copying ? '${(status.progress * 100).floor()}%' : status.state == 'idle' ? 'Idle' : status.state == 'in use' ? 'In use' : 'Done';
    final u = status.updated;
    final line = off
        ? 'Not heard from since ${twoDigits(u.hour)}:${twoDigits(u.minute)}. Computer off or asleep?'
        : [if (status.code.isNotEmpty) status.code, if (status.detail.isNotEmpty) status.detail, 'v${status.version}'].join(' · ');
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      decoration: BoxDecoration(
        color: c.panel,
        borderRadius: rad(16),
        border: off ? Border.all(color: c.line, width: 2) : c.border(2),
        boxShadow: copying ? [BoxShadow(color: c.accent, offset: const Offset(5, 5))] : null,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(status.room, overflow: TextOverflow.ellipsis, style: display(20, c.ink))),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: tagBg, borderRadius: rad(999)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (copying) PulseDot(color: c.accent, size: 8) else Text('● ', style: body(12, tagFg, weight: FontWeight.w700)),
              Text(tag, style: body(12, tagFg, weight: FontWeight.w700)),
            ]),
          ),
        ]),
        const SizedBox(height: 8),
        Text(big, style: display(44, off ? c.muted : c.ink, height: 1)),
        const SizedBox(height: 10),
        if (copying)
          ShimmerBar(fraction: status.progress, color: c.ink, height: 16)
        else
          const SizedBox(height: 16),
        const Spacer(),
        if (status.held.isNotEmpty)
          // The card is a fixed height: the waiting-for-server note takes the
          // place of the usual line, as it matters more.
          Text(
            '⚠ ${status.held.length} shoot${status.held.length == 1 ? '' : 's'} waiting for the server: ${status.held.join(', ')}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: body(13, c.warnInk, weight: FontWeight.w700),
          )
        else
          Text(line, maxLines: 2, overflow: TextOverflow.ellipsis, style: body(13, c.soft)),
      ]),
    );
  }
}

class _Feed extends StatelessWidget {
  const _Feed({required this.records});
  final List<OffloadRecord> records;
  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return Container(
      decoration: BoxDecoration(color: c.panel, borderRadius: rad(14), border: c.border(2)),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
          decoration: BoxDecoration(border: Border(bottom: c.side(2))),
          child: Row(children: [
            Expanded(child: Text('What’s happened today', style: display(20, c.ink))),
            Text('${records.length} offload${records.length == 1 ? '' : 's'}', style: body(13, c.muted)),
          ]),
        ),
        Expanded(
          child: records.isEmpty
              ? Center(child: Text('Nothing yet today', style: body(15, c.muted)))
              : ListView.builder(
                  itemCount: records.length,
                  itemExtent: 52,
                  itemBuilder: (context, i) {
                    final r = records[i];
                    final problem = r.failed > 0;
                    final warn = r.warnings.isNotEmpty;
                    final dot = problem ? c.danger : warn ? const Color(0xFFFFC94D) : c.success;
                    final what = problem
                        ? 'had a problem, cards NOT safe'
                        : warn
                            ? r.warnings.first
                            : '${r.files} files · ${formatBytes(r.bytes)} · safe to format';
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      decoration: BoxDecoration(border: Border(top: BorderSide(color: c.lineSoft))),
                      child: Row(children: [
                        SizedBox(width: 50, child: Text('${twoDigits(r.time.hour)}:${twoDigits(r.time.minute)}', style: mono(13, c.ink))),
                        Container(width: 10, height: 10, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text.rich(
                            TextSpan(children: [
                              TextSpan(text: '${r.room} · ${r.code.isEmpty ? r.preset : r.code}', style: body(14, c.ink, weight: FontWeight.w600)),
                              TextSpan(text: '  ${r.course.isEmpty ? '' : '${r.course} · '}${r.preset} · $what', style: body(14, c.soft)),
                            ]),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (r.easy != null) Text(r.easy! ? '👍' : '👎', style: const TextStyle(fontSize: 16)),
                      ]),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}

/// How full the footage drive is, and roughly when it'll be full.
class _SpacePanel extends StatelessWidget {
  const _SpacePanel({required this.state, required this.records});
  final AppState state;
  final List<OffloadRecord> records;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final space = state.mainSpace;
    if (space == null || space.$2 <= 0) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: c.panel, borderRadius: rad(16), border: c.border(2)),
        child: Text(state.settings.mainDestination.isEmpty ? 'No footage folder set on this computer.' : 'Checking how much space is left…',
            style: body(14, c.muted)),
      );
    }
    final f = spaceForecast(free: space.$1, total: space.$2, records: records, now: DateTime.now());
    final full = spaceIsGettingFull(space.$1, space.$2);
    final pct = (f.used * 100).round();
    final weeks = f.weeksLeft;
    return Semantics(
      container: true,
      label: 'Footage drive ${formatBytes(space.$1)} free, $pct percent used${full ? ', getting full' : ''}',
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: c.panel, borderRadius: rad(16), border: c.border(2)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text('Footage drive', style: body(13, c.muted, weight: FontWeight.w600))),
            if (full)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: c.warnBg, borderRadius: rad(999)),
                child: Text('! Getting full', style: body(12, c.warnInk, weight: FontWeight.w700)),
              ),
          ]),
          const SizedBox(height: 4),
          Text('${formatBytes(space.$1)} free of ${formatBytes(space.$2)}', style: display(22, c.ink)),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: rad(9),
            child: LinearProgressIndicator(value: f.used, minHeight: 8, backgroundColor: c.lineSoft, color: full ? c.danger : c.success),
          ),
          const SizedBox(height: 6),
          Text(
            weeks == null
                ? '$pct% used · nothing copied in the last 4 weeks'
                : '$pct% used · about ${formatBytes(f.weeklyBytes)} a week · full in about $weeks week${weeks == 1 ? '' : 's'}',
            style: body(12, c.soft),
          ),
          if (f.biggest.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('Biggest lately: ${f.biggest.map((b) => '${b.$1} ${formatBytes(b.$2)}').join(' · ')}',
                overflow: TextOverflow.ellipsis, maxLines: 2, style: body(12, c.muted)),
          ],
        ]),
      ),
    );
  }
}

class _TrialPanel extends StatelessWidget {
  const _TrialPanel({required this.records});
  final List<OffloadRecord> records;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final lost = records.fold(0, (a, r) => a + r.failed);
    final fb = records.where((r) => r.easy != null).toList();
    final easyPct = fb.isEmpty ? null : (fb.where((r) => r.easy!).length * 100 / fb.length).round();
    // Offloads per day for the last 8 days that had any
    final byDay = <DateTime, int>{};
    for (final r in records) {
      final d = DateTime(r.time.year, r.time.month, r.time.day);
      byDay[d] = (byDay[d] ?? 0) + 1;
    }
    final days = byDay.keys.toList()..sort();
    final last = days.length > 8 ? days.sublist(days.length - 8) : days;
    final maxN = last.isEmpty ? 1 : last.map((d) => byDay[d]!).reduce((a, b) => a > b ? a : b);
    final since = records.isEmpty ? null : records.last.time;

    Widget mini(String v, String l) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(color: c.bg, borderRadius: rad(10)),
            child: Column(children: [
              Text(v, style: display(22, c.ink)),
              Text(l, style: body(12, c.soft)),
            ]),
          ),
        );

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
      decoration: BoxDecoration(color: c.panel, borderRadius: rad(14), border: c.border(2)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('Trial so far', style: display(20, c.ink))),
          if (since != null) Text('since ${twoDigits(since.day)}/${twoDigits(since.month)}', style: body(13, c.muted)),
        ]),
        const SizedBox(height: 10),
        Expanded(
          child: last.isEmpty
              ? Center(child: Text('No offloads yet', style: body(14, c.muted)))
              : Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  for (var i = 0; i < last.length; i++) ...[
                    if (i > 0) const SizedBox(width: 10),
                    Expanded(
                      child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                        Text('${byDay[last[i]]}', style: mono(11, c.ink)),
                        const SizedBox(height: 4),
                        Flexible(
                          child: FractionallySizedBox(
                            heightFactor: byDay[last[i]]! / maxN,
                            child: Container(
                              decoration: BoxDecoration(
                                color: i == last.length - 1 ? c.accent : c.ink,
                                borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                                border: c.border(2),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text('${last[i].day}', style: body(11, c.muted)),
                      ]),
                    ),
                  ],
                ]),
        ),
        const SizedBox(height: 12),
        Row(children: [
          mini('${records.length}', 'offloads'),
          const SizedBox(width: 8),
          mini('$lost', 'problems'),
          const SizedBox(width: 8),
          mini(easyPct == null ? '—' : '$easyPct%', 'said “easy”'),
        ]),
        const SizedBox(height: 12),
        ChunkyButton(
          label: 'Export trial report (PDF)',
          icon: Icons.picture_as_pdf_outlined,
          kind: ButtonStyleKind.primary,
          height: 48,
          expand: true,
          onPressed: records.isEmpty ? null : () => _export(context, records),
        ),
      ]),
    );
  }

  Future<void> _export(BuildContext context, List<OffloadRecord> records) async {
    final now = DateTime.now();
    final loc = await getSaveLocation(
      suggestedName: 'Hopper trial report ${now.year}-${twoDigits(now.month)}-${twoDigits(now.day)}.pdf',
      acceptedTypeGroups: const [XTypeGroup(label: 'PDF', extensions: ['pdf'])],
    );
    if (loc == null) return;
    final bytes = await buildTrialReport(records);
    final path = loc.path.toLowerCase().endsWith('.pdf') ? loc.path : '${loc.path}.pdf';
    await File(path).writeAsBytes(bytes);
    await SystemTools.openFile(path);
  }
}

/// A one-page-plus summary for managers: totals, by preset, by course,
/// problems found, feedback, then every offload (codes only, no names).
Future<List<int>> buildTrialReport(List<OffloadRecord> records) async {
  final doc = pw.Document(title: 'Hopper trial report', author: 'Hopper');
  const ink = PdfColor.fromInt(0xFF16130F);
  const muted = PdfColor.fromInt(0xFF6B6358);
  const orange = PdfColor.fromInt(0xFFFF6B2C);
  final sorted = [...records]..sort((a, b) => a.time.compareTo(b.time));
  final first = sorted.first.time;
  final last = sorted.last.time;
  final bytes = records.fold(0, (a, r) => a + r.bytes);
  final files = records.fold(0, (a, r) => a + r.files);
  final problems = records.where((r) => r.failed > 0).length;
  final warned = records.where((r) => r.warnings.isNotEmpty).length;
  final fb = records.where((r) => r.easy != null).toList();
  final easy = fb.where((r) => r.easy!).length;
  final avgSecs = records.isEmpty ? 0 : records.fold(0, (a, r) => a + r.seconds) ~/ records.length;

  Map<String, int> countBy(String Function(OffloadRecord) key) {
    final m = <String, int>{};
    for (final r in records) {
      final k = key(r).isEmpty ? '(not given)' : key(r);
      m[k] = (m[k] ?? 0) + 1;
    }
    return Map.fromEntries(m.entries.toList()..sort((a, b) => b.value.compareTo(a.value)));
  }

  final warnCounts = <String, int>{};
  for (final r in records) {
    for (final w in r.warnings) {
      final k = w.replaceAll(RegExp(r'\d+'), 'N');
      warnCounts[k] = (warnCounts[k] ?? 0) + 1;
    }
  }

  String d(DateTime t) => '${twoDigits(t.day)}/${twoDigits(t.month)}/${t.year}';

  pw.Widget stat(String label, String value) => pw.Expanded(
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text(label, style: const pw.TextStyle(fontSize: 8, color: muted)),
          pw.Text(value, style: const pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold, color: ink)),
        ]),
      );

  pw.Widget table(String title, Map<String, int> m) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Text(title, style: const pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: ink)),
        pw.SizedBox(height: 4),
        for (final e in m.entries.take(10))
          pw.Row(children: [
            pw.Expanded(child: pw.Text(e.key, style: const pw.TextStyle(fontSize: 9, color: ink))),
            pw.Text('${e.value}', style: const pw.TextStyle(fontSize: 9, color: ink)),
          ]),
      ]);

  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(36),
    build: (ctx) => [
      pw.Text('HOPPER · TRIAL REPORT', style: const pw.TextStyle(fontSize: 9, color: muted, letterSpacing: 1)),
      pw.SizedBox(height: 4),
      pw.Text('Media ingest trial: ${d(first)} to ${d(last)}', style: const pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold, color: ink)),
      pw.SizedBox(height: 4),
      pw.Text('Anonymous: shoot codes and numbers only. No names, logins or footage are stored.',
          style: const pw.TextStyle(fontSize: 9, color: muted)),
      pw.SizedBox(height: 16),
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(vertical: 10),
        decoration: const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: muted, width: 0.5), bottom: pw.BorderSide(color: muted, width: 0.5))),
        child: pw.Row(children: [
          stat('OFFLOADS', '${records.length}'),
          stat('FILES', '$files'),
          stat('FOOTAGE', formatBytes(bytes)),
          stat('AVG TIME', formatDuration(Duration(seconds: avgSecs))),
          stat('PROBLEMS', '$problems'),
          stat('SAID EASY', fb.isEmpty ? '—' : '${(easy * 100 / fb.length).round()}% of ${fb.length}'),
        ]),
      ),
      pw.SizedBox(height: 16),
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(child: table('By type of shoot', countBy((r) => r.preset))),
        pw.SizedBox(width: 20),
        pw.Expanded(child: table('By course', countBy((r) => r.course))),
        pw.SizedBox(width: 20),
        pw.Expanded(child: table('By room', countBy((r) => r.room))),
      ]),
      pw.SizedBox(height: 16),
      pw.Text('Things the health check caught ($warned offloads)', style: const pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: ink)),
      pw.SizedBox(height: 4),
      if (warnCounts.isEmpty) pw.Text('Nothing flagged.', style: const pw.TextStyle(fontSize: 9, color: ink)),
      for (final e in warnCounts.entries) pw.Text('${e.value} ×  ${e.key}', style: const pw.TextStyle(fontSize: 9, color: orange)),
      pw.SizedBox(height: 16),
      pw.TableHelper.fromTextArray(
        headers: ['When', 'Room', 'Code', 'Course', 'Type', 'Files', 'Size', 'Result', 'Feedback'],
        data: [
          for (final r in sorted.reversed)
            [
              '${d(r.time)} ${twoDigits(r.time.hour)}:${twoDigits(r.time.minute)}',
              r.room,
              r.code,
              r.course,
              r.preset,
              '${r.files}',
              formatBytes(r.bytes),
              r.failed > 0 ? 'Problem' : (r.safe ? 'Safe' : 'Copied'),
              r.easy == null ? '' : (r.easy! ? 'Easy' : 'Confusing'),
            ],
        ],
        headerStyle: const pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
        headerDecoration: const pw.BoxDecoration(color: ink),
        cellStyle: const pw.TextStyle(fontSize: 7, color: ink),
        cellAlignment: pw.Alignment.centerLeft,
      ),
    ],
  ));
  return doc.save();
}

/// Small "Hopper version" footer used by staff mode.
String get staffVersionText => 'Hopper $appVersion';
