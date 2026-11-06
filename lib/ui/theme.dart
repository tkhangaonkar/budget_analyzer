// Design tokens, ThemeData and shared widgets (docs/PLAN.md section B1, work package 6).
//
// This is the only file in lib/ui allowed raw colours (`Color(0x…)`, `Colors.*`) and font weights;
// test/standards_test.dart enforces that. Screens read colours through `AppTokens.of(context)` or the
// ColorScheme, and text through the text styles below.
import 'dart:math' as math;
import 'dart:ui' show FontFeature, ImageFilter;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../logic/analytics.dart' show inr, inr2, paymentMoney, rupees;
import '../models/models.dart' show SpendCategory, uncategorized;

/// The element of [list] at [index], or null when [index] is out of range.
/// Use it for every index that comes from a chart callback (see docs/wiki/grey-screen-in-release.md).
T? safeIndex<T>(List<T> list, int index) => index >= 0 && index < list.length ? list[index] : null;

/// Colours, radii, spacing and text styles for one brightness. Read it with [AppTokens.of].
@immutable
class AppTokens extends ThemeExtension<AppTokens> {
  final Brightness brightness;
  final Color bg; // page background behind the glow
  final Color glowDeep; // outer colour of the radial glow
  final Color glowBright; // centre colour of the radial glow
  final double glowStrength; // opacity of the glow centre
  final Color surface; // glass card fill (translucent)
  final Color surfaceRaised; // stronger glass: search pill, selected chips
  final Color sheet; // opaque fill for sheets, dialogs, menus and the nav bar
  final Color border; // 1px card border
  final Color primary;
  final List<Color> gradient; // primary CTA gradient
  final Color accent; // cyan: received money in charts
  final Color textHi, textMid, textLo;
  final Color success, danger, warn;
  final List<Color> chart; // 6 blues, then the cyan accent

  const AppTokens({
    required this.brightness,
    required this.bg,
    required this.glowDeep,
    required this.glowBright,
    required this.glowStrength,
    required this.surface,
    required this.surfaceRaised,
    required this.sheet,
    required this.border,
    required this.primary,
    required this.gradient,
    required this.accent,
    required this.textHi,
    required this.textMid,
    required this.textLo,
    required this.success,
    required this.danger,
    required this.warn,
    required this.chart,
  });

  static const dark = AppTokens(
    brightness: Brightness.dark,
    bg: Color(0xFF05070F),
    glowDeep: Color(0xFF0B1A3A),
    glowBright: Color(0xFF1846C8),
    glowStrength: 0.7,
    surface: Color(0x10C8D8FF), // blue-white 6%
    surfaceRaised: Color(0x17C8D8FF), // blue-white 9%
    sheet: Color(0xFF0C1327),
    border: Color(0x1FD6E2FF), // blue-white 12%
    primary: Color(0xFF2F7BFF),
    gradient: [Color(0xFF3B82F6), Color(0xFF1D4ED8), Color(0xFF4F46E5)],
    accent: Color(0xFF22D3EE),
    textHi: Color(0xFFF5F7FF),
    textMid: Color(0xA3F5F7FF), // 64%
    textLo: Color(0x66F5F7FF), // 40%
    success: Color(0xFF2BD47D),
    danger: Color(0xFFFF5C6C),
    warn: Color(0xFFFFB648),
    chart: [
      Color(0xFF2F7BFF),
      Color(0xFF7FB0FF),
      Color(0xFF1D4ED8),
      Color(0xFFB4D0FF),
      Color(0xFF4F46E5),
      Color(0xFF5B8DEF),
      Color(0xFF22D3EE),
    ],
  );

  static const light = AppTokens(
    brightness: Brightness.light,
    bg: Color(0xFFF3F6FC),
    glowDeep: Color(0xFFDCE6FF),
    glowBright: Color(0xFF2F7BFF),
    glowStrength: 0.16,
    surface: Color(0x0A0B1A3A), // navy 4%
    surfaceRaised: Color(0x120B1A3A), // navy 7%
    sheet: Color(0xFFFFFFFF),
    border: Color(0x1A0B1A3A), // navy 10%
    primary: Color(0xFF2563EB),
    gradient: [Color(0xFF3B82F6), Color(0xFF1D4ED8), Color(0xFF4F46E5)],
    accent: Color(0xFF0891B2),
    textHi: Color(0xFF0B1220),
    textMid: Color(0xA30B1220), // 64%
    textLo: Color(0x730B1220), // 45%
    success: Color(0xFF12A15A),
    danger: Color(0xFFE5384B),
    warn: Color(0xFFC77800),
    chart: [
      Color(0xFF2563EB),
      Color(0xFF60A5FA),
      Color(0xFF1E40AF),
      Color(0xFF93C5FD),
      Color(0xFF4F46E5),
      Color(0xFF3B82F6),
      Color(0xFF0891B2),
    ],
  );

