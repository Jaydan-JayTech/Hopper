import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../app_scope.dart';
import '../app_state.dart';
import '../models.dart';
import '../services/planner.dart';
import '../services/system.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/top_bar.dart';
import 'settings_dialog.dart';
import 'update_dialog.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _shortDate(DateTime d) => '${twoDigits(d.day)} ${_months[d.month - 1]}';

Future<String?> pickFolder(String title) => getDirectoryPath(confirmButtonText: title);

class SetupScreen extends StatelessWidget {
  const SetupScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final settings = state.settings;
    final c = HopperColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(children: [
      HopperTopBar(
        middle: Segmented<bool>(
          options: const [(true, 'Easy'), (false, 'Pro')],
          value: settings.easyMode,
          onChanged: (v) => settings.update((s) => s.easyMode = v),
        ),
        trailing: [
          if (state.message != null)
            Text(state.message!, style: mono(13, c.muted)),
          if (state.isRoom && state.staffUnlocked) ...[
            ChunkyButton(label: 'Dashboard', height: 44, onPressed: () => state.setShowDashboard(true)),
            ChunkyButton(label: 'Lock (back to room)', height: 44, kind: ButtonStyleKind.dark, onPressed: state.lockStaff),
          ],
          if (state.updater.available != null)
            ChunkyButton(
              label: 'Update ${state.updater.available!.version}',
              icon: Icons.system_update_alt,
              kind: ButtonStyleKind.primary,
              height: 44,
              onPressed: () => showUpdateDialog(context, state.updater),
            ),
          SquareIconButton(
            icon: isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            tooltip: isDark ? 'Switch to light mode' : 'Switch to dark mode',
            onPressed: () => settings.update((s) => s.themeMode = isDark ? ThemeMode.light : ThemeMode.dark),
          ),
          SquareIconButton(
            icon: Icons.tune,
            tooltip: 'Settings',
            onPressed: () async {
              await showDialog<void>(
                context: context,
                barrierDismissible: false,
                builder: (_) => SettingsDialog(settings: settings, updater: state.updater, ffmpeg: state.ffmpeg),
              );
              state.onSettingsChanged();
            },
          ),
        ],
      ),
      Expanded(child: settings.easyMode ? const _EasyView() : const _ProView()),
    ]);
  }
}

// =====================================================================
// PRO
// =====================================================================

class _ProView extends StatelessWidget {
  const _ProView();

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        width: 248,
        decoration: BoxDecoration(border: Border(right: BorderSide(color: c.ink, width: 2))),
        child: const _CardsRail(),
      ),
      const Expanded(child: _ClipsArea()),
      Container(
        width: 392,
        decoration: BoxDecoration(color: c.panel, border: Border(left: BorderSide(color: c.ink, width: 2))),
        child: const _DestinationPanel(),
      ),
    ]);
  }
}

class _CardsRail extends StatelessWidget {
  const _CardsRail();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final sel = state.selected;
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        MonoLabel('Cards plugged in · ${state.cards.length}'),
        const SizedBox(height: 12),
        Expanded(
          child: ListView.separated(
            itemCount: state.cards.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, i) => _CardButton(card: state.cards[i], selected: state.cards[i] == sel),
          ),
        ),
        if (sel != null && sel.safeToFormat) ...[
          DottedNote(
            child: Text.rich(TextSpan(children: [
              TextSpan(text: 'Card memory: ', style: body(13, c.ink, weight: FontWeight.w700)),
              TextSpan(text: 'everything on this card was copied and checked before. Safe to format.', style: body(13, c.soft, height: 1.4)),
            ])),
          ),
          const SizedBox(height: 12),
        ],
        ChunkyButton(
          label: 'Add a folder',
          icon: Icons.create_new_folder_outlined,
          kind: ButtonStyleKind.quiet,
          height: 44,
          expand: true,
          onPressed: () async {
            final path = await pickFolder('Use this folder');
            if (path != null) await state.addFolderAsCard(path);
          },
        ),
      ]),
    );
  }
}

