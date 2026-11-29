import 'dart:ui';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// Global scroll behavior eliminating mechanical elliptical overscroll glow
/// (`GlowingOverscrollIndicator`) while enabling smooth trackpad/mouse/touch scrolling.
class CamelliaScrollBehavior extends MaterialScrollBehavior {
  const CamelliaScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const <PointerDeviceKind>{
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
    PointerDeviceKind.trackpad,
  };

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return child;
  }
}

enum CamelliaLanguage { english, simplifiedChinese, traditionalChinese }

enum CamelliaThemeStyle {
  luminousSpace,
  editorialPaper,
  precisionConsole;

  String get labelKey => switch (this) {
    CamelliaThemeStyle.luminousSpace => 'Luminous Space',
    CamelliaThemeStyle.editorialPaper => 'Editorial Paper',
    CamelliaThemeStyle.precisionConsole => 'Precision Console',
  };
  String get descriptionKey => switch (this) {
    CamelliaThemeStyle.luminousSpace => 'Soft light and layered surfaces',
    CamelliaThemeStyle.editorialPaper => 'Warm paper and fine rules',
    CamelliaThemeStyle.precisionConsole => 'Precise grid and quick controls',
  };
  IconData get icon => switch (this) {
    CamelliaThemeStyle.luminousSpace => Icons.blur_on_rounded,
    CamelliaThemeStyle.editorialPaper => Icons.menu_book_outlined,
    CamelliaThemeStyle.precisionConsole => Icons.space_dashboard_rounded,
  };

  double get controlRadius => switch (this) {
    CamelliaThemeStyle.luminousSpace => 16,
    CamelliaThemeStyle.editorialPaper => 12,
    CamelliaThemeStyle.precisionConsole => 20,
  };
  double get surfaceRadius => switch (this) {
    CamelliaThemeStyle.luminousSpace => 26,
    CamelliaThemeStyle.editorialPaper => 20,
    CamelliaThemeStyle.precisionConsole => 24,
  };
  bool get layered => this == CamelliaThemeStyle.luminousSpace;
  BorderRadius shape(BorderRadius? requested, {bool surface = false}) {
    final radius = surface ? surfaceRadius : controlRadius;
    if (requested == BorderRadius.zero) return BorderRadius.zero;
    return switch (this) {
      CamelliaThemeStyle.luminousSpace =>
        requested ?? BorderRadius.circular(radius),
      CamelliaThemeStyle.editorialPaper => BorderRadius.only(
        topLeft: Radius.circular(radius),
        topRight: Radius.circular(radius * 1.45),
        bottomRight: Radius.circular(radius),
        bottomLeft: Radius.circular(radius * 0.72),
      ),
      CamelliaThemeStyle.precisionConsole => BorderRadius.circular(radius),
    };
  }

  static CamelliaThemeStyle fromString(String? value) {
    return switch (value) {
      'precisionConsole' => CamelliaThemeStyle.precisionConsole,
      'editorialPaper' => CamelliaThemeStyle.editorialPaper,
      _ => CamelliaThemeStyle.luminousSpace,
    };
  }
}

abstract final class CamelliaTypography {
  static const englishFamily = 'Inter';
  static const simplifiedFamily = 'CamelliaSansSC';
  static const traditionalFamily = 'CamelliaSansTC';

  static const latinUiFallbacks = <String>[
    '.SF Pro Text',
    'Inter',
    'Segoe UI Variable Text',
    'Segoe UI',
    'Roboto',
  ];

  static const systemFontFallbacks = <String>[
    'PingFang SC',
    'Microsoft YaHei',
    'Noto Sans CJK SC',
    'Source Han Sans SC',
    'WenQuanYi Micro Hei',
    'Heiti SC',
    'sans-serif',
  ];

  static CamelliaLanguage resolve({
    required String savedLanguage,
    required Locale systemLocale,
  }) {
    final saved = savedLanguage.trim().toLowerCase().replaceAll('_', '-');
    final system = <String>[
      systemLocale.languageCode,
      if (systemLocale.scriptCode != null) systemLocale.scriptCode!,
      if (systemLocale.countryCode != null) systemLocale.countryCode!,
    ].join('-').toLowerCase();
    final candidate = saved.isEmpty || saved == 'default' ? system : saved;
    if (!candidate.startsWith('zh')) return CamelliaLanguage.english;
    if (candidate.contains('hans')) {
      return CamelliaLanguage.simplifiedChinese;
    }
    if (candidate.contains('hant') ||
        candidate.contains('-tw') ||
        candidate.contains('-hk') ||
        candidate.contains('-mo')) {
      return CamelliaLanguage.traditionalChinese;
    }
    return CamelliaLanguage.simplifiedChinese;
  }

  static String family(CamelliaLanguage language) => switch (language) {
    CamelliaLanguage.english => englishFamily,
    CamelliaLanguage.simplifiedChinese => simplifiedFamily,
    CamelliaLanguage.traditionalChinese => traditionalFamily,
  };

  /// Enforces tabular numerals (`tabular-nums`) for device IDs, passcodes,
  /// live telemetry (ms / FPS / Mbps), and file transfer progress counters.
  static TextStyle tabular(TextStyle? base) =>
      (base ?? const TextStyle()).copyWith(
        fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
      );
}

abstract final class CamelliaColors {
  // Refined Sapphire-Indigo + Glacier-Aqua palette (WCAG AA+ across all 3 themes)
  static const indigo = Color(0xFF4F46E5);
  static const indigoStrong = Color(0xFF4338CA);
  static const indigoDark = Color(0xFF6063F1);
  static const indigo50 = Color(0x804F46E5);
  static const indigo80 = Color(0xCC4F46E5);
  static const indigoSoft = Color(0xFFEEF2FF);
  static const coral = Color(0xFFE11D48);
  static const coralStrong = Color(0xFFBE123C);
  static const azure = Color(0xFF3B82F6);
  static const azureStrong = Color(0xFF2563EB);
  static const aqua = Color(0xFF06B6D4);
  static const aquaStrong = Color(0xFF0891B2);
  static const orchid = Color(0xFF818CF8);
  static const sun = Color(0xFFD97706);
  static const sunStrong = Color(0xFFB45309);
  static const leaf = Color(0xFF10B981);