  // Radii and spacing are the same in both brightnesses.
  static const double rSm = 12, rMd = 20, rLg = 28, rPill = 999;
  static const double s1 = 4, s2 = 8, s3 = 12, s4 = 16, s6 = 24;

  static AppTokens of(BuildContext context) =>
      Theme.of(context).extension<AppTokens>() ??
      (Theme.of(context).brightness == Brightness.dark ? AppTokens.dark : AppTokens.light);

  bool get isDark => brightness == Brightness.dark;

  LinearGradient get primaryGradient =>
      LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: gradient);

  static const _tabular = [FontFeature.tabularFigures()];

  /// The big thin amount at the top of a screen.
  TextStyle get heroAmount =>
      TextStyle(fontSize: 44, fontWeight: FontWeight.w300, letterSpacing: -1, color: textHi, fontFeatures: _tabular);

  /// Amounts in rows and cards.
  TextStyle get amount => TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: textHi, fontFeatures: _tabular);

  /// Small grey text under a title.
  TextStyle get caption => TextStyle(fontSize: 12, fontWeight: FontWeight.w400, color: textLo);

  /// Titles of cards and rows.
  TextStyle get title => TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: textHi);

  /// Labels on pills and buttons.
  TextStyle get label => TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: textHi, letterSpacing: 0.1);

  /// Large thin headline, such as the welcome screen's.
  TextStyle get display =>
      TextStyle(fontSize: 34, fontWeight: FontWeight.w300, letterSpacing: -0.6, height: 1.15, color: textHi);

  /// Body text in the secondary colour.
  TextStyle get body => TextStyle(fontSize: 14, fontWeight: FontWeight.w400, height: 1.4, color: textMid);

  /// The colour of [c] for this background: a built-in category's colour token, or the colour the user
  /// picked for a custom one, adjusted by [categoryColor]. Uncategorized is a muted text colour.
  Color catColor(SpendCategory c) => c.id == uncategorized
      ? textHi.withValues(alpha: isDark ? 0.42 : 0.38)
      : categoryColor(
          c.color == SpendCategory.builtinColor ? (builtinCategoryColors[c.id] ?? _fallbackCategoryColor) : c.color,
        );

  static const _fallbackCategoryColor = 0xFF9E9E9E;

  /// Colours of the built-in categories, by category id (ARGB). They were stored in lib/models/models.dart
  /// before WP7; built-in categories are never written to the data file, so moving them changes no saved data.
  static const builtinCategoryColors = <String, int>{
    'food': 0xFFE8743B,
    'groceries': 0xFF19A979,
    'transport': 0xFF5899DA,
    'fuel': 0xFFBF399E,
    'shopping': 0xFFED4A7B,
    'bills': 0xFF945ECF,
    'rent': 0xFF13A4B4,
    'health': 0xFFD9534F,
    'entertainment': 0xFF6C8893,
    'education': 0xFF2F6497,
    'emi': 0xFF8C564B,
    'invest': 0xFF2CA02C,
    'family': 0xFFF0AB00,
    'personal': 0xFFDC8EC0,
    'cash': 0xFF7F7F7F,
    'charges': 0xFFA05195,
    'salary': 0xFF19A979,
    'other': 0xFF9E9E9E,
    uncategorized: 0xFFBDBDBD,
  };

  /// Colours offered for a new custom category (ARGB; the pick is stored with the category).
  static const categoryPalette = <int>[
    0xFFE8743B,
    0xFF19A979,
    0xFF5899DA,
    0xFFBF399E,
    0xFFED4A7B,
    0xFF945ECF,
    0xFF13A4B4,
    0xFFD9534F,
    0xFF6C8893,
    0xFF2F6497,
    0xFF8C564B,
    0xFFF0AB00,
  ];

  /// A category colour adjusted for contrast on this background, keeping its hue.
  Color categoryColor(int argb) {
    final hsl = HSLColor.fromColor(Color(argb));
    if (isDark) {
      return hsl
          .withLightness(hsl.lightness.clamp(0.58, 0.78))
          .withSaturation(math.min(hsl.saturation, 0.85))
          .toColor();
    }
    return hsl.withLightness(hsl.lightness.clamp(0.25, 0.5)).toColor();
  }

  @override
  AppTokens copyWith({Color? bg, Color? surface, Color? border, Color? primary, Color? textHi}) => AppTokens(
    brightness: brightness,
    bg: bg ?? this.bg,
    glowDeep: glowDeep,
    glowBright: glowBright,
    glowStrength: glowStrength,
    surface: surface ?? this.surface,
    surfaceRaised: surfaceRaised,
    sheet: sheet,
    border: border ?? this.border,
    primary: primary ?? this.primary,
    gradient: gradient,
    accent: accent,
    textHi: textHi ?? this.textHi,
    textMid: textMid,
    textLo: textLo,
    success: success,
    danger: danger,
    warn: warn,
    chart: chart,
  );

  @override
  AppTokens lerp(AppTokens? other, double t) {
    if (other == null) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t) ?? a;
    List<Color> l(List<Color> a, List<Color> b) => [
      for (var i = 0; i < a.length; i++) c(a[i], safeIndex(b, i) ?? a[i]),
    ];
    return AppTokens(
      brightness: t < 0.5 ? brightness : other.brightness,
      bg: c(bg, other.bg),
      glowDeep: c(glowDeep, other.glowDeep),
      glowBright: c(glowBright, other.glowBright),
      glowStrength: glowStrength + (other.glowStrength - glowStrength) * t,
      surface: c(surface, other.surface),
      surfaceRaised: c(surfaceRaised, other.surfaceRaised),
      sheet: c(sheet, other.sheet),
      border: c(border, other.border),
      primary: c(primary, other.primary),
      gradient: l(gradient, other.gradient),
      accent: c(accent, other.accent),
      textHi: c(textHi, other.textHi),
      textMid: c(textMid, other.textMid),
      textLo: c(textLo, other.textLo),
      success: c(success, other.success),
      danger: c(danger, other.danger),
      warn: c(warn, other.warn),
      chart: l(chart, other.chart),
    );
  }
}

