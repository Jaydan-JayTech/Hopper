import 'package:flutter/material.dart';

/// Hopper's colours. Light = warm paper + black ink, dark = warm black + cream ink.
/// Orange is the one accent in both.
@immutable
class HopperColors extends ThemeExtension<HopperColors> {
  const HopperColors({
    required this.bg,
    required this.panel,
    required this.ink,
    required this.inkOnInk,
    required this.muted,
    required this.soft,
    required this.line,
    required this.lineSoft,
    required this.accent,
    required this.onAccent,
    required this.accentSoft,
    required this.shadow,
    required this.success,
    required this.successSoft,
    required this.successInk,
    required this.warnBg,
    required this.warnInk,
    required this.danger,
    required this.tints,
    this.pro = false,
    this.edge = const Color(0x00000000),
  });

  /// True for the Pro design (dark, calm, thin borders, no hard shadows).
  final bool pro;

  /// Pro only: the colour of thin outlines that are ink-coloured in Classic.
  final Color edge;

  /// An outline. Classic: ink at [width]. Pro: a thin grey line, or a thin
  /// orange line for emphasised (width 3+) outlines, like a selected card.
  Border border([double width = 2]) => pro
      ? Border.all(color: width >= 3 ? accent : edge, width: width >= 3 ? 2 : 1)
      : Border.all(color: ink, width: width);

  /// The same as [border], for one side or a shape's outline.
  BorderSide side([double width = 2]) => pro
      ? BorderSide(color: width >= 3 ? accent : edge, width: width >= 3 ? 2 : 1)
      : BorderSide(color: ink, width: width);

  final Color bg; // window background
  final Color panel; // cards, side panels
  final Color ink; // main text and strong outlines
  final Color inkOnInk; // text placed on an ink-filled surface
  final Color muted; // secondary text
  final Color soft; // tertiary text
  final Color line; // subtle borders
  final Color lineSoft; // row dividers
  final Color accent; // orange
  final Color onAccent; // text on orange
  final Color accentSoft; // highlight background
  final Color shadow; // hard drop shadow
  final Color success;
  final Color successSoft;
  final Color successInk;
  final Color warnBg;
  final Color warnInk;
  final Color danger;
  final List<Color> tints; // thumbnail placeholders

  static const light = HopperColors(
    bg: Color(0xFFF3EFE6),
    panel: Color(0xFFFFFFFF),
    ink: Color(0xFF16130F),
    inkOnInk: Color(0xFFF3EFE6),
    muted: Color(0xFF6B6358),
    soft: Color(0xFF4A443B),
    line: Color(0xFFDDD5C6),
    lineSoft: Color(0xFFEAE3D6),
    accent: Color(0xFFFF6B2C),
    onAccent: Color(0xFF16130F),
    accentSoft: Color(0xFFFFD7C2),
    shadow: Color(0xFF16130F),
    success: Color(0xFF1F7A4D),
    successSoft: Color(0xFFE3F1E8),
    successInk: Color(0xFF1F5E3D),
    warnBg: Color(0xFFFFE9A8),
    warnInk: Color(0xFF16130F),
    danger: Color(0xFFB42318),
    tints: [
      Color(0xFFC9D6CF), Color(0xFFE3CBB4), Color(0xFFC7CCDA), Color(0xFFD9D2BE),
      Color(0xFFCFC3D6), Color(0xFFBFD3D9), Color(0xFFE0C6C0), Color(0xFFCCD4BC),
    ],
  );

  static const dark = HopperColors(
    bg: Color(0xFF15130F),
    panel: Color(0xFF221E19),
    ink: Color(0xFFF1EBDF),
    inkOnInk: Color(0xFF15130F),
    muted: Color(0xFFA89F90),
    soft: Color(0xFFC9C0B0),
    line: Color(0xFF3A342C),
    lineSoft: Color(0xFF2C2822),
    accent: Color(0xFFFF6B2C),
    onAccent: Color(0xFF15130F),
    accentSoft: Color(0xFF6B3015),
    shadow: Color(0xFF000000),
    success: Color(0xFF4CC38A),
    successSoft: Color(0xFF1C3328),
    successInk: Color(0xFF8FE0B5),
    warnBg: Color(0xFF4A3A0E),
    warnInk: Color(0xFFFDE8A8),
    danger: Color(0xFFFF8A80),
    tints: [
      Color(0xFF2E3B35), Color(0xFF4A3727), Color(0xFF2F3443), Color(0xFF403A2A),
      Color(0xFF3A3044), Color(0xFF27393F), Color(0xFF46302B), Color(0xFF343C28),
    ],
  );