  // Remote-desktop semantic status tokens (WCAG AA+ balanced for glass overlays)
  static const statusOnlineLight = Color(0xFF10B981);
  static const statusOnlineDark = Color(0xFF34D399);
  static const statusOfflineLight = Color(0xFF94A3B8);
  static const statusOfflineDark = Color(0xFF64748B);
  static const statusOfflineMidnight = Color(0xFF52525B);
  static const statusConnectingLight = Color(0xFF3B82F6);
  static const statusConnectingDark = Color(0xFF60A5FA);
  static const statusHighLatencyLight = Color(0xFFD97706);
  static const statusHighLatencyDark = Color(0xFFFBBF24);
  static const statusEncryptedLight = Color(0xFF0891B2);
  static const statusEncryptedDark = Color(0xFF22D3EE);
  static const statusAlertLight = Color(0xFFE11D48);
  static const statusAlertDark = Color(0xFFFB7185);

  static const portalBlue = Color(0xFF38BDF8);
  static const portalIndigo = indigo;
  static const portalGlow = aqua;
  static const portalPlateLight = Color(0xFFF3F6FF);
  static const portalPlateDark = Color(0xFF111827);
  static const portalPlateBorderLight = Color(0xFFD5DFEC);
  static const portalPlateBorderDark = Color(0xFF2B3A55);
  static const portalCutoutLight = Color(0xFFF8FAFF);
  static const portalCutoutDark = Color(0xFF080D18);

  static const lightCanvas = Color(0xFFF4F7FB);
  static const lightSurface = Color(0xFFFCFDFF);
  static const lightInset = Color(0xFFEEF2F7);
  static const lightRaised = Color(0xFFFFFFFF);
  static const lightBorder = Color(0xFFD5DFEC);
  static const lightBorderStrong = Color(0xFFBCC9DB);
  static const lightText = Color(0xFF0F172A);
  static const lightMuted = Color(0xFF526077);
  static const lightErrorBanner = Color(0xFFFFF1F2);

  static const darkCanvas = Color(0xFF080D18);
  static const darkSurface = Color(0xFF101829);
  static const darkInset = Color(0xFF162136);
  static const darkRaised = Color(0xFF1C2942);
  static const darkBorder = Color(0xFF2B3A55);
  static const darkBorderStrong = Color(0xFF3B4E70);
  static const darkText = Color(0xFFF1F5F9);
  static const darkMuted = Color(0xFF94A3B8);
  static const darkErrorBanner = Color(0xFF3A1222);

  // OLED Pure Black (Midnight) surface ramp
  static const midnightCanvas = Color(0xFF000000);
  static const midnightSurface = Color(0xFF0B0F19);
  static const midnightInset = Color(0xFF111726);
  static const midnightRaised = Color(0xFF161E2E);
  static const midnightBorder = Color(0xFF253047);
  static const midnightBorderStrong = Color(0xFF33415C);
  static const midnightText = Color(0xFFF8FAFC);
  static const midnightMuted = Color(0xFF94A3B8);
  static const midnightErrorBanner = Color(0xFF2E0D1B);

  static const lightAccentWash = indigoSoft;
  static const darkAccentWash = Color(0xFF242654);
  static const midnightAccentWash = Color(0xFF1C1E45);

  static const tooltipLightBg = Color(0xFF0F172A);
  static const tooltipDarkBg = Color(0xFF182234);
  static const tooltipText = Color(0xFFF8FAFC);

  static const shadowLight = Color(0x120F172A);
  static const shadowLightStrong = Color(0x240F172A);
  static const shadowDark = Color(0x52000000);
  static const shadowDarkStrong = Color(0x66000000);
  static const shadowMidnight = Color(0x80000000);
  static const shadowMidnightStrong = Color(0xA6000000);
}

/// Four-tier Soft Frosted Glass / Liquid Depth hierarchy.
enum CamelliaGlassLayer { canvas, sidebar, floating, modal }

/// Soft Frosted Glass material & specular edge tokens registered via [ThemeExtension].
class CamelliaGlassTokens extends ThemeExtension<CamelliaGlassTokens> {
  const CamelliaGlassTokens({
    required this.isMidnight,
    this.themeStyle = CamelliaThemeStyle.luminousSpace,
    required this.sidebarTint,
    required this.floatingTint,
    required this.modalTint,
    required this.sidebarBlur,
    required this.floatingBlur,
    required this.modalBlur,
    required this.specularTop,
    required this.specularBottom,
    required this.ambientShadow,
    required this.elevatedShadow,
    required this.hoverOverlay,
    required this.focusGlow,
    required this.statusOnline,
    required this.statusOffline,
    required this.statusConnecting,
    required this.statusHighLatency,
    required this.statusEncrypted,
    required this.statusAlert,
  });

  final bool isMidnight;
  final CamelliaThemeStyle themeStyle;
  final Color sidebarTint;
  final Color floatingTint;
  final Color modalTint;
  final double sidebarBlur;
  final double floatingBlur;
  final double modalBlur;
  final Color specularTop;
  final Color specularBottom;
  final Color ambientShadow;
  final Color elevatedShadow;
  final Color hoverOverlay;
  final Color focusGlow;
  final Color statusOnline;
  final Color statusOffline;
  final Color statusConnecting;
  final Color statusHighLatency;
  final Color statusEncrypted;
  final Color statusAlert;

  static const light = CamelliaGlassTokens(
    isMidnight: false,
    sidebarTint: Color(0xCCFFFFFF),
    floatingTint: Color(0xDCFCFDFF),
    modalTint: Color(0xEBFFFFFF),
    sidebarBlur: 18,
    floatingBlur: 20,
    modalBlur: 24,
    specularTop: Color(0xEBFFFFFF),
    specularBottom: Color(0x4CB8C8DF),
    ambientShadow: Color(0x140F172A),
    elevatedShadow: Color(0x260F172A),
    hoverOverlay: Color(0x124F46E5),
    focusGlow: Color(0x404F46E5),
    statusOnline: CamelliaColors.statusOnlineLight,
    statusOffline: CamelliaColors.statusOfflineLight,
    statusConnecting: CamelliaColors.statusConnectingLight,
    statusHighLatency: CamelliaColors.statusHighLatencyLight,
    statusEncrypted: CamelliaColors.statusEncryptedLight,
    statusAlert: CamelliaColors.statusAlertLight,
  );