/// The app theme for [b], built from [AppTokens]. Scaffolds and app bars are transparent so the
/// [GlowBackground] shows through.
ThemeData buildTheme(Brightness b) {
  final t = b == Brightness.dark ? AppTokens.dark : AppTokens.light;
  final scheme = ColorScheme.fromSeed(seedColor: t.primary, brightness: b).copyWith(
    primary: t.primary,
    onPrimary: Colors.white,
    secondary: t.accent,
    error: t.danger,
    onError: Colors.white,
    surface: t.sheet,
    onSurface: t.textHi,
    onSurfaceVariant: t.textMid,
    outline: t.textLo,
    outlineVariant: t.border,
    surfaceContainerLowest: t.surface,
    surfaceContainerLow: t.surface,
    surfaceContainer: t.surface,
    surfaceContainerHigh: t.surfaceRaised,
    surfaceContainerHighest: t.surfaceRaised,
  );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme, brightness: b);
  final text = base.textTheme.apply(bodyColor: t.textHi, displayColor: t.textHi);
  const pill = StadiumBorder();
  final glassSide = BorderSide(color: t.border);
  final sheetShape = RoundedRectangleBorder(
    borderRadius: const BorderRadius.vertical(top: Radius.circular(AppTokens.rLg)),
    side: glassSide,
  );
  final selectedFill = t.primary.withValues(alpha: t.isDark ? 0.22 : 0.14);
  return base.copyWith(
    extensions: [t],
    scaffoldBackgroundColor: Colors.transparent,
    canvasColor: t.sheet,
    textTheme: text,
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      foregroundColor: t.textHi,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleLarge?.copyWith(fontWeight: FontWeight.w600, color: t.textHi),
    ),
    cardTheme: CardThemeData(
      color: t.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTokens.rMd), side: glassSide),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: t.sheet,
      modalBackgroundColor: t.sheet,
      surfaceTintColor: Colors.transparent,
      shape: sheetShape,
      dragHandleColor: t.textLo,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: t.sheet,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTokens.rLg), side: glassSide),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: t.sheet,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTokens.rSm), side: glassSide),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: t.sheet,
      surfaceTintColor: Colors.transparent,
      indicatorColor: selectedFill,
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: const WidgetStatePropertyAll(pill),
        side: WidgetStatePropertyAll(glassSide),
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? selectedFill : t.surface,
        ),
        foregroundColor: WidgetStatePropertyAll(t.textHi),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: StadiumBorder(side: glassSide),
      side: glassSide,
      backgroundColor: t.surface,
      selectedColor: selectedFill,
      labelStyle: text.labelLarge?.copyWith(color: t.textHi),
      checkmarkColor: t.textHi,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: t.surfaceRaised,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppTokens.rLg), borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(AppTokens.rLg), borderSide: glassSide),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTokens.rLg),
        borderSide: BorderSide(color: t.primary, width: 1.5),
      ),
      hintStyle: TextStyle(color: t.textLo),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: pill,
        backgroundColor: t.primary,
        foregroundColor: Colors.white,
        minimumSize: const Size(64, 48),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: t.sheet,
      contentTextStyle: text.bodyMedium?.copyWith(color: t.textHi),
      actionTextColor: t.primary,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTokens.rSm), side: glassSide),
    ),
    dividerTheme: DividerThemeData(color: t.border, thickness: 1, space: 1),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: t.primary, linearTrackColor: t.surfaceRaised),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: t.primary,
      foregroundColor: Colors.white,
      shape: pill,
      elevation: 0,
      focusElevation: 0,
      hoverElevation: 0,
      highlightElevation: 0,
    ),
  );
}

