import 'package:flutter/material.dart';

import '../theme.dart';

/// The small orange "hopper" logo mark.
class LogoMark extends StatelessWidget {
  const LogoMark({super.key, this.size = 30});
  final double size;
  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: c.accent,
        border: Border.all(color: c.onAccent, width: 2),
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(size * 0.27),
          topRight: Radius.circular(size * 0.27),
          bottomLeft: Radius.circular(size * 0.53),
          bottomRight: Radius.circular(size * 0.53),
        ),
      ),
    );
  }
}

class MonoLabel extends StatelessWidget {
  const MonoLabel(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) =>
      HopperType.pro
          // Pro: sentence case in Inter, like the rest of Pro (no capitals shouting).
          ? Text(text.isEmpty ? text : text[0].toUpperCase() + text.substring(1),
              style: body(12.5, HopperColors.of(context).muted, weight: FontWeight.w600))
          : Text(text.toUpperCase(), style: mono(12, HopperColors.of(context).muted, weight: FontWeight.w600, letterSpacing: 1));
}

/// White (or dark) box with the chunky black outline.
class InkBox extends StatelessWidget {
  const InkBox({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 12,
    this.shadow,
    this.color,
    this.borderColor,
    this.dashed = false,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? shadow;
  final Color? color;
  final Color? borderColor;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? c.panel,
        borderRadius: rad(radius),
        border: borderColor == null ? c.border(2) : Border.all(color: borderColor!, width: c.pro ? 1 : 2),
        boxShadow: shadow == null ? null : [BoxShadow(color: shadow!, offset: const Offset(4, 4))],
      ),
      child: child,
    );
  }
}

enum ButtonStyleKind { primary, secondary, dark, quiet }

/// The chunky button. Primary = orange with a hard shadow.
class ChunkyButton extends StatefulWidget {
  const ChunkyButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.kind = ButtonStyleKind.secondary,
    this.icon,
    this.height = 48,
    this.fontSize,
    this.expand = false,
    this.trailingIcon = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final ButtonStyleKind kind;
  final IconData? icon;
  final double height;
  final double? fontSize;
  final bool expand;
  final bool trailingIcon;

  @override
  State<ChunkyButton> createState() => _ChunkyButtonState();
}

class _ChunkyButtonState extends State<ChunkyButton> {
  bool _down = false;
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final enabled = widget.onPressed != null;
    final primary = widget.kind == ButtonStyleKind.primary;
    Color bg, fg, border;
    switch (widget.kind) {
      case ButtonStyleKind.primary:
        bg = c.accent;
        fg = c.onAccent;
        border = c.onAccent;
      case ButtonStyleKind.secondary:
        bg = _hover ? c.bg : c.panel;
        fg = c.ink;
        border = c.ink;
      case ButtonStyleKind.dark:
        bg = c.ink;
        fg = c.inkOnInk;
        border = c.ink;
      case ButtonStyleKind.quiet:
        bg = _hover ? c.panel : Colors.transparent;
        fg = c.ink;
        border = c.line;
    }
    if (!enabled) {
      // Pro: an empty outlined button, so "not yet" reads clearly instead of
      // a muddy grey block.
      bg = c.pro ? Colors.transparent : c.line;
      fg = c.muted;
      border = c.pro ? c.line : c.line;
    }
    if (c.pro) {
      // Pro: flat buttons, thin outlines, no hard shadow.
      if (primary && enabled) border = c.accent;
      if (widget.kind == ButtonStyleKind.secondary && enabled) border = c.edge;
    }
    final size = widget.fontSize ?? (widget.height >= 60 ? 22 : 15);
    final text = Text(
      widget.label,
      overflow: TextOverflow.ellipsis,
      style: primary || widget.height >= 60
          ? display(size, fg)
          : body(size, fg, weight: FontWeight.w600),
    );
    final iconW = widget.icon == null ? null : Icon(widget.icon, size: size + 2, color: fg);
    final offset = primary && enabled && !_down ? const Offset(4, 4) : Offset.zero;

    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTapDown: enabled ? (_) => setState(() => _down = true) : null,
        onTapCancel: () => setState(() => _down = false),
        onTapUp: enabled ? (_) => setState(() => _down = false) : null,
        onTap: widget.onPressed,
        child: Semantics(
          button: true,
          enabled: enabled,
          label: widget.label,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 80),
            height: widget.height,
            transform: c.pro
                ? Matrix4.identity()
                : Matrix4.translationValues(primary && _down ? 3 : 0, primary && _down ? 3 : 0, 0),
            padding: const EdgeInsets.symmetric(horizontal: 18),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: rad(widget.height >= 60 ? 14 : (c.pro ? 10 : 12)),
              border: Border.all(color: border, width: c.pro ? 1 : 2),
              boxShadow: offset == Offset.zero ? null : [BoxShadow(color: c.shadow, offset: offset)],
            ),
            child: Row(
              mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (iconW != null && !widget.trailingIcon) ...[iconW, const SizedBox(width: 10)],
                Flexible(child: text),
                if (iconW != null && widget.trailingIcon) ...[const SizedBox(width: 10), iconW],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Pill-shaped segmented control.
class Segmented<T> extends StatelessWidget {
  const Segmented({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.height = 36,
    this.pill = true,
    this.expand = false,
  });
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;
  final double height;
  final bool pill;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final radius = rad(pill ? 999 : 10);
    final items = [
      for (final (v, label) in options)
        _SegItem(
          label: label,
          selected: v == value,
          height: height - 4,
          onTap: () => onChanged(v),
          expand: expand,
        ),
    ];
    return Container(
      decoration: BoxDecoration(border: c.border(2), borderRadius: radius),
      child: ClipRRect(
        borderRadius: radius,
        child: Row(mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min, children: items),
      ),
    );
  }
}