  static const dark = CamelliaGlassTokens(
    isMidnight: false,
    sidebarTint: Color(0xBD101829),
    floatingTint: Color(0xCC142035),
    modalTint: Color(0xE318243B),
    sidebarBlur: 18,
    floatingBlur: 20,
    modalBlur: 24,
    specularTop: Color(0x45FFFFFF),
    specularBottom: Color(0x14FFFFFF),
    ambientShadow: Color(0x52000000),
    elevatedShadow: Color(0x73000000),
    hoverOverlay: Color(0x1AFFFFFF),
    focusGlow: Color(0x52818CF8),
    statusOnline: CamelliaColors.statusOnlineDark,
    statusOffline: CamelliaColors.statusOfflineDark,
    statusConnecting: CamelliaColors.statusConnectingDark,
    statusHighLatency: CamelliaColors.statusHighLatencyDark,
    statusEncrypted: CamelliaColors.statusEncryptedDark,
    statusAlert: CamelliaColors.statusAlertDark,
  );

  static const midnight = CamelliaGlassTokens(
    isMidnight: true,
    sidebarTint: Color(0xD1080B13),
    floatingTint: Color(0xDE0B0F19),
    modalTint: Color(0xED111726),
    sidebarBlur: 18,
    floatingBlur: 20,
    modalBlur: 24,
    specularTop: Color(0x3DFFFFFF),
    specularBottom: Color(0x12FFFFFF),
    ambientShadow: Color(0x80000000),
    elevatedShadow: Color(0xA6000000),
    hoverOverlay: Color(0x1CFFFFFF),
    focusGlow: Color(0x5C818CF8),
    statusOnline: CamelliaColors.statusOnlineDark,
    statusOffline: CamelliaColors.statusOfflineMidnight,
    statusConnecting: CamelliaColors.statusConnectingDark,
    statusHighLatency: CamelliaColors.statusHighLatencyDark,
    statusEncrypted: CamelliaColors.statusEncryptedDark,
    statusAlert: CamelliaColors.statusAlertDark,
  );

  static CamelliaGlassTokens of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<CamelliaGlassTokens>() ??
        (theme.brightness == Brightness.dark ? dark : light);
  }

  Color tintFor(CamelliaGlassLayer layer) => switch (layer) {
    CamelliaGlassLayer.canvas => sidebarTint,
    CamelliaGlassLayer.sidebar => sidebarTint,
    CamelliaGlassLayer.floating => floatingTint,
    CamelliaGlassLayer.modal => modalTint,
  };

  double blurFor(CamelliaGlassLayer layer) => switch (layer) {
    CamelliaGlassLayer.canvas => 0,
    CamelliaGlassLayer.sidebar => sidebarBlur,
    CamelliaGlassLayer.floating => floatingBlur,
    CamelliaGlassLayer.modal => modalBlur,
  };

  @override
  CamelliaGlassTokens copyWith({
    bool? isMidnight,
    CamelliaThemeStyle? themeStyle,
    Color? sidebarTint,
    Color? floatingTint,
    Color? modalTint,
    double? sidebarBlur,
    double? floatingBlur,
    double? modalBlur,
    Color? specularTop,
    Color? specularBottom,
    Color? ambientShadow,
    Color? elevatedShadow,
    Color? hoverOverlay,
    Color? focusGlow,
    Color? statusOnline,
    Color? statusOffline,
    Color? statusConnecting,
    Color? statusHighLatency,
    Color? statusEncrypted,
    Color? statusAlert,
  }) {
    return CamelliaGlassTokens(
      isMidnight: isMidnight ?? this.isMidnight,
      themeStyle: themeStyle ?? this.themeStyle,
      sidebarTint: sidebarTint ?? this.sidebarTint,
      floatingTint: floatingTint ?? this.floatingTint,
      modalTint: modalTint ?? this.modalTint,
      sidebarBlur: sidebarBlur ?? this.sidebarBlur,
      floatingBlur: floatingBlur ?? this.floatingBlur,
      modalBlur: modalBlur ?? this.modalBlur,
      specularTop: specularTop ?? this.specularTop,
      specularBottom: specularBottom ?? this.specularBottom,
      ambientShadow: ambientShadow ?? this.ambientShadow,
      elevatedShadow: elevatedShadow ?? this.elevatedShadow,
      hoverOverlay: hoverOverlay ?? this.hoverOverlay,
      focusGlow: focusGlow ?? this.focusGlow,
      statusOnline: statusOnline ?? this.statusOnline,
      statusOffline: statusOffline ?? this.statusOffline,
      statusConnecting: statusConnecting ?? this.statusConnecting,
      statusHighLatency: statusHighLatency ?? this.statusHighLatency,
      statusEncrypted: statusEncrypted ?? this.statusEncrypted,
      statusAlert: statusAlert ?? this.statusAlert,
    );
  }

  @override
  CamelliaGlassTokens lerp(
    ThemeExtension<CamelliaGlassTokens>? other,
    double t,
  ) {
    if (other is! CamelliaGlassTokens) return this;
    return CamelliaGlassTokens(
      isMidnight: t < 0.5 ? isMidnight : other.isMidnight,
      themeStyle: t < 0.5 ? themeStyle : other.themeStyle,
      sidebarTint: Color.lerp(sidebarTint, other.sidebarTint, t)!,
      floatingTint: Color.lerp(floatingTint, other.floatingTint, t)!,
      modalTint: Color.lerp(modalTint, other.modalTint, t)!,
      sidebarBlur: lerpDouble(sidebarBlur, other.sidebarBlur, t)!,
      floatingBlur: lerpDouble(floatingBlur, other.floatingBlur, t)!,
      modalBlur: lerpDouble(modalBlur, other.modalBlur, t)!,
      specularTop: Color.lerp(specularTop, other.specularTop, t)!,
      specularBottom: Color.lerp(specularBottom, other.specularBottom, t)!,
      ambientShadow: Color.lerp(ambientShadow, other.ambientShadow, t)!,
      elevatedShadow: Color.lerp(elevatedShadow, other.elevatedShadow, t)!,
      hoverOverlay: Color.lerp(hoverOverlay, other.hoverOverlay, t)!,
      focusGlow: Color.lerp(focusGlow, other.focusGlow, t)!,
      statusOnline: Color.lerp(statusOnline, other.statusOnline, t)!,
      statusOffline: Color.lerp(statusOffline, other.statusOffline, t)!,
      statusConnecting: Color.lerp(
        statusConnecting,
        other.statusConnecting,
        t,
      )!,
      statusHighLatency: Color.lerp(
        statusHighLatency,
        other.statusHighLatency,
        t,
      )!,
      statusEncrypted: Color.lerp(statusEncrypted, other.statusEncrypted, t)!,
      statusAlert: Color.lerp(statusAlert, other.statusAlert, t)!,
    );
  }
}