/// Deep background with a soft blue radial glow at the top. Applied once, in `MaterialApp.builder`.
class GlowBackground extends StatelessWidget {
  final Widget child;
  const GlowBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(color: t.bg),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0, -1.15),
            radius: 1.25,
            colors: [
              t.glowBright.withValues(alpha: t.glowStrength),
              t.glowDeep.withValues(alpha: t.glowStrength * 0.8),
              t.bg.withValues(alpha: 0),
            ],
            stops: const [0, 0.45, 1],
          ),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0, 1.3),
              radius: 0.9,
              colors: [
                t.glowBright.withValues(alpha: t.glowStrength * 0.35),
                t.bg.withValues(alpha: 0),
              ],
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// A translucent rounded card with a 1px light border. Same API as the old `SectionCard`.
/// No `BackdropFilter`, so it is cheap inside lists.
class GlassCard extends StatelessWidget {
  final String? title;
  final Widget child;
  final Widget? trailing;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  const GlassCard({
    super.key,
    this.title,
    required this.child,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(16, 14, 16, 16),
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final radius = BorderRadius.circular(AppTokens.rMd);
    return Material(
      color: t.surface,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: t.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      Expanded(child: Text(title!, style: t.title)),
                      ?trailing,
                    ],
                  ),
                ),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

/// The primary call to action: a full-width blue gradient button with a soft glow.
class GradientButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;