class DottedNote extends StatelessWidget {
  const DottedNote({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.line, width: 2),
      ),
      child: child,
    );
  }
}

class _CardButton extends StatelessWidget {
  const _CardButton({required this.card, required this.selected});
  final SourceCard card;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final dot = card.scanning
        ? c.line
        : card.safeToFormat
            ? c.success
            : c.accent;
    final meta = card.scanning
        ? 'reading card…'
        : card.safeToFormat
            ? 'already offloaded'
            : '${card.files.length} files · ${formatBytes(card.mediaBytes)}';
    final sub = [
      card.isManualFolder ? 'Folder' : card.volumeName,
      if (card.totalBytes != null && !card.isManualFolder) formatBytes(card.totalBytes!),
    ].join(' · ');
    return Material(
      color: selected ? c.panel : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: selected ? c.ink : c.line, width: 2),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => state.selectCard(card),
        child: Container(
          decoration: selected
              ? BoxDecoration(color: selected ? c.panel : Colors.transparent, borderRadius: BorderRadius.circular(12), boxShadow: [BoxShadow(color: c.accent, offset: const Offset(3, 3))])
              : null,
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(card.cameraName, overflow: TextOverflow.ellipsis, style: display(17, c.ink))),
              Container(width: 10, height: 10, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
            ]),
            const SizedBox(height: 4),
            Text(sub, overflow: TextOverflow.ellipsis, style: body(13, c.soft)),
            const SizedBox(height: 2),
            Text(meta, style: mono(12, c.muted)),
          ]),
        ),
      ),
    );
  }
}

class _ClipsArea extends StatelessWidget {
  const _ClipsArea();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final card = state.selected;
    if (card == null) return const _NoCard();

    final shot = card.firstShot == null
        ? ''
        : card.firstShot!.day == card.lastShot!.day && card.firstShot!.month == card.lastShot!.month
            ? 'Shot ${_shortDate(card.firstShot!)}'
            : 'Shot ${_shortDate(card.firstShot!)} – ${_shortDate(card.lastShot!)}';
    final found = card.isManualFolder ? 'Folder added by hand' : '${card.brand} found automatically';

    const filters = [
      (ClipFilter.all, 'All'),
      (ClipFilter.video, 'Video'),
      (ClipFilter.raw, 'Photos RAW'),
      (ClipFilter.jpeg, 'Photos JPEG'),
      (ClipFilter.audio, 'Audio'),
      (ClipFilter.already, 'Already copied'),
    ];
    final files = state.visibleFiles;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${card.cameraName} · ${card.volumeName}',
                  overflow: TextOverflow.ellipsis, style: display(30, c.ink)),
              const SizedBox(height: 4),
              Text([if (shot.isNotEmpty) shot, found].join(' · '), style: body(14, c.muted)),
            ]),
          ),
          const SizedBox(width: 12),
          if (card.isManualFolder)
            ChunkyButton(label: 'Remove', height: 40, onPressed: () => state.removeManual(card))
          else
            ChunkyButton(
              label: 'Eject',
              icon: Icons.eject_outlined,
              height: 40,
              onPressed: () async {
                final err = await state.ejectCard(card);
                if (err != null && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
                }
              },
            ),
          const SizedBox(width: 10),
          ChunkyButton(
            label: state.allVisibleSelected ? 'Select none' : 'Select all',
            height: 40,
            onPressed: card.scanning ? null : () => state.selectVisible(!state.allVisibleSelected),
          ),
        ]),
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (f, label) in filters)
            if (f == ClipFilter.all || state.filterCount(f) > 0)
              _FilterChip(
                label: '$label ${state.filterCount(f)}',
                selected: state.filter == f,
                onTap: () => state.setFilter(f),
              ),
        ]),
        const SizedBox(height: 16),
        Expanded(
          child: card.scanning
              ? Center(child: Text('Reading the card…', style: display(22, c.muted)))
              : files.isEmpty
                  ? Center(child: Text('Nothing here', style: display(22, c.muted)))
                  : GridView.builder(
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 210,
                        mainAxisSpacing: 14,
                        crossAxisSpacing: 14,
                        childAspectRatio: 1.02,
                      ),
                      itemCount: files.length,
                      itemBuilder: (context, i) => _ClipTile(file: files[i], index: i),
                    ),
        ),
        if (card.files.any((f) => f.alreadyCopied)) ...[
          const SizedBox(height: 10),
          Text('Faded files are already in the project, so Hopper skips them.', style: body(13, c.muted)),
        ],
      ]),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return Material(
      color: selected ? c.ink : c.panel,
      shape: StadiumBorder(side: BorderSide(color: selected ? c.ink : c.line, width: 2)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          child: Text(label, style: body(13, selected ? c.inkOnInk : c.ink, weight: FontWeight.w600)),
        ),
      ),
    );
  }
}

