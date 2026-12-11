part of '../find_screens.dart';

// Small pieces shared by the find screens.

class _BigAction extends StatelessWidget {
  const _BigAction({required this.icon, required this.title, required this.sub, required this.onTap, this.primary = false});
  final IconData icon;
  final String title;
  final String sub;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final fg = primary ? c.onAccent : c.ink;
    return Material(
      color: primary ? c.accent : c.panel,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: c.ink, width: primary ? 3 : 2)),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
          decoration: BoxDecoration(color: primary ? c.accent : c.panel, 
            borderRadius: BorderRadius.circular(16),
            boxShadow: primary ? [BoxShadow(color: c.shadow, offset: const Offset(5, 5))] : null,
          ),
          child: Row(children: [
            Icon(icon, size: 30, color: fg),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: display(20, fg)),
                Text(sub, style: body(13, primary ? fg : c.soft)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _FileTile extends StatelessWidget {
  const _FileTile({required this.file, required this.color});
  final FoundFile file;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final icon = switch (file.kind) {
      MediaKind.video => Icons.play_circle_outline,
      MediaKind.audio => Icons.graphic_eq,
      _ => Icons.photo_outlined,
    };
    final camShort = file.camera.split(' - ').first;
    return Material(
      color: c.panel,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: c.ink, width: 2)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => SystemTools.openFile(file.path),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: Stack(fit: StackFit.expand, children: [
              if (file.kind == MediaKind.jpeg)
                Image.file(
                  File(file.path),
                  fit: BoxFit.cover,
                  cacheWidth: 360,
                  errorBuilder: (_, __, ___) => Container(color: c.tints[file.name.length % c.tints.length]),
                )
              else
                Container(
                  color: file.kind == MediaKind.audio ? const Color(0xFF26221C) : c.tints[file.name.length % c.tints.length],
                  child: Icon(icon, size: 36, color: file.kind == MediaKind.audio ? const Color(0xFFFF6B2C) : c.ink.withValues(alpha: 0.6)),
                ),
              if (camShort.isNotEmpty)
                Positioned(
                  left: 8,
                  top: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(6), border: Border.all(color: const Color(0xFF16130F), width: 2)),
                    child: Text(camShort, style: display(12, Colors.white)),
                  ),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(file.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: mono(12, c.ink, weight: FontWeight.w600)),
              Text(formatBytes(file.size), style: body(12, c.muted)),
            ]),
          ),
        ]),
      ),
    );
  }
}