  /// False drops the soft glow underneath, for small buttons inside cards (it read as a hard lip there).
  final bool glow;
  const GradientButton({super.key, required this.label, this.icon, this.onPressed, this.glow = true});

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final enabled = onPressed != null;
    final radius = BorderRadius.circular(AppTokens.rMd);
    return Semantics(
      button: true,
      enabled: enabled,
      child: Opacity(
        opacity: enabled ? 1 : 0.45,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: t.primaryGradient,
            borderRadius: radius,
            boxShadow: [
              if (enabled && glow)
                BoxShadow(
                  color: t.primary.withValues(alpha: 0.35),
                  blurRadius: 28,
                  spreadRadius: -6,
                  offset: const Offset(0, 10),
                ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: radius,
              side: BorderSide(color: Colors.white.withValues(alpha: 0.18)),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPressed,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (icon != null) ...[Icon(icon, color: Colors.white, size: 20), const SizedBox(width: 8)],
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.label.copyWith(color: Colors.white, fontSize: 16),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A glass pill with an icon and a label, for quick actions.
class PillButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  const PillButton({super.key, required this.icon, required this.label, this.onPressed});

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Material(
      color: t.surfaceRaised,
      shape: StadiumBorder(side: BorderSide(color: t.border)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: t.textHi),
              const SizedBox(width: 8),
              Flexible(
                child: Text(label, style: t.label, overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small glass pill around [child], for chips such as the month picker and the account filter.
class GlassPill extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  const GlassPill({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
  });

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Material(
      color: t.surfaceRaised,
      shape: StadiumBorder(side: BorderSide(color: t.border)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: padding,
          child: IconTheme.merge(
            data: IconThemeData(color: t.textMid, size: 18),
            child: DefaultTextStyle.merge(style: t.label, child: child),
          ),
        ),
      ),
    );
  }
}

/// A round blue gradient button with an icon only, such as the Add button on Payments.
/// [tooltip] is also its Semantics label.
class GradientIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;
  const GradientIconButton({super.key, required this.icon, required this.tooltip, this.onPressed, this.size = 56});

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        excludeSemantics: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: t.primaryGradient,
            boxShadow: [
              BoxShadow(color: t.primary.withValues(alpha: 0.45), blurRadius: 20, offset: const Offset(0, 6)),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            shape: CircleBorder(side: BorderSide(color: Colors.white.withValues(alpha: 0.18))),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPressed,
              child: SizedBox.square(
                dimension: size,
                child: Icon(icon, color: Colors.white, size: size * 0.45),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One destination of a [PillNavBar].
class PillNavItem {
  final IconData icon;
  final String label;
  const PillNavItem(this.icon, this.label);
}

/// A floating, icon-only pill navigation bar. The selected tab sits in a glowing gradient circle.
/// Each icon has a tooltip and a Semantics label. Keeps `NavigationBar`'s selectedIndex/onSelected API.
class PillNavBar extends StatelessWidget {
  final List<PillNavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  const PillNavBar({super.key, required this.items, required this.selectedIndex, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppTokens.s4, 0, AppTokens.s4, AppTokens.s4),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppTokens.rPill),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: t.sheet.withValues(alpha: t.isDark ? 0.72 : 0.85),
                borderRadius: BorderRadius.circular(AppTokens.rPill),
                border: Border.all(color: t.border),
              ),
              child: SizedBox(
                height: 68,
                child: Row(
                  children: [
                    for (final (i, item) in items.indexed)
                      Expanded(child: _navButton(t, item, i == selectedIndex, () => onSelected(i))),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _navButton(AppTokens t, PillNavItem item, bool selected, VoidCallback onTap) {
    return Semantics(
      label: item.label,
      button: true,
      selected: selected,
      excludeSemantics: true,
      child: Tooltip(
        message: item.label,
        child: InkResponse(
          onTap: onTap,
          radius: 28,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: selected ? t.primaryGradient : null,
                boxShadow: [
                  if (selected) BoxShadow(color: t.primary.withValues(alpha: 0.6), blurRadius: 20, spreadRadius: 1),
                ],
              ),
              child: Icon(item.icon, size: 22, color: selected ? Colors.white : t.textMid),
            ),
          ),
        ),
      ),
    );
  }
}

/// A big thin amount with dimmed paise, and an optional change chip such as "▼ 12% vs Sep". Totals pass
/// `paise: false` and show whole rupees ([rupees]), so they match the same total everywhere else.
class HeroAmount extends StatelessWidget {
  final double value;

  /// Change as a fraction (0.12 = 12% more). Null hides the chip.
  final double? delta;

  /// Text after the percentage, such as "vs Sep".
  final String deltaLabel;

  /// For income a rise is good (green); for spending a fall is good (the default).
  final bool upIsGood;
  final String? label;

  /// False for totals and summaries: whole rupees, no paise part.
  final bool paise;
  const HeroAmount({
    super.key,
    required this.value,
    this.delta,
    this.deltaLabel = '',
    this.upIsGood = false,
    this.label,
    this.paise = true,
  });

  /// Splits a formatted amount into the rupee part and the paise part (with its dot).
  static (String, String) split(double v) {
    final s = inr2.format(v.abs());
    final dot = s.lastIndexOf('.');
    final sign = v < 0 ? '-' : '';
    return dot < 0 ? ('$sign$s', '') : ('$sign${s.substring(0, dot)}', s.substring(dot));
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final (whole, cents) = paise ? split(value) : (inr.format(rupees(value)), '');
    final style = t.heroAmount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (label != null) Text(label!, style: t.caption.copyWith(color: t.textMid, fontSize: 13)),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: whole, style: style),
              TextSpan(
                text: cents,
                style: style.copyWith(color: style.color?.withValues(alpha: 0.4)),
              ),
            ],
          ),
          semanticsLabel: '$whole$cents',
        ),
        if (delta != null && delta!.isFinite) ...[const SizedBox(height: 6), _chip(t, delta!)],
      ],
    );
  }