class _ClipTile extends StatelessWidget {
  const _ClipTile({required this.file, required this.index});
  final MediaFile file;
  final int index;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    final on = file.selected;
    final border = on ? c.ink : c.line;
    final icon = switch (file.kind) {
      MediaKind.video => Icons.videocam_outlined,
      MediaKind.raw => Icons.camera_outlined,
      MediaKind.jpeg => Icons.image_outlined,
      MediaKind.audio => Icons.graphic_eq,
      MediaKind.sidecar => Icons.description_outlined,
    };
    final placeholder = Container(
      color: c.tints[index % c.tints.length],
      alignment: Alignment.center,
      child: Icon(icon, size: 30, color: c.ink.withValues(alpha: 0.55)),
    );
    final badge = file.duration ?? file.extension;
    final info = file.alreadyCopied ? 'Already in project' : (file.details ?? file.kind.label);

    return Opacity(
      opacity: file.alreadyCopied ? 0.45 : 1,
      child: Material(
        color: c.panel,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: border, width: 2)),
        child: InkWell(
          onTap: () => state.toggleFile(file),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: border, width: 2))),
                child: Stack(fit: StackFit.expand, children: [
                  if (file.thumbnailPath != null)
                    Image.file(
                      File(file.thumbnailPath!),
                      fit: BoxFit.cover,
                      cacheWidth: 360,
                      errorBuilder: (_, __, ___) => placeholder,
                    )
                  else
                    placeholder,
                  Positioned(
                    left: 8,
                    top: 8,
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: on ? c.ink : c.panel,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: c.ink, width: 2),
                      ),
                      child: on ? Icon(Icons.check, size: 14, color: c.inkOnInk) : null,
                    ),
                  ),
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(color: c.ink, borderRadius: BorderRadius.circular(4)),
                      child: Text(badge, style: mono(11, c.inkOnInk)),
                    ),
                  ),
                ]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(file.name, overflow: TextOverflow.ellipsis, style: mono(13, c.ink, weight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(info, overflow: TextOverflow.ellipsis, style: body(12, c.muted)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _NoCard extends StatelessWidget {
  const _NoCard();
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final c = HopperColors.of(context);
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.sd_card_outlined, size: 72, color: c.ink),
        const SizedBox(height: 16),
        Text('Plug in a camera card', style: display(34, c.ink)),
        const SizedBox(height: 8),
        Text('Hopper finds it by itself. Any camera works.', style: body(16, c.muted)),
        const SizedBox(height: 24),
        ChunkyButton(
          label: 'Or choose a folder',
          icon: Icons.folder_open_outlined,
          onPressed: () async {
            final path = await pickFolder('Use this folder');
            if (path != null) await state.addFolderAsCard(path);
          },
        ),
      ]),
    );
  }
}

// ---------- Right panel ----------

class _DestinationPanel extends StatefulWidget {
  const _DestinationPanel();
  @override
  State<_DestinationPanel> createState() => _DestinationPanelState();
}