/// Physics-damped spring curve adapter for tactile Apple-like motion.
class CamelliaSpringCurve extends Curve {
  const CamelliaSpringCurve({
    this.mass = 1.0,
    this.stiffness = 380.0,
    this.damping = 28.0,
  });

  final double mass;
  final double stiffness;
  final double damping;

  @override
  double transformInternal(double t) {
    final simulation = SpringSimulation(
      SpringDescription(mass: mass, stiffness: stiffness, damping: damping),
      0.0,
      1.0,
      0.0,
    );
    return simulation.x(t * 0.55).clamp(0.0, 1.08);
  }
}

abstract final class CamelliaSpace {
  static const xxs = 4.0;
  static const xs = 8.0;
  static const sm = 12.0;
  static const md = 16.0;
  static const lg = 24.0;
  static const xl = 32.0;
  static const xxl = 48.0;
}

abstract final class CamelliaRadius {
  static const control = 10.0;
  static const surface = 14.0;
  static const sheet = 18.0;
  static const pill = 999.0;
  static const status = 10.0;
}

abstract final class CamelliaMotion {
  static const hover = Duration(milliseconds: 120);
  static const feedback = Duration(milliseconds: 160);
  static const state = Duration(milliseconds: 220);
  static const content = Duration(milliseconds: 240);
  static const modal = Duration(milliseconds: 280);
  static const route = Duration(milliseconds: 300);
  static const enter = Curves.easeOutCubic;
  static const exit = Curves.easeInCubic;
  static const standard = Curves.easeInOutCubic;
  static const springSnappy = CamelliaSpringCurve(
    stiffness: 460.0,
    damping: 32.0,
  );
  static const springGentle = CamelliaSpringCurve(
    stiffness: 300.0,
    damping: 26.0,
  );
  static const springBouncy = CamelliaSpringCurve(
    stiffness: 380.0,
    damping: 20.0,
  );