  /// The Pro design: dark graphite like an editing app. Always dark.
  static const proDark = HopperColors(
    pro: true,
    bg: Color(0xFF17181B),
    panel: Color(0xFF212226),
    ink: Color(0xFFECECEE),
    inkOnInk: Color(0xFF17181B),
    muted: Color(0xFF8E919A),
    soft: Color(0xFFB1B3BA),
    line: Color(0xFF34363C),
    lineSoft: Color(0xFF2A2C31),
    edge: Color(0xFF3E4047),
    accent: Color(0xFFFF6B2C),
    onAccent: Color(0xFF17181B),
    accentSoft: Color(0xFF4A2A1A),
    shadow: Color(0x00000000),
    success: Color(0xFF4CC38A),
    successSoft: Color(0xFF1C3328),
    successInk: Color(0xFF8FE0B5),
    warnBg: Color(0xFF4A3A0E),
    warnInk: Color(0xFFFDE8A8),
    danger: Color(0xFFFF8A80),
    tints: [
      Color(0xFF2E3B35), Color(0xFF4A3727), Color(0xFF2F3443), Color(0xFF403A2A),
      Color(0xFF3A3044), Color(0xFF27393F), Color(0xFF46302B), Color(0xFF343C28),
    ],
  );

  static HopperColors of(BuildContext context) =>
      Theme.of(context).extension<HopperColors>() ?? light;

  @override
  HopperColors copyWith() => this;

  @override
  HopperColors lerp(ThemeExtension<HopperColors>? other, double t) =>
      (other is HopperColors && t > 0.5) ? other : this;
}

/// Text style helpers. The fonts are variable fonts, so the weight is also
/// passed as a font variation to make bold actually look bold.
TextStyle _style(String family, double size, FontWeight weight, Color? color,
        {double? height, double? letterSpacing}) =>
    TextStyle(
      fontFamily: family,
      fontSize: size,
      fontWeight: weight,
      fontVariations: [FontVariation('wght', weight.value.toDouble())],
      color: color,
      height: height,
      letterSpacing: letterSpacing,
    );

/// Which design the type follows. Set once per build by HopperApp.
class HopperType {
  static bool pro = false;
}

/// Corner rounding. Pro uses two sizes only: 10 for small things (buttons,
/// chips, boxes) and 14 for panels. Pills (999) and tiny marks (6 or less)
/// keep their own. Classic keeps every size as it was.
BorderRadius rad(double n) => BorderRadius.circular(proRadius(n));
double proRadius(double n) => !HopperType.pro || n >= 100 || n <= 6 ? n : (n > 12 ? 14 : 10);

TextStyle display(double size, Color color, {FontWeight weight = FontWeight.w700, double? height}) => HopperType.pro
    ? _style('Inter', size, weight, color, height: height, letterSpacing: -size * 0.025)
    : _style('SpaceGrotesk', size, weight, color, height: height, letterSpacing: -size * 0.02);

TextStyle body(double size, Color color, {FontWeight weight = FontWeight.w400, double? height}) =>
    _style('Inter', size, weight, color, height: height);

TextStyle mono(double size, Color color, {FontWeight weight = FontWeight.w500, double? letterSpacing}) => HopperType.pro
    ? _style('Inter', size, FontWeight.w600, color, letterSpacing: (letterSpacing ?? 0) > 0 ? 0.3 : letterSpacing)
    : _style('JetBrainsMono', size, weight, color, letterSpacing: letterSpacing);

ThemeData buildTheme(Brightness brightness, {bool pro = false}) {
  final c = pro ? HopperColors.proDark : (brightness == Brightness.dark ? HopperColors.dark : HopperColors.light);
  if (pro) brightness = Brightness.dark;
  final base = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    scaffoldBackgroundColor: c.bg,
    fontFamily: 'Inter',
    colorScheme: ColorScheme.fromSeed(
      seedColor: c.accent,
      brightness: brightness,
      primary: c.accent,
      onPrimary: c.onAccent,
      surface: c.panel,
      onSurface: c.ink,
    ),
    extensions: [c],
  );
  return base.copyWith(
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: c.ink,
      selectionColor: c.accentSoft,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: c.ink, borderRadius: BorderRadius.circular(6)),
      textStyle: body(12, c.inkOnInk),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: c.side(2),
      ),
    ),
  );
}