class _DestinationPanelState extends State<_DestinationPanel> {
  TextEditingController? _nameC;
  TextEditingController get _name => _nameC!;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _nameC ??= TextEditingController(text: AppScope.of(context).projectName);
  }

  @override
  void dispose() {
    _nameC?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.settings;
    final c = HopperColors.of(context);
    final card = state.selected;
    final hasFfmpeg = SystemTools.ffmpeg != null;
    final example = '${state.projectFolderName.replaceFirst(RegExp(r'^\d\d-\d\d-\d{4}\s*'), '').replaceAll(' ', '')}_D${state.day}_001';

    return Column(children: [
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const MonoLabel('Where it goes'),
            const SizedBox(height: 14),
            Segmented<ProjectMode>(
              options: const [(ProjectMode.newProject, 'New project'), (ProjectMode.existing, 'Add to existing')],
              value: state.projectMode,
              onChanged: state.setProjectMode,
              pill: false,
              height: 42,
              expand: true,
            ),
            const SizedBox(height: 14),
            if (state.projectMode == ProjectMode.newProject)
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(
                  child: HopperTextField(
                    controller: _name,
                    label: 'Project',
                    hint: 'e.g. Open Day',
                    onChanged: state.setProjectName,
                  ),
                ),
                const SizedBox(width: 10),
                _DayStepper(day: state.day, onChanged: state.setDay),
              ])
            else
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(
                  child: _PickRow(
                    label: 'Project folder',
                    value: state.existingProjectPath.isEmpty ? null : p.basename(state.existingProjectPath),
                    tooltip: state.existingProjectPath,
                    empty: 'Choose project…',
                    onPick: () async {
                      final path = await pickFolder('Add to this project');
                      if (path != null) state.setExistingProject(path);
                    },
                  ),
                ),
                const SizedBox(width: 10),
                _DayStepper(day: state.day, onChanged: state.setDay),
              ]),
            if (card != null) ...[
              const SizedBox(height: 12),
              _CameraNameField(key: ValueKey(card.path), card: card, onChanged: state.setCameraName),
            ],
            const SizedBox(height: 14),
            _FolderPreview(state: state),
            const SizedBox(height: 14),
            if (state.projectMode == ProjectMode.newProject)
              _DriveRow(
                tag: 'MAIN',
                tagBg: c.ink,
                tagFg: c.inkOnInk,
                name: s.mainDestination.isEmpty ? null : p.basename(s.mainDestination),
                path: s.mainDestination,
                free: state.mainSpace?.$2,
                empty: 'Choose where to save…',
                onPick: () async {
                  final path = await pickFolder('Save projects here');
                  if (path != null) state.setMainDestination(path);
                },
              ),
            if (state.projectMode == ProjectMode.newProject) const SizedBox(height: 8),
            _DriveRow(
              tag: 'BACKUP',
              tagBg: c.accent,
              tagFg: c.onAccent,
              name: s.backupDestination.isEmpty ? null : p.basename(s.backupDestination),
              path: s.backupDestination,
              free: state.backupSpace?.$2,
              empty: 'Add a backup drive (optional)',
              enabled: state.useBackup,
              onToggle: s.backupDestination.isEmpty ? null : state.setUseBackup,
              onPick: () async {
                final path = await pickFolder('Back up projects here');
                if (path != null) state.setBackupDestination(path);
              },
            ),
            const SizedBox(height: 10),
            ToggleRow(
              label: 'Check every file',
              hint: 'after copying',
              value: s.verify,
              tooltip: 'Reads every copy back and compares it with the card (MD5). Needed for "Safe to format".',
              onChanged: (v) => s.update((x) => x.verify = v),
            ),
            ToggleRow(
              label: 'Skip copies',
              hint: 'already copied',
              value: s.skipDuplicates,
              onChanged: (v) => s.update((x) => x.skipDuplicates = v),
            ),
            ToggleRow(
              label: 'Rename clips',
              hint: example,
              value: s.renameClips,
              onChanged: (v) {
                s.update((x) => x.renameClips = v);
                state.onSettingsChanged();
              },
            ),
            ToggleRow(
              label: 'Make proxies',
              hint: hasFfmpeg ? 'for editing' : 'needs FFmpeg',
              value: s.makeProxies && hasFfmpeg,
              tooltip: hasFfmpeg ? 'Small 540p copies in a Proxies folder next to the clips.' : 'Download FFmpeg in Settings → Extras to turn this on.',
              onChanged: hasFfmpeg ? (v) => s.update((x) => x.makeProxies = v) : null,
            ),
          ]),
        ),
      ),
      Container(
        padding: const EdgeInsets.fromLTRB(22, 16, 22, 20),
        decoration: BoxDecoration(border: Border(top: BorderSide(color: c.ink, width: 2))),
        child: _StartFooter(state: state),
      ),
    ]);
  }
}