  /// Honors OS Reduce Motion preference by degrading animations to instant fade.
  static bool reduceMotion(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  static Duration resolve(BuildContext context, Duration normal) {
    if (reduceMotion(context)) return Duration.zero;
    final style = CamelliaGlassTokens.of(context).themeStyle;
    final factor = switch (style) {
      CamelliaThemeStyle.luminousSpace => 1.0,
      CamelliaThemeStyle.editorialPaper => 0.75,
      CamelliaThemeStyle.precisionConsole => 0.5,
    };
    return Duration(microseconds: (normal.inMicroseconds * factor).round());
  }
}

abstract final class CamelliaTheme {
  static ThemeData build({
    required Brightness brightness,
    required bool desktopDensity,
    bool oledMidnight = false,
    CamelliaThemeStyle themeStyle = CamelliaThemeStyle.luminousSpace,
    String fontFamily = CamelliaTypography.simplifiedFamily,
    List<String> fontFamilyFallback = CamelliaTypography.systemFontFallbacks,
    List<ThemeExtension<dynamic>> extensions = const [],
  }) {
    final dark = brightness == Brightness.dark;
    final midnight = dark && oledMidnight;

    final paper = themeStyle == CamelliaThemeStyle.editorialPaper;
    final console = themeStyle == CamelliaThemeStyle.precisionConsole;
    Color tone(int light, int darkTone, int black) => Color(
      midnight
          ? black
          : dark
          ? darkTone
          : light,
    );
    final canvas = paper
        ? tone(0xFFF5F0E6, 0xFF25221D, 0xFF100F0C)
        : console
        ? tone(0xFFEAF0F2, 0xFF151C22, 0xFF05090C)
        : tone(0xFFF3F7FC, 0xFF101923, 0xFF050B12);
    final surface = paper
        ? tone(0xFFFFFCF5, 0xFF302C25, 0xFF191710)
        : console
        ? tone(0xFFF6FAFB, 0xFF1D272E, 0xFF0D141A)
        : tone(0xFFFFFFFF, 0xFF1B2938, 0xFF0D1723);
    final inset = paper
        ? tone(0xFFECE5D8, 0xFF242019, 0xFF100F0C)
        : console
        ? tone(0xFFE1E9EC, 0xFF121B22, 0xFF080F14)
        : tone(0xFFECF2FA, 0xFF142130, 0xFF09111C);
    final raised = paper
        ? tone(0xFFFFFEF9, 0xFF39342B, 0xFF252118)
        : console
        ? tone(0xFFFFFFFF, 0xFF26343D, 0xFF16232D)
        : tone(0xFFFBFDFF, 0xFF26374A, 0xFF172638);
    final border = paper
        ? tone(0xFFCEC5B3, 0xFF5A5144, 0xFF443B2F)
        : console
        ? tone(0xFFABBDC5, 0xFF435762, 0xFF304650)
        : tone(0xFFD4DFEF, 0xFF3A4C63, 0xFF293D53);
    final text = paper
        ? (dark ? const Color(0xFFF5EEE0) : const Color(0xFF302B23))
        : (dark ? const Color(0xFFEAF1F8) : const Color(0xFF1D2A39));
    final muted = paper
        ? (dark ? const Color(0xFFC2B7A4) : const Color(0xFF665E50))
        : (dark ? const Color(0xFFA9BBCB) : const Color(0xFF526373));
    final primary = paper
        ? (dark ? const Color(0xFFA4C39A) : const Color(0xFF3E624A))
        : console
        ? (dark ? const Color(0xFF63D9D2) : const Color(0xFF006B73))
        : (dark ? const Color(0xFF94BAFF) : const Color(0xFF275ECE));
    final accentInk = primary;
    final secondary = paper
        ? (dark ? const Color(0xFFD7AD8C) : const Color(0xFF945231))
        : console
        ? (dark ? const Color(0xFFE9C47C) : const Color(0xFF795316))
        : (dark ? const Color(0xFF9ACFD8) : const Color(0xFF296B80));
    final primaryContainer = Color.alphaBlend(
      primary.withValues(alpha: dark ? 0.15 : 0.09),
      surface,
    );
    final onPrimaryContainer = text;
    final baseGlass = midnight
        ? CamelliaGlassTokens.midnight
        : dark
        ? CamelliaGlassTokens.dark
        : CamelliaGlassTokens.light;
    final glassTokens = baseGlass.copyWith(
      themeStyle: themeStyle,
      sidebarTint: paper || console ? canvas : canvas.withValues(alpha: 0.94),
      floatingTint: paper || console
          ? surface
          : surface.withValues(alpha: 0.94),
      modalTint: raised,
      sidebarBlur: paper || console ? 0 : 14,
      floatingBlur: 0,
      modalBlur: paper || console ? 0 : 18,
      specularTop: paper || console
          ? border
          : Color.alphaBlend(Colors.white.withValues(alpha: 0.36), border),
      specularBottom: border,
      ambientShadow: console
          ? Colors.transparent
          : paper
          ? const Color(0x100F0B07)
          : Colors.black.withValues(alpha: dark ? 0.2 : 0.045),
      elevatedShadow: paper || console
          ? Colors.transparent
          : Colors.black.withValues(alpha: dark ? 0.3 : 0.09),
      hoverOverlay: primary.withValues(alpha: dark ? 0.10 : 0.065),
      focusGlow: primary.withValues(alpha: 0.45),
    );
    final mergedExtensions = List<ThemeExtension<dynamic>>.of(extensions);
    if (!mergedExtensions.any((e) => e is CamelliaGlassTokens)) {
      mergedExtensions.insert(0, glassTokens);
    }
    final scheme =
        ColorScheme.fromSeed(
          seedColor: primary,
          brightness: brightness,
        ).copyWith(
          primary: primary,
          onPrimary: dark ? canvas : Colors.white,
          primaryContainer: primaryContainer,
          onPrimaryContainer: onPrimaryContainer,
          secondary: secondary,
          onSecondary: dark ? canvas : Colors.white,
          secondaryContainer: Color.alphaBlend(
            secondary.withValues(alpha: dark ? 0.16 : 0.10),
            surface,
          ),
          onSecondaryContainer: onPrimaryContainer,
          tertiary: dark
              ? CamelliaColors.statusEncryptedDark
              : CamelliaColors.aquaStrong,
          onTertiary: dark ? const Color(0xFF082F49) : Colors.white,
          tertiaryContainer: dark
              ? const Color(0xFF132C38)
              : const Color(0xFFE0F7FA),
          surface: surface,
          onSurface: text,
          surfaceContainerLowest: canvas,
          surfaceContainerLow: surface,
          surfaceContainer: inset,
          surfaceContainerHigh: raised,
          surfaceContainerHighest: raised,
          onSurfaceVariant: muted,
          outline: border,
          outlineVariant: border.withValues(alpha: dark ? 0.72 : 0.82),
          error: dark
              ? CamelliaColors.statusAlertDark
              : CamelliaColors.statusAlertLight,
          onError: dark ? CamelliaColors.lightText : Colors.white,
        );
    final isCjk =
        fontFamily == CamelliaTypography.simplifiedFamily ||
        fontFamily == CamelliaTypography.traditionalFamily;
    final effectiveFallbacks = fontFamily == CamelliaTypography.englishFamily
        ? <String>[
            ...CamelliaTypography.latinUiFallbacks,
            ...fontFamilyFallback,
          ]
        : fontFamilyFallback;
    TextStyle style(
      double size,
      FontWeight weight, {
      double height = 1.35,
      double tracking = 0,
      Color? color,
    }) {
      final adjustedTracking = isCjk && tracking < 0 ? 0.0 : tracking;
      const adjustedWeight = FontWeight.w400;
      return TextStyle(
        fontFamily: fontFamily,
        fontFamilyFallback: effectiveFallbacks,
        fontSize: size,
        fontWeight: adjustedWeight,
        height: height,
        leadingDistribution: TextLeadingDistribution.even,
        color: color ?? text,
        letterSpacing: adjustedTracking,
      );
    }

    // Apple-inspired scale: tightened tracking for Latin, clean spacing for CJK,
    // regular body text with generous line height and normalized CJK weights.
    TextStyle heading(double size, double height) {
      final base = style(
        size,
        FontWeight.w400,
        height: height,
        tracking: console ? 0.1 : -0.4,
      );
      return paper
          ? base.copyWith(
              fontFamily: 'Georgia',
              fontFamilyFallback: [
                'Noto Serif',
                fontFamily,
                ...effectiveFallbacks,
              ],
            )
          : base;
    }

    final textTheme = TextTheme(
      displaySmall: heading(32, 1.16),
      headlineMedium: heading(28, 1.22),
      headlineSmall: heading(24, 1.25),
      titleLarge: heading(paper ? 22 : (console ? 18 : 20), 1.24),
      titleMedium: style(
        paper
            ? 18
            : console
            ? 15
            : 16,
        FontWeight.w400,
        height: 1.3,
        tracking: console ? 0.3 : -0.1,
      ),
      titleSmall: style(14, FontWeight.w400),
      bodyLarge: style(16, FontWeight.w400, height: 1.45),
      bodyMedium: style(14, FontWeight.w400, height: 1.42),
      bodySmall: style(12, FontWeight.w400, height: 1.4, color: muted),
      labelLarge: style(14, FontWeight.w400, height: 1.2),
      labelMedium: style(12, FontWeight.w400, height: 1.2),
      labelSmall: style(11, FontWeight.w400, height: 1.2, color: muted),
    );
    final controlHeight = desktopDensity ? 44.0 : 48.0;
    final controlShape = RoundedRectangleBorder(
      borderRadius: themeStyle.shape(null),
    );
    final surfaceShape = RoundedRectangleBorder(
      borderRadius: themeStyle.shape(null, surface: true),
      side: BorderSide(color: border),
    );
    final buttonPadding = EdgeInsets.symmetric(
      horizontal: desktopDensity ? 16 : 18,
      vertical: desktopDensity ? 10 : 12,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: fontFamily,
      fontFamilyFallback: effectiveFallbacks,
      colorScheme: scheme,
      scaffoldBackgroundColor: canvas,
      canvasColor: canvas,
      cardColor: surface,
      dividerColor: border,
      disabledColor: muted.withValues(alpha: 0.45),
      focusColor: primary.withValues(alpha: dark ? 0.28 : 0.18),
      hoverColor: primaryContainer.withValues(alpha: dark ? 0.72 : 0.64),
      highlightColor: Colors.transparent,
      splashColor: Colors.transparent,
      splashFactory: NoSplash.splashFactory,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      textTheme: textTheme,
      primaryTextTheme: textTheme,
      iconTheme: IconThemeData(color: muted, size: 21),
      primaryIconTheme: IconThemeData(color: primary, size: 21),
      appBarTheme: AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: !desktopDensity,
        backgroundColor: Colors.transparent,
        foregroundColor: text,
        surfaceTintColor: Colors.transparent,
        toolbarHeight: desktopDensity ? 64 : 64,
        titleTextStyle: textTheme.titleMedium,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: inset,
        isDense: false,
        contentPadding: EdgeInsets.symmetric(
          horizontal: 14,
          vertical: desktopDensity ? 12 : 14,
        ),
        hintStyle: textTheme.bodyMedium?.copyWith(color: muted),
        labelStyle: textTheme.bodyMedium?.copyWith(color: muted),
        floatingLabelStyle: textTheme.labelMedium?.copyWith(color: accentInk),
        border: OutlineInputBorder(
          borderRadius: themeStyle.shape(null),
          borderSide: BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: themeStyle.shape(null),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: themeStyle.shape(null),
          borderSide: BorderSide(color: accentInk, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: themeStyle.shape(null),
          borderSide: BorderSide(color: scheme.error),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          minimumSize: WidgetStatePropertyAll(Size(0, controlHeight)),
          padding: WidgetStatePropertyAll(buttonPadding),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) return inset;
            return primary;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) return muted;
            return scheme.onPrimary;
          }),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          splashFactory: NoSplash.splashFactory,
          textStyle: WidgetStatePropertyAll(textTheme.labelLarge),
          shape: WidgetStatePropertyAll(controlShape),
          elevation: const WidgetStatePropertyAll(0),
          animationDuration: CamelliaMotion.feedback,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: Size(0, controlHeight),
          padding: buttonPadding,
          backgroundColor: primary,
          foregroundColor: Colors.white,
          disabledBackgroundColor: inset,
          disabledForegroundColor: muted,
          elevation: 0,
          splashFactory: NoSplash.splashFactory,
          shape: controlShape,
          textStyle: textTheme.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: Size(0, controlHeight),
          padding: buttonPadding,
          foregroundColor: text,
          backgroundColor: surface,
          side: BorderSide(color: border),
          splashFactory: NoSplash.splashFactory,
          shape: controlShape,
          textStyle: textTheme.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: Size(0, controlHeight),
          padding: buttonPadding,
          foregroundColor: accentInk,
          splashFactory: NoSplash.splashFactory,
          shape: controlShape,
          textStyle: textTheme.labelLarge,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: Size.square(controlHeight),
          foregroundColor: muted,
          hoverColor: primaryContainer,
          highlightColor: Colors.transparent,
          focusColor: Colors.transparent,
          splashFactory: NoSplash.splashFactory,
          side: BorderSide.none,
          shape: controlShape,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          minimumSize: WidgetStatePropertyAll(Size(0, controlHeight)),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return primaryContainer;
            return surface;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return onPrimaryContainer;
            }
            return muted;
          }),
          side: WidgetStatePropertyAll(BorderSide(color: border)),
          shape: WidgetStatePropertyAll(controlShape),
          textStyle: WidgetStatePropertyAll(textTheme.labelMedium),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return Colors.white;
          return muted;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return primary;
          return inset;
        }),
        trackOutlineColor: WidgetStatePropertyAll(border),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        fillColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.selected) ? primary : surface;
        }),
        side: BorderSide(color: border, width: 1.2),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.selected) ? primary : muted;
        }),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: surface,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: surfaceShape,
      ),
      dialogTheme: DialogThemeData(
        elevation: 24,
        backgroundColor: raised,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.black.withValues(alpha: dark ? 0.48 : 0.18),
        shape: surfaceShape,
        titleTextStyle: textTheme.titleLarge,
        contentTextStyle: textTheme.bodyMedium,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        elevation: 18,
        backgroundColor: raised,
        modalBackgroundColor: raised,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: border,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(CamelliaRadius.sheet),
          ),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        elevation: 12,
        color: raised,
        surfaceTintColor: Colors.transparent,
        textStyle: textTheme.bodyMedium,
        shape: surfaceShape,
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          elevation: const WidgetStatePropertyAll(12),
          backgroundColor: WidgetStatePropertyAll(raised),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shape: WidgetStatePropertyAll(surfaceShape),
        ),
      ),
      menuBarTheme: MenuBarThemeData(
        style: MenuStyle(
          elevation: const WidgetStatePropertyAll(10),
          backgroundColor: WidgetStatePropertyAll(raised),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shadowColor: WidgetStatePropertyAll(
            Colors.black.withValues(alpha: dark ? 0.42 : 0.16),
          ),
          shape: WidgetStatePropertyAll(surfaceShape),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: desktopDensity
            ? const Duration(milliseconds: 450)
            : Duration.zero,
        showDuration: const Duration(seconds: 2),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: dark
              ? CamelliaColors.tooltipDarkBg
              : CamelliaColors.tooltipLightBg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: Colors.white.withValues(alpha: dark ? 0.14 : 0.08),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.42 : 0.18),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        textStyle: style(
          12,
          FontWeight.w400,
          color: CamelliaColors.tooltipText,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 68,
        elevation: 0,
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: primaryContainer,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: states.contains(WidgetState.selected) ? 24 : 22,
            color: states.contains(WidgetState.selected) ? accentInk : muted,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => style(
            11,
            FontWeight.w400,
            color: states.contains(WidgetState.selected) ? text : muted,
          ),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        elevation: 0,
        backgroundColor: surface,
        indicatorColor: primaryContainer,
        selectedIconTheme: IconThemeData(color: accentInk, size: 23),
        unselectedIconTheme: IconThemeData(color: muted, size: 21),
        selectedLabelTextStyle: style(12, FontWeight.w400, color: text),
        unselectedLabelTextStyle: style(12, FontWeight.w400, color: muted),
      ),
      tabBarTheme: TabBarThemeData(
        dividerColor: border,
        indicatorColor: accentInk,
        indicatorSize: TabBarIndicatorSize.label,
        labelColor: text,
        unselectedLabelColor: muted,
        labelStyle: textTheme.labelLarge,
        unselectedLabelStyle: textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w400,
        ),
      ),
      listTileTheme: ListTileThemeData(
        dense: false,
        minTileHeight: desktopDensity ? 48 : 56,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
        iconColor: muted,
        textColor: text,
        shape: controlShape,
        selectedColor: text,
        selectedTileColor: primaryContainer,
      ),
      chipTheme: ChipThemeData(
        side: BorderSide(color: border),
        shape: const StadiumBorder(),
        backgroundColor: inset,
        selectedColor: primaryContainer,
        labelStyle: textTheme.labelMedium!,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      ),
      dividerTheme: DividerThemeData(color: border, thickness: 1, space: 1),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: accentInk,
        linearTrackColor: inset,
        circularTrackColor: inset,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        elevation: 12,
        backgroundColor: dark
            ? CamelliaColors.tooltipDarkBg
            : CamelliaColors.tooltipLightBg,
        contentTextStyle: style(
          14,
          FontWeight.w400,
          color: CamelliaColors.tooltipText,
        ),
        actionTextColor: const Color(0xFFA5B4FC),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(themeStyle.surfaceRadius),
          side: BorderSide(
            color: Colors.white.withValues(alpha: dark ? 0.14 : 0.08),
          ),
        ),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: WidgetStatePropertyAll(desktopDensity ? 6 : 4),
        radius: const Radius.circular(3),
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.dragged)) return primary;
          if (states.contains(WidgetState.hovered)) return muted;
          return muted.withValues(alpha: 0.55);
        }),
      ),
      extensions: mergedExtensions,
    );
  }
}