class _SegItem extends StatelessWidget {
  const _SegItem({required this.label, required this.selected, required this.height, required this.onTap, required this.expand});
  final String label;
  final bool selected;
  final double height;
  final VoidCallback onTap;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    // Pro: the chosen tab is raised grey with white text and an orange
    // underline. Classic: an ink-filled block.
    final child = Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? (c.pro ? c.line : c.ink) : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Container(
            height: height,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            decoration: c.pro && selected ? BoxDecoration(border: Border(bottom: BorderSide(color: c.accent, width: 2))) : null,
            child: Text(label,
                maxLines: 1,
                style: body(14, selected ? (c.pro ? c.ink : c.inkOnInk) : (c.pro ? c.soft : c.ink), weight: FontWeight.w600)),
          ),
        ),
      ),
    );
    return expand ? Expanded(child: child) : child;
  }
}

/// The square-ish on/off switch from the mock-up.
class HopperSwitch extends StatelessWidget {
  const HopperSwitch({super.key, required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final enabled = onChanged != null;
    return Semantics(
      toggled: value,
      enabled: enabled,
      child: GestureDetector(
        onTap: enabled ? () => onChanged!(!value) : null,
        child: MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          child: Opacity(
            opacity: enabled ? 1 : 0.4,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: 46,
              height: 28,
              padding: const EdgeInsets.all(3),
              alignment: value ? Alignment.centerRight : Alignment.centerLeft,
              decoration: BoxDecoration(
                color: value ? c.accent : c.bg,
                borderRadius: rad(999),
                border: c.border(2),
              ),
              child: Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(color: value ? c.onAccent : c.ink, shape: BoxShape.circle),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ToggleRow extends StatelessWidget {
  const ToggleRow({super.key, required this.label, this.hint, required this.value, required this.onChanged, this.tooltip});
  final String label;
  final String? hint;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    Widget row = InkWell(
      onTap: onChanged == null ? null : () => onChanged!(!value),
      borderRadius: rad(8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 42),
        child: Row(children: [
          Expanded(
            child: Text.rich(TextSpan(children: [
              TextSpan(text: label, style: body(14, onChanged == null ? c.muted : c.ink, weight: FontWeight.w600)),
              if (hint != null) TextSpan(text: '  $hint', style: body(13, c.muted)),
            ])),
          ),
          const SizedBox(width: 12),
          HopperSwitch(value: value, onChanged: onChanged),
        ]),
      ),
    );
    if (tooltip != null) row = Tooltip(message: tooltip!, child: row);
    return row;
  }
}

/// Small rounded tag like "MAIN" or "BACKUP".
class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, required this.bg, required this.fg});
  final String text;
  final Color bg;
  final Color fg;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(color: bg, borderRadius: rad(4)),
        child: Text(text, style: mono(11, fg, weight: FontWeight.w600)),
      );
}

/// Outline icon button (settings, theme).
class SquareIconButton extends StatelessWidget {
  const SquareIconButton({super.key, required this.icon, required this.tooltip, required this.onPressed});
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: c.panel,
        shape: RoundedRectangleBorder(borderRadius: rad(10), side: c.side(2)),
        child: InkWell(
          borderRadius: rad(10),
          onTap: onPressed,
          child: SizedBox(width: 44, height: 44, child: Icon(icon, size: 20, color: c.ink, semanticLabel: tooltip)),
        ),
      ),
    );
  }
}

class HopperTextField extends StatelessWidget {
  const HopperTextField({super.key, required this.controller, this.onChanged, this.hint, this.label});
  final TextEditingController controller;
  final ValueChanged<String>? onChanged;
  final String? hint;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final c = HopperColors.of(context);
    final border = OutlineInputBorder(
      borderRadius: rad(8),
      borderSide: c.side(2),
    );
    final field = TextField(
      controller: controller,
      onChanged: onChanged,
      style: body(14, c.ink, weight: FontWeight.w500),
      decoration: InputDecoration(
        isDense: true,
        hintText: hint,
        hintStyle: body(14, c.muted),
        filled: true,
        fillColor: c.panel,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        border: border,
        enabledBorder: border,
        focusedBorder: border.copyWith(borderSide: BorderSide(color: c.accent, width: 2)),
      ),
    );
    if (label == null) return field;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(label!, style: body(12, c.muted, weight: FontWeight.w600)),
      const SizedBox(height: 4),
      field,
    ]);
  }
}