class _StartFooter extends StatelessWidget {
  const _StartFooter({required this.state, this.big = false});
  final AppState state;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final blocker = state.blocker;
    final est = state.estimate;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: Text(
            blocker ?? '${state.planFiles} files · ${formatBytes(state.planBytes)}',
            style: mono(13, blocker == null ? c.ink : c.muted),
          ),
        ),
        if (blocker == null && est != null) Text('≈ ${formatDuration(est)}', style: mono(13, c.muted)),
      ]),
      const SizedBox(height: 12),
      ChunkyButton(
        label: 'Start offload',
        icon: Icons.arrow_forward,
        trailingIcon: true,
        kind: ButtonStyleKind.primary,
        height: big ? 88 : 64,
        fontSize: big ? 30 : 22,
        expand: true,
        onPressed: blocker == null ? state.startOffload : null,
      ),
    ]);
  }
}

class _DayStepper extends StatelessWidget {
  const _DayStepper({required this.day, required this.onChanged});
  final int day;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    Widget btn(IconData icon, String tip, VoidCallback? onTap) => Tooltip(
          message: tip,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(width: 30, height: 40, child: Icon(icon, size: 18, color: onTap == null ? c.line : c.ink)),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Day', style: body(12, c.muted, weight: FontWeight.w600)),
      const SizedBox(height: 4),
      Container(
        height: 44,
        decoration: BoxDecoration(
          color: c.panel,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: c.ink, width: 2),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          btn(Icons.remove, 'Earlier day', day > 1 ? () => onChanged(day - 1) : null),
          SizedBox(width: 50, child: Text('Day $day', textAlign: TextAlign.center, style: body(14, c.ink, weight: FontWeight.w500))),
          btn(Icons.add, 'Next day', () => onChanged(day + 1)),
        ]),
      ),
    ]);
  }
}

class _CameraNameField extends StatefulWidget {
  const _CameraNameField({super.key, required this.card, required this.onChanged});
  final SourceCard card;
  final ValueChanged<String> onChanged;
  @override
  State<_CameraNameField> createState() => _CameraNameFieldState();
}

class _CameraNameFieldState extends State<_CameraNameField> {
  late final TextEditingController _c = TextEditingController(text: widget.card.cameraName);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HopperTextField(
        controller: _c,
        label: 'Camera folder name',
        hint: widget.card.brand,
        onChanged: widget.onChanged,
      );
}

class _FolderPreview extends StatelessWidget {
  const _FolderPreview({required this.state});
  final AppState state;
  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final rows = previewFolders(state.jobsToRun);
    final name = state.projectFolderName.isEmpty ? 'Project' : state.projectFolderName;
    final style = mono(12, c.ink);
    final lines = <Widget>[Text('$name/', style: style.copyWith(fontWeight: FontWeight.w600))];
    if (rows.isEmpty) {
      lines.add(Text('└ (choose files and a destination)', style: mono(12, c.muted)));
    } else {
      for (var i = 0; i < rows.length && i < 7; i++) {
        final (folder, count) = rows[i];
        final last = i == rows.length - 1 || i == 6;
        lines.add(Row(children: [
          Text(last ? '└ ' : '├ ', style: style),
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              color: c.accentSoft,
              child: Text('${folder.replaceAll('\\', '/')}/', overflow: TextOverflow.ellipsis, style: style),
            ),
          ),
          const SizedBox(width: 8),
          Text('$count', style: mono(12, c.muted)),
        ]));
      }
      if (rows.length > 7) lines.add(Text('  + ${rows.length - 7} more folders', style: mono(12, c.muted)));
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final l in lines) Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: l),
      ]),
    );
  }
}