class CamelliaBackdrop extends StatelessWidget {
  const CamelliaBackdrop({super.key, required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final glass = CamelliaGlassTokens.of(context);
    final content = DefaultTextHeightBehavior(
      textHeightBehavior: const TextHeightBehavior(
        leadingDistribution: TextLeadingDistribution.even,
      ),
      child: Padding(padding: padding ?? EdgeInsets.zero, child: child),
    );
    final base = glass.isMidnight
        ? CamelliaColors.midnightCanvas
        : theme.scaffoldBackgroundColor;
    return RepaintBoundary(
      child: ColoredBox(
        color: base,
        child: glass.isMidnight
            ? content
            : CustomPaint(
                painter: _ThemeBackdropPainter(
                  base,
                  glass.themeStyle,
                  dark,
                  false,
                ),
                child: content,
              ),
      ),
    );
  }
}

class CamelliaThemePreview extends StatelessWidget {
  const CamelliaThemePreview(this.style, {super.key});

  final CamelliaThemeStyle style;

  @override
  Widget build(BuildContext context) {
    final current = Theme.of(context);
    final midnight = CamelliaGlassTokens.of(context).isMidnight;
    final preview = CamelliaTheme.build(
      brightness: current.brightness,
      desktopDensity: true,
      oledMidnight: midnight,
      themeStyle: style,
    );
    final shape = style.shape(null);
    return ExcludeSemantics(
      child: Container(
        width: 64,
        height: 44,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(borderRadius: shape),
        foregroundDecoration: BoxDecoration(
          borderRadius: shape,
          border: Border.all(color: preview.colorScheme.outline),
        ),
        child: CustomPaint(
          painter: _ThemeBackdropPainter(
            preview.scaffoldBackgroundColor,
            style,
            current.brightness == Brightness.dark,
            midnight,
          ),
          child: Icon(style.icon, size: 22, color: preview.colorScheme.primary),
        ),
      ),
    );
  }
}

class _ThemeBackdropPainter extends CustomPainter {
  const _ThemeBackdropPainter(this.base, this.style, this.dark, this.midnight);