  Widget _chip(AppTokens t, double d) {
    final pct = (d.abs() * 100).round();
    final up = d > 0;
    final color = pct == 0 ? t.textMid : ((up == upIsGood) ? t.success : t.danger);
    // An icon, not "▲/▼": Roboto has no glyph for those triangles.
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 4, 10, 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(AppTokens.rPill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (pct != 0)
            Icon(
              up ? Icons.arrow_drop_up : Icons.arrow_drop_down,
              size: 18,
              color: color,
              semanticLabel: up ? 'up' : 'down',
            ),
          Flexible(
            child: Text(
              '$pct%${deltaLabel.isEmpty ? '' : ' $deltaLabel'}',
              style: t.caption.copyWith(color: color, fontWeight: FontWeight.w600),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// A tiny line chart with a gradient stroke and no axes.
class Sparkline extends StatelessWidget {
  final List<double> values;
  final double width, height;

  /// Stroke colours from left to right; defaults to the primary gradient.
  final List<Color>? colors;
  const Sparkline(this.values, {super.key, this.width = 64, this.height = 24, this.colors});

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return SizedBox(
      width: width,
      height: height,
      child: CustomPaint(painter: SparklinePainter(values, colors ?? [t.accent, t.primary])),
    );
  }
}

/// Paints [values] as a 1.5px line scaled to fit; a flat line when they are all equal or fewer than two.
class SparklinePainter extends CustomPainter {
  final List<double> values;
  final List<Color> colors;
  SparklinePainter(this.values, this.colors);

  @override
  void paint(Canvas canvas, Size size) {
    final v = values.where((x) => x.isFinite).toList();
    if (v.isEmpty || colors.isEmpty) return;
    final lo = v.reduce(math.min), hi = v.reduce(math.max);
    final span = hi - lo;
    const pad = 1.5;
    final h = size.height - pad * 2;
    double y(double x) => span == 0 ? size.height / 2 : pad + h - (x - lo) / span * h;
    final path = Path();
    if (v.length == 1) {
      path
        ..moveTo(0, y(v.first))
        ..lineTo(size.width, y(v.first));
    } else {
      for (var i = 0; i < v.length; i++) {
        final px = size.width * i / (v.length - 1);
        i == 0 ? path.moveTo(px, y(v[i])) : path.lineTo(px, y(v[i]));
      }
    }
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..shader = LinearGradient(colors: colors.length == 1 ? [colors.first, colors.first] : colors)
          .createShader(Offset.zero & size);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(SparklinePainter old) => old.values != values || old.colors != colors;
}

/// A round tinted badge with an icon, for categories.
class IconBadge extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;
  const IconBadge({super.key, required this.icon, required this.color, this.size = 40});

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color.withValues(alpha: t.isDark ? 0.18 : 0.14),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Icon(icon, size: size * 0.5, color: color),
    );
  }
}

/// An amount with its sign and colour: money out in the main text colour, money in green with "+".
class MoneyText extends StatelessWidget {
  final double amount;

  /// True for money received.
  final bool credit;
  final TextStyle? style;
  const MoneyText(this.amount, {super.key, this.credit = false, this.style});

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final base = t.amount.merge(style);
    return Text(
      '${credit ? '+' : '-'}${paymentMoney(amount.abs())}',
      style: base.copyWith(color: credit ? t.success : base.color),
    );
  }
}

/// Shared fl_chart styling, so every chart reads the same tokens.
class ChartStyle {
  final AppTokens t;
  ChartStyle(this.t);
  factory ChartStyle.of(BuildContext context) => ChartStyle(AppTokens.of(context));

  /// Fill for "spent" bars.
  LinearGradient get spentGradient =>
      LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [t.gradient[1], t.primary]);

  /// Colour for "received" bars.
  Color get received => t.accent;

