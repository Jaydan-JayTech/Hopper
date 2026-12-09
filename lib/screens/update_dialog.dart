import 'package:flutter/material.dart';

import '../services/system.dart';
import '../services/updater.dart';
import '../theme.dart';
import '../widgets/common.dart';

Future<void> showUpdateDialog(BuildContext context, Updater updater) => showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => UpdateDialog(updater: updater),
    );

class UpdateDialog extends StatelessWidget {
  const UpdateDialog({super.key, required this.updater});
  final Updater updater;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return ListenableBuilder(
      listenable: updater,
      builder: (context, _) {
        final info = updater.available;
        final stage = updater.stage;
        final working = stage == UpdateStage.downloading || stage == UpdateStage.installing;
        return Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560, maxHeight: 620),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(32, 28, 32, 24),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  const LogoMark(size: 40),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const MonoLabel('New version'),
                      Text(info == null ? 'Hopper is up to date' : 'Hopper ${info.version} is here',
                          style: display(28, c.ink)),
                    ]),
                  ),
                ]),
                const SizedBox(height: 6),
                Text(
                  info == null
                      ? 'You have Hopper $appVersion.'
                      : 'You have $appVersion. The update is ${formatBytes(info.size)} and keeps all your settings and card memory.',
                  style: body(15, c.soft, height: 1.4),
                ),
                if (info != null && info.notes.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const MonoLabel('What’s new'),
                  const SizedBox(height: 8),
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(10)),
                      child: SingleChildScrollView(
                        child: Text(_tidy(info.notes), style: body(14, c.ink, height: 1.45)),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                if (working) ...[
                  Text(
                    stage == UpdateStage.downloading
                        ? 'Downloading… ${(updater.progress * 100).floor()}%'
                        : 'Installing. Hopper will close and open again by itself.',
                    style: mono(13, c.ink),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    height: 18,
                    decoration: BoxDecoration(
                      color: c.panel,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: c.ink, width: 2),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: stage == UpdateStage.installing ? 1 : updater.progress.clamp(0.0, 1.0),
                          heightFactor: 1,
                          child: ColoredBox(color: c.accent),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
                if (updater.error != null) ...[
                  Text(updater.error!, style: body(14, c.danger, weight: FontWeight.w600)),
                  const SizedBox(height: 16),
                ],
                Row(children: [
                  if (info != null && info.pageUrl.isNotEmpty)
                    TextButton(
                      onPressed: () => SystemTools.openFile(info.pageUrl),
                      child: Text('See on GitHub', style: body(14, c.muted, weight: FontWeight.w600)),
                    ),
                  const Spacer(),
                  ChunkyButton(
                    label: info == null ? 'Close' : 'Later',
                    onPressed: working ? null : () => Navigator.pop(context),
                  ),
                  if (info != null) ...[
                    const SizedBox(width: 12),
                    ChunkyButton(
                      label: 'Update now',
                      icon: Icons.download_rounded,
                      kind: ButtonStyleKind.primary,
                      onPressed: working ? null : updater.downloadAndInstall,
                    ),
                  ],
                ]),
              ]),
            ),
          ),
        );
      },
    );
  }

  /// GitHub release notes are Markdown; strip the symbols for a plain view.
  static String _tidy(String md) => md
      .replaceAll('\r', '')
      .replaceAll(RegExp(r'^#+\s*', multiLine: true), '')
      .replaceAll(RegExp(r'^\s*[-*]\s+', multiLine: true), '•  ')
      .replaceAll('**', '')
      .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]+\)'), (m) => m.group(1)!)
      .trim();
}

/// "Check for updates" row for the Settings window.
class UpdateRow extends StatelessWidget {
  const UpdateRow({super.key, required this.updater});
  final Updater updater;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return ListenableBuilder(
      listenable: updater,
      builder: (context, _) {
        final text = !updater.enabled
            ? 'Updates work in builds made by GitHub Actions.'
            : switch (updater.stage) {
                UpdateStage.checking => 'Checking…',
                UpdateStage.available => 'Hopper ${updater.available!.version} is available.',
                UpdateStage.upToDate => 'You have the latest version ($appVersion).',
                UpdateStage.failed => updater.error ?? 'Couldn’t check.',
                UpdateStage.downloading => 'Downloading…',
                UpdateStage.installing => 'Installing…',
                UpdateStage.idle => 'You have Hopper $appVersion.',
              };
        return Row(children: [
          Expanded(child: Text(text, style: body(13, c.muted, height: 1.4))),
          const SizedBox(width: 12),
          if (updater.available != null)
            ChunkyButton(
              label: 'Update',
              kind: ButtonStyleKind.primary,
              height: 44,
              onPressed: () => showUpdateDialog(context, updater),
            )
          else
            ChunkyButton(
              label: 'Check now',
              height: 44,
              onPressed: updater.enabled && !updater.busy ? updater.check : null,
            ),
        ]);
      },
    );
  }
}