class _DriveRow extends StatelessWidget {
  const _DriveRow({
    required this.tag,
    required this.tagBg,
    required this.tagFg,
    required this.name,
    required this.path,
    required this.free,
    required this.empty,
    required this.onPick,
    this.enabled = true,
    this.onToggle,
  });
  final String tag;
  final Color tagBg;
  final Color tagFg;
  final String? name;
  final String path;
  final int? free;
  final String empty;
  final VoidCallback onPick;
  final bool enabled;
  final ValueChanged<bool>? onToggle;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return Tooltip(
      message: path.isEmpty ? empty : path,
      child: Material(
        color: c.panel,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: c.ink, width: 2)),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onPick,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
            child: Row(children: [
              Tag(tag, bg: tagBg, fg: tagFg),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  name ?? empty,
                  overflow: TextOverflow.ellipsis,
                  style: body(14, name == null ? c.muted : (enabled ? c.ink : c.muted), weight: FontWeight.w600),
                ),
              ),
              if (free != null && name != null) ...[
                Text('${formatBytes(free!)} free', style: body(12, c.muted)),
                const SizedBox(width: 8),
              ],
              if (onToggle != null)
                HopperSwitch(value: enabled, onChanged: onToggle)
              else
                Icon(Icons.chevron_right, size: 20, color: c.muted),
            ]),
          ),
        ),
      ),
    );
  }
}

class _PickRow extends StatelessWidget {
  const _PickRow({required this.label, required this.value, required this.empty, required this.onPick, this.tooltip = ''});
  final String label;
  final String? value;
  final String empty;
  final VoidCallback onPick;
  final String tooltip;
  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: body(12, c.muted, weight: FontWeight.w600)),
      const SizedBox(height: 4),
      Tooltip(
        message: tooltip.isEmpty ? empty : tooltip,
        child: Material(
          color: c.panel,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: BorderSide(color: c.ink, width: 2)),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onPick,
            child: Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              alignment: Alignment.centerLeft,
              child: Row(children: [
                Icon(Icons.folder_outlined, size: 18, color: c.ink),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(value ?? empty,
                      overflow: TextOverflow.ellipsis,
                      style: body(14, value == null ? c.muted : c.ink, weight: FontWeight.w500)),
                ),
              ]),
            ),
          ),
        ),
      ),
    ]);
  }
}

// =====================================================================
// EASY
// =====================================================================