  /// A dim baseline and nothing else.
  FlBorderData get border => FlBorderData(
    show: true,
    border: Border(bottom: BorderSide(color: t.border)),
  );

  TextStyle get axisLabel => t.caption.copyWith(fontSize: 11);
  TextStyle get tooltipText => t.caption.copyWith(color: t.textHi, fontWeight: FontWeight.w600);

  /// A glass tooltip for bar charts; [getTooltipItem] builds the text for one rod. Pass a closure: the
  /// standards test checks closures under this name for unguarded indexing.
  BarTouchTooltipData barTooltip({required GetBarTooltipItem getTooltipItem}) => BarTouchTooltipData(
    getTooltipItem: (group, groupIndex, rod, rodIndex) => getTooltipItem(group, groupIndex, rod, rodIndex),
    getTooltipColor: (_) => t.sheet,
    tooltipBorder: BorderSide(color: t.border),
    tooltipBorderRadius: BorderRadius.circular(AppTokens.rSm),
    fitInsideHorizontally: true,
    fitInsideVertically: true,
  );
}

/// What a screen shows instead of a grey box when it fails to draw (release builds). Installed as
/// `ErrorWidget.builder` in main.dart. See docs/wiki/grey-screen-in-release.md.
class ErrorPanel extends StatelessWidget {
  final String message;
  const ErrorPanel({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Material(
      color: t.bg,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppTokens.s6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.error_outline, size: 40, color: t.danger),
              const SizedBox(height: AppTokens.s3),
              Text('Something went wrong on this screen', style: t.title.copyWith(fontSize: 18)),
              const SizedBox(height: AppTokens.s2),
              Text(
                'Closing and reopening the app should clear it. Please send a screenshot of this message:',
                style: TextStyle(color: t.textMid),
              ),
              const SizedBox(height: AppTokens.s3),
              SelectableText(message, style: TextStyle(fontSize: 12, color: t.textHi)),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------------------------
// WP8 (Payments, txn sheet, edit screen): shared widgets added on 2026-11-05.
// ---------------------------------------------------------------------------------------------------------------

/// A glass filter pill that can be on or off, such as "Needs category" on Payments. Selected pills take a
/// blue tint and a blue border. [trailing] (for example an expand icon) marks a pill that opens a picker.
/// Semantics report it as a button with its selected state.
class FilterPill extends StatelessWidget {
  final String label;
  final IconData? icon;
  final Widget? trailing;
  final bool selected;
  final VoidCallback? onTap;
  const FilterPill({super.key, required this.label, this.icon, this.trailing, this.selected = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final fg = selected ? t.textHi : t.textMid;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? t.primary.withValues(alpha: t.isDark ? 0.22 : 0.14) : t.surfaceRaised,
        shape: StadiumBorder(side: BorderSide(color: selected ? t.primary.withValues(alpha: 0.6) : t.border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.fromLTRB(icon == null ? 14 : 10, 8, trailing == null ? 14 : 8, 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[Icon(icon, size: 16, color: selected ? t.primary : fg), const SizedBox(width: 6)],
                Text(label, style: t.label.copyWith(fontSize: 13, color: fg)),
                if (trailing != null) ...[
                  const SizedBox(width: 2),
                  IconTheme.merge(
                    data: IconThemeData(size: 18, color: fg),
                    child: trailing!,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------------------------
// WP9 additions (Budgets and Insights). Shared, so other screens may use them too.
// ---------------------------------------------------------------------------------------------------------------

/// The title row at the top of a tab screen that has no app bar, with an optional [trailing] action.
class ScreenHeader extends StatelessWidget {
  final String title;
  final Widget? trailing;
  const ScreenHeader({super.key, required this.title, this.trailing});

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: AppTokens.s2, bottom: AppTokens.s1),
      child: SizedBox(
        height: 40,
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(title, style: t.title.copyWith(fontSize: 22), maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

/// A tiny tinted label such as "NEW" next to a row title.
class TagPill extends StatelessWidget {
  final String text;
  final Color color;
  const TagPill(this.text, {super.key, required this.color});

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: t.isDark ? 0.18 : 0.14),
        borderRadius: BorderRadius.circular(AppTokens.rPill),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 0.4, color: color),
      ),
    );
  }
}

// =====================================================================================================
// WP10: grouped glass lists and glass sheets (More, its sub-pages, the import flow and the add menu).
// =====================================================================================================

/// A titled group of rows in one glass card, like a settings section. Rows are split by thin dividers
/// that start after the icon badge.
class GlassSection extends StatelessWidget {
  final String? title;
  final List<Widget> children;
  const GlassSection({super.key, this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(AppTokens.s1, 0, AppTokens.s1, AppTokens.s2),
            child: Semantics(
              header: true,
              child: Text(
                title!.toUpperCase(),
                style: t.caption.copyWith(fontWeight: FontWeight.w600, letterSpacing: 1.1),
              ),
            ),
          ),
        Material(
          color: t.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTokens.rMd),
            side: BorderSide(color: t.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final (i, c) in children.indexed) ...[if (i > 0) const Divider(indent: 68), c],
            ],
          ),
        ),
      ],
    );
  }
}

/// One row of a [GlassSection]: a round icon badge, a title, an optional grey subtitle and a trailing
/// widget (a chevron when tappable and nothing else is given). [danger] tints it red.
class GlassListTile extends StatelessWidget {
  final IconData icon;
  final Color? color;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool danger;
  final bool enabled;
  final int subtitleMaxLines;
  final double badgeSize;
  const GlassListTile({
    super.key,
    required this.icon,
    required this.title,
    this.color,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.danger = false,
    this.enabled = true,
    this.subtitleMaxLines = 2,
    this.badgeSize = 36,
  });

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final tint = danger ? t.danger : (color ?? t.primary);
    final tap = enabled ? onTap : null;
    return MergeSemantics(
      child: Semantics(
        button: onTap != null,
        enabled: enabled,
        child: Opacity(
          opacity: enabled ? 1 : 0.45,
          child: InkWell(
            onTap: tap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppTokens.s4, vertical: AppTokens.s3),
              child: Row(
                children: [
                  IconBadge(icon: icon, color: tint, size: badgeSize),
                  const SizedBox(width: AppTokens.s4),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: t.title.copyWith(color: danger ? t.danger : t.textHi)),
                        if (subtitle != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitle!,
                            maxLines: subtitleMaxLines,
                            overflow: TextOverflow.ellipsis,
                            style: t.caption.copyWith(fontSize: 13, height: 1.3),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (trailing != null) ...[
                    const SizedBox(width: AppTokens.s2),
                    trailing!,
                  ] else if (onTap != null) ...[
                    const SizedBox(width: AppTokens.s2),
                    Icon(Icons.chevron_right, size: 20, color: t.textLo),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows [builder] in a bottom sheet with a soft blue glow at the top, padded for the keyboard and
/// scrollable. With [dismissible] false it has no drag handle and cannot be swiped or tapped away.
Future<T?> showGlassSheet<T>({required BuildContext context, required WidgetBuilder builder, bool dismissible = true}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    // The handle is drawn below, inside the glow, so the glow covers the whole sheet.
    showDragHandle: false,
    isDismissible: dismissible,
    enableDrag: dismissible,
    builder: (c) {
      final t = AppTokens.of(c);
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(AppTokens.rLg)),
          gradient: RadialGradient(
            center: const Alignment(0, -1.3),
            radius: 1.2,
            colors: [
              t.glowBright.withValues(alpha: t.glowStrength * 0.55),
              t.sheet.withValues(alpha: 0),
            ],
          ),
        ),
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(AppTokens.s6, AppTokens.s3, AppTokens.s6, AppTokens.s4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: dismissible ? t.textLo : Colors.transparent,
                        borderRadius: BorderRadius.circular(AppTokens.rPill),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppTokens.s6),
                  builder(c),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// The top of a glass sheet: a large icon badge, a title and an optional line of body text, centred.
class SheetHeader extends StatelessWidget {
  final IconData icon;
  final Color? color;
  final String title;
  final String? subtitle;
  const SheetHeader({super.key, required this.icon, required this.title, this.color, this.subtitle});

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Column(
      children: [
        IconBadge(icon: icon, color: color ?? t.primary, size: 64),
        const SizedBox(height: AppTokens.s4),
        Text(title, textAlign: TextAlign.center, style: t.title.copyWith(fontSize: 20)),
        if (subtitle != null) ...[
          const SizedBox(height: AppTokens.s2),
          Text(subtitle!, textAlign: TextAlign.center, style: t.body),
        ],
      ],
    );
  }
}
