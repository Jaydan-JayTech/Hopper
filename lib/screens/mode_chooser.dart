import 'package:flutter/material.dart';

import '../services/settings.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/top_bar.dart';

/// First thing a new install shows: what is this computer for?
class ModeChooser extends StatelessWidget {
  const ModeChooser({super.key, required this.settings});
  final Settings settings;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    Widget tile(String mode, IconData icon, String title, String text, {bool recommended = false}) => Expanded(
          child: Material(
            color: c.panel,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: c.ink, width: 2)),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => settings.update((s) {
                s.deviceMode = mode;
                s.easyMode = mode == 'classic' ? s.startInEasyMode : false;
              }),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: recommended ? c.accent : c.bg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: c.ink, width: 2),
                    ),
                    child: Icon(icon, color: c.ink, size: 28),
                  ),
                  const SizedBox(height: 16),
                  Text(title, style: display(24, c.ink)),
                  const SizedBox(height: 8),
                  Text(text, style: body(15, c.soft, height: 1.45)),
                ]),
              ),
            ),
          ),
        );

    return Column(children: [
      const HopperTopBar(),
      Expanded(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(48),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1040),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('What is this computer for?', style: display(44, c.ink)),
                const SizedBox(height: 8),
                Text('You can change this later in Settings.', style: body(17, c.soft)),
                const SizedBox(height: 32),
                IntrinsicHeight(
                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    tile('room', Icons.tv_outlined, 'Room screen',
                        'Sits in a media room. Students put cards in and offload. No names needed. Staff unlock settings with a PIN.',
                        recommended: true),
                    const SizedBox(width: 18),
                    tile('staff', Icons.bar_chart, 'Staff mode',
                        'For your office. Shows live rooms, today’s offloads and the trial report from the shared stats folder.'),
                    const SizedBox(width: 18),
                    tile('classic', Icons.sd_card_outlined, 'Just me',
                        'The normal Hopper app with Easy and Pro modes, for offloading your own cards.'),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    ]);
  }
}