  final Color base;
  final CamelliaThemeStyle style;
  final bool dark;
  final bool midnight;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = base);

    void glow(Color color, Alignment origin, double radius, double intensity) {
      canvas.drawRect(
        rect,
        Paint()
          ..shader = RadialGradient(
            center: origin,
            radius: radius,
            colors: [
              color.withValues(alpha: intensity),
              color.withValues(alpha: 0),
            ],
          ).createShader(rect),
      );
    }

    switch (style) {
      case CamelliaThemeStyle.luminousSpace:
        glow(
          const Color(0xFF7E9FFF),
          const Alignment(-0.9, -0.9),
          1.35,
          midnight ? 0.10 : 0.26,
        );
        glow(
          const Color(0xFF5CCCCD),
          const Alignment(0.85, -0.45),
          0.95,
          midnight ? 0.07 : 0.20,
        );
        glow(
          const Color(0xFFA893EA),
          const Alignment(0.58, 1.1),
          1.2,
          midnight ? 0.05 : 0.15,
        );
      case CamelliaThemeStyle.editorialPaper:
        final warm = dark ? const Color(0xFFBF8764) : const Color(0xFFCC9765);
        glow(warm, const Alignment(0.9, -0.95), 1.1, midnight ? 0.05 : 0.17);
        for (final step in [0.0, 0.12, 0.24]) {
          final sweep = Path()
            ..moveTo(size.width * (0.4 + step), 0)
            ..quadraticBezierTo(
              size.width * (0.79 + step),
              size.height * 0.21,
              size.width,
              size.height * (0.12 + step),
            );
          canvas.drawPath(
            sweep,
            Paint()
              ..color = warm.withValues(alpha: midnight ? 0.08 : 0.20)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.25
              ..strokeCap = StrokeCap.round,
          );
        }
      case CamelliaThemeStyle.precisionConsole:
        final mint = dark ? const Color(0xFF68DACC) : const Color(0xFF2B8881);
        glow(mint, const Alignment(1, -0.7), 1, midnight ? 0.07 : 0.16);
        final spacing = size.width < 100 ? 7.0 : 21.0;
        for (var column = 0; column < 12; column++) {
          for (var row = 0; row < 8; row++) {
            final x = size.width - (column + 0.65) * spacing;
            final y = (row + 0.65) * spacing;
            if (x < 0 || y > size.height) continue;
            final fade = (1 - column / 12) * (1 - row / 8);
            canvas.drawCircle(
              Offset(x, y),
              size.width < 100 ? 0.9 : 1.2,
              Paint()
                ..color = mint.withValues(
                  alpha: fade * (midnight ? 0.23 : 0.40),
                ),
            );
          }
        }
    }
  }

  @override
  bool shouldRepaint(covariant _ThemeBackdropPainter old) =>
      old.base != base ||
      old.style != style ||
      old.dark != dark ||
      old.midnight != midnight;
}

