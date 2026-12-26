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
      shape: RoundedRectangleBorder(borderRadius: rad(16), side: c.side(primary ? 3 : 2)),
      child: InkWell(
        borderRadius: rad(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
          decoration: BoxDecoration(color: primary ? c.accent : c.panel, 
            borderRadius: rad(16),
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
      shape: RoundedRectangleBorder(borderRadius: rad(12), side: c.side(2)),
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
                    decoration: BoxDecoration(color: color, borderRadius: rad(6), border: Border.all(color: const Color(0xFF16130F), width: 2)),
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

/// Server clear-out (1.16): "This shoot leaves the server on 12 January".
class LeavingSoon extends StatelessWidget {
  const LeavingSoon({super.key, required this.goes, required this.shootDate});
  final DateTime goes;
  final DateTime shootDate;

  static const _monthsLong = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final ageDays = goes.difference(shootDate).inDays;
    final age = ageDays >= 700 ? 'nearly two years old' : ageDays >= 330 ? 'nearly a year old' : ageDays >= 150 ? 'a few months old' : 'getting old';
    return Semantics(
      container: true,
      label: 'This shoot leaves the server on ${goes.day} ${_monthsLong[goes.month - 1]}.',
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
        decoration: BoxDecoration(color: c.accentSoft, borderRadius: rad(10), border: Border.all(color: c.accent)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ExcludeSemantics(child: Icon(Icons.schedule, size: 22, color: c.accent)),
          const SizedBox(width: 10),
          Expanded(
            child: ExcludeSemantics(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('This shoot leaves the server on ${goes.day} ${_monthsLong[goes.month - 1]}', style: body(15, c.ink, weight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text('It’s $age. Take it home or to your own drive before then. Ask staff if you still need it here.',
                    style: body(14, c.soft, height: 1.4)),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