class _EasyView extends StatelessWidget {
  const _EasyView();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.settings;
    final c = HopperColors.of(context);
    final card = state.selected;
    final cardOk = card != null && !card.scanning && card.files.isNotEmpty;
    final destOk = state.projectMode == ProjectMode.existing
        ? state.existingProjectPath.isNotEmpty
        : s.mainDestination.isNotEmpty;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 36),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 980),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Copy your footage', style: display(40, c.ink)),
            const SizedBox(height: 6),
            Text('Do steps 1 and 2, then press the big orange button.', style: body(17, c.soft)),
            const SizedBox(height: 28),
            IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(
                  child: _EasyStep(
                    number: 1,
                    title: 'Plug in your card',
                    done: cardOk,
                    child: card == null
                        ? _EasyLine(
                            icon: Icons.sd_card_outlined,
                            title: 'Waiting for a card…',
                            sub: 'Any camera works',
                            action: ChunkyButton(
                              label: 'Folder',
                              height: 44,
                              onPressed: () async {
                                final path = await pickFolder('Use this folder');
                                if (path != null) await state.addFolderAsCard(path);
                              },
                            ),
                          )
                        : _EasyLine(
                            icon: Icons.sd_card_outlined,
                            title: card.scanning ? 'Reading ${card.volumeName}…' : '${card.cameraName} card found',
                            sub: card.scanning
                                ? 'One moment'
                                : card.safeToFormat
                                    ? 'Already copied before – safe to format'
                                    : '${card.files.length} files · ${formatBytes(card.mediaBytes)}',
                            action: state.cards.length > 1
                                ? PopupMenuButton<SourceCard>(
                                    tooltip: 'Choose another card',
                                    onSelected: state.selectCard,
                                    itemBuilder: (_) => [
                                      for (final x in state.cards)
                                        PopupMenuItem(value: x, child: Text('${x.cameraName} · ${x.volumeName}')),
                                    ],
                                    child: IgnorePointer(child: ChunkyButton(label: 'Switch', height: 44, onPressed: () {})),
                                  )
                                : null,
                          ),
                  ),
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: _EasyStep(
                    number: 2,
                    title: 'Choose where to save',
                    done: destOk,
                    child: _EasyLine(
                      icon: Icons.folder_outlined,
                      title: state.projectMode == ProjectMode.existing
                          ? p.basename(state.existingProjectPath)
                          : (s.mainDestination.isEmpty ? 'Not chosen yet' : p.basename(s.mainDestination)),
                      sub: state.projectMode == ProjectMode.existing
                          ? 'Adding to this project'
                          : (s.mainDestination.isEmpty ? 'Pick a folder or drive' : s.mainDestination),
                      action: ChunkyButton(
                        label: destOk ? 'Change' : 'Choose',
                        height: 44,
                        kind: destOk ? ButtonStyleKind.secondary : ButtonStyleKind.dark,
                        onPressed: () async {
                          final path = await pickFolder('Save here');
                          if (path != null) {
                            state.setProjectMode(ProjectMode.newProject);
                            state.setMainDestination(path);
                          }
                        },
                      ),
                    ),
                    footer: state.projectMode == ProjectMode.newProject
                        ? _EasyProjectName(state: state)
                        : null,
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 28),
            _StartFooter(state: state, big: true),
            const SizedBox(height: 12),
            Text(
              s.verify
                  ? 'Hopper checks every file after copying. Your card is never changed or wiped.'
                  : 'Your card is never changed or wiped.',
              textAlign: TextAlign.center,
              style: body(14, c.muted),
            ),
          ]),
        ),
      ),
    );
  }
}

class _EasyProjectName extends StatefulWidget {
  const _EasyProjectName({required this.state});
  final AppState state;
  @override
  State<_EasyProjectName> createState() => _EasyProjectNameState();
}

class _EasyProjectNameState extends State<_EasyProjectName> {
  late final TextEditingController _c = TextEditingController(text: widget.state.projectName);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HopperTextField(
        controller: _c,
        label: 'Folder name',
        hint: 'e.g. 09-12-2026 Open Day',
        onChanged: widget.state.setProjectName,
      );
}

class _EasyStep extends StatelessWidget {
  const _EasyStep({required this.number, required this.title, required this.done, required this.child, this.footer});
  final int number;
  final String title;
  final bool done;
  final Widget child;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return InkBox(
      padding: const EdgeInsets.all(24),
      radius: 16,
      shadow: done ? c.success : c.shadow,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: done ? c.success : c.accent,
              shape: BoxShape.circle,
              border: Border.all(color: c.ink, width: 2),
            ),
            child: done
                ? Icon(Icons.check, color: c.panel, size: 22)
                : Text('$number', style: display(18, c.onAccent)),
          ),
          const SizedBox(width: 12),
          Text(title, style: display(21, c.ink)),
        ]),
        const SizedBox(height: 16),
        child,
        if (footer != null) ...[const SizedBox(height: 14), footer!],
      ]),
    );
  }
}

class _EasyLine extends StatelessWidget {
  const _EasyLine({required this.icon, required this.title, required this.sub, this.action});
  final IconData icon;
  final String title;
  final String sub;
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
      decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        Icon(icon, size: 30, color: c.ink),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, overflow: TextOverflow.ellipsis, style: body(17, c.ink, weight: FontWeight.w600)),
            Text(sub, overflow: TextOverflow.ellipsis, style: body(14, c.muted)),
          ]),
        ),
        if (action != null) ...[const SizedBox(width: 12), action!],
      ]),
    );
  }
}