class CamelliaPageHeader extends StatelessWidget {
  const CamelliaPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.actions = const [],
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (leading != null) ...[leading!, const SizedBox(width: 12)],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge,
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
        if (actions.isNotEmpty) ...[
          const SizedBox(width: 16),
          Wrap(spacing: 8, children: actions),
        ],
      ],
    );
  }
}

class CamelliaSection extends StatelessWidget {
  const CamelliaSection({
    super.key,
    required this.child,
    this.title,
    this.description,
    this.trailing,
    this.padding = const EdgeInsets.all(16),
    this.margin = EdgeInsets.zero,
    this.accent,
  });

  final Widget child;
  final String? title;
  final String? description;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = CamelliaGlassTokens.of(context);
    final skin = glass.themeStyle;
    final radius = skin.shape(null, surface: true);
    final scheme = theme.colorScheme;
    final headerDecoration = switch (skin) {
      CamelliaThemeStyle.luminousSpace => const BoxDecoration(),
      CamelliaThemeStyle.editorialPaper => BoxDecoration(
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      CamelliaThemeStyle.precisionConsole => BoxDecoration(
        color: scheme.primaryContainer,
      ),
    };
    return Padding(
      padding: margin,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: glass.floatingTint,
          borderRadius: radius,
          boxShadow: [
            BoxShadow(
              color: glass.ambientShadow,
              blurRadius: 16,
              spreadRadius: -2,
              offset: const Offset(0, 5),
            ),
            BoxShadow(
              color: glass.ambientShadow.withValues(
                alpha: glass.ambientShadow.a * 0.45,
              ),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: CustomPaint(
            foregroundPainter: _CamelliaSectionRimPainter(
              borderRadius: radius,
              topColor: glass.specularTop,
              bottomColor: glass.specularBottom,
            ),
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (title != null || description != null || trailing != null)
                    Container(
                      decoration: headerDecoration,
                      padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          // A Row measures non-flex children with an unbounded main
                          // axis. Bound the shared trailing slot before layouts such
                          // as OnlineStatusWidget introduce their own Flexible rows.
                          final availableWidth = constraints.hasBoundedWidth
                              ? constraints.maxWidth
                              : MediaQuery.sizeOf(context).width;
                          final trailingMaxWidth =
                              availableWidth.isFinite && availableWidth > 0
                              ? availableWidth / 2
                              : 0.0;
                          return Row(
                            children: [
                              if (accent != null)
                                Padding(
                                  padding: const EdgeInsets.only(right: 10),
                                  child: Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      color: accent,
                                      shape: BoxShape.circle,
                                      boxShadow: [
                                        BoxShadow(
                                          color: accent!.withValues(
                                            alpha: 0.32,
                                          ),
                                          blurRadius: 6,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (title != null)
                                      Text(
                                        title!,
                                        style:
                                            skin ==
                                                CamelliaThemeStyle
                                                    .editorialPaper
                                            ? theme.textTheme.titleLarge
                                            : theme.textTheme.titleMedium,
                                      ),
                                    if (description != null) ...[
                                      const SizedBox(height: 2),
                                      Text(
                                        description!,
                                        style: theme.textTheme.bodySmall,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              if (trailing != null)
                                ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: trailingMaxWidth,
                                  ),
                                  child: trailing!,
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                  Padding(padding: padding, child: child),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CamelliaSectionRimPainter extends CustomPainter {
  const _CamelliaSectionRimPainter({
    required this.borderRadius,
    required this.topColor,
    required this.bottomColor,
  });

  final BorderRadius borderRadius;
  final Color topColor;
  final Color bottomColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final rrect = borderRadius.toRRect(rect).deflate(0.45);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          topColor,
          Color.lerp(topColor, bottomColor, 0.55)!,
          bottomColor,
        ],
        stops: const [0.0, 0.45, 1.0],
      ).createShader(rect);
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(covariant _CamelliaSectionRimPainter oldDelegate) =>
      oldDelegate.borderRadius != borderRadius ||
      oldDelegate.topColor != topColor ||
      oldDelegate.bottomColor != bottomColor;
}

class CamelliaStatusDot extends StatelessWidget {
  const CamelliaStatusDot({super.key, required this.color, this.size = 10});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      image: true,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            color: Theme.of(context).colorScheme.surface,
            width: 2,
          ),
          boxShadow: [
            BoxShadow(color: color.withValues(alpha: 0.28), blurRadius: 5),
          ],
        ),
      ),
    );
  }
}
