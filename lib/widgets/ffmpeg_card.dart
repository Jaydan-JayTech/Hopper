import 'package:flutter/material.dart';

import '../services/ffmpeg_installer.dart';
import '../services/system.dart';
import '../theme.dart';
import 'common.dart';
import 'motion.dart';

const _unlocks = [
  ('Video thumbnails', 'in the clip grid and browser'),
  ('Clip details', 'resolution, fps, codec, length'),
  ('Sound checks', 'clipping + silent clips'),
  ('Proxies', '540p copies for editing'),
];

/// "Download FFmpeg" card used in Settings and the quick start.
class FfmpegCard extends StatelessWidget {
  const FfmpegCard({super.key, required this.installer});
  final FfmpegInstaller installer;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return ListenableBuilder(
      listenable: installer,
      builder: (context, _) {
        final ph = installer.phase;
        final ready = ph == FfmpegPhase.ready || (installer.installed && ph == FfmpegPhase.idle);
        final working = ph == FfmpegPhase.downloading || ph == FfmpegPhase.settingUp;
        final (title, sub) = ready
            ? ('FFmpeg ${installer.version ?? ''} is ready'.replaceAll('  ', ' '),
                installer.ownCopy ? 'Installed for Hopper only' : 'Found on this computer')
            : switch (ph) {
                FfmpegPhase.downloading => ('Downloading FFmpeg…', 'You can keep using Hopper while this runs.'),
                FfmpegPhase.settingUp => ('Setting up…', 'Unpacking and checking it works.'),
                FfmpegPhase.failed => ('That didn’t work', installer.error ?? 'Something went wrong'),
                _ => ('FFmpeg isn’t installed', 'Hopper works without it, but it unlocks these:'),
              };

        Widget content;
        if (ready) {
          content = Column(key: const ValueKey('ready'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < _unlocks.length; i++)
              FadeSlideIn(
                delay: Duration(milliseconds: 200 + i * 110),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    Container(
                      width: 22,
                      height: 22,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: c.successSoft, borderRadius: BorderRadius.circular(6)),
                      child: Text('✓', style: body13(c.successInk)),
                    ),
                    const SizedBox(width: 10),
                    Text(_unlocks[i].$1, style: bodyStyle(14, c.ink, FontWeight.w600)),
                    const SizedBox(width: 8),
                    Flexible(child: Text(_unlocks[i].$2, overflow: TextOverflow.ellipsis, style: bodyStyle(13, c.muted, FontWeight.w400))),
                  ]),
                ),
              ),
            if (installer.ownCopy) ...[
              const SizedBox(height: 10),
              Row(children: [
                ChunkyButton(label: 'Check for a newer FFmpeg', height: 40, onPressed: installer.install),
                const SizedBox(width: 10),
                ChunkyButton(label: 'Remove', height: 40, kind: ButtonStyleKind.quiet, onPressed: installer.remove),
              ]),
            ],
          ]);
        } else if (working) {
          content = Column(key: const ValueKey('working'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ShimmerBar(fraction: ph == FfmpegPhase.settingUp ? 1 : installer.progress, color: c.ink, height: 20),
            const SizedBox(height: 10),
            Row(children: [
              if (ph == FfmpegPhase.settingUp) ...[
                SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: c.ink)),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Text(
                  ph == FfmpegPhase.settingUp
                      ? 'Setting up FFmpeg…'
                      : '${(installer.progress * 100).floor()}% · ${formatBytes(installer.received)}${installer.total > 0 ? ' of ${formatBytes(installer.total)}' : ''} · from GitHub',
                  style: mono(13, c.ink),
                ),
              ),
              if (ph == FfmpegPhase.downloading) ChunkyButton(label: 'Cancel', height: 34, onPressed: installer.cancel),
            ]),
          ]);
        } else {
          content = Column(key: const ValueKey('idle'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final u in _unlocks)
                Container(
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(999), border: Border.all(color: c.line, width: 2)),
                  child: Text(u.$1, style: bodyStyle(13, c.ink, FontWeight.w600)),
                ),
            ]),
            const SizedBox(height: 14),
            ChunkyButton(
              label: ph == FfmpegPhase.failed ? 'Try again' : 'Download FFmpeg',
              icon: Icons.download_rounded,
              kind: ButtonStyleKind.primary,
              height: 56,
              fontSize: 20,
              expand: true,
              onPressed: installer.install,
            ),
            const SizedBox(height: 10),
            Text(
              'Free and open source (GPL). Downloaded from GitHub into Hopper’s own folder, so it doesn’t need admin rights or change anything else.',
              style: bodyStyle(12, c.muted, FontWeight.w400),
            ),
          ]);
        }

        return Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: c.panel, borderRadius: BorderRadius.circular(16), border: Border.all(color: c.ink, width: 2)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              AnimatedSwitcher(
                duration: Motion.d(context, 250),
                child: ready
                    ? PopIn(
                        key: const ValueKey('tick'),
                        child: Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(color: c.success, borderRadius: BorderRadius.circular(14)),
                          child: Icon(Icons.check_rounded, color: c.panel, size: 32),
                        ),
                      )
                    : Container(
                        key: const ValueKey('icon'),
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.ink, width: 2)),
                        child: Icon(Icons.movie_filter_outlined, color: c.ink, size: 26),
                      ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: display(22, c.ink)),
                  const SizedBox(height: 2),
                  Text(sub, style: bodyStyle(14, ph == FfmpegPhase.failed ? c.danger : c.soft, FontWeight.w400)),
                ]),
              ),
            ]),
            const SizedBox(height: 14),
            AnimatedSwitcher(
              duration: Motion.d(context, 300),
              transitionBuilder: Motion.screenTransition,
              layoutBuilder: (current, previous) => Stack(alignment: Alignment.topLeft, children: [...previous, if (current != null) current]),
              child: content,
            ),
          ]),
        );
      },
    );
  }
}

TextStyle bodyStyle(double size, Color color, FontWeight w) => body(size, color, weight: w);
TextStyle body13(Color color) => body(13, color, weight: FontWeight.w700);
