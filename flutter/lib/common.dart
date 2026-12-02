import 'dart:async';
import 'dart:convert';
import 'dart:ui' show ImageFilter, lerpDouble;

import 'package:back_button_interceptor/back_button_interceptor.dart';
import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:camellia_remote_app/common/formatter/id_formatter.dart';
import 'package:camellia_remote_app/desktop/widgets/refresh_wrapper.dart';
import 'package:camellia_remote_app/desktop/widgets/tabbar_widget.dart';
import 'package:camellia_remote_app/main.dart';
import 'package:camellia_remote_app/models/peer_model.dart';
import 'package:camellia_remote_app/models/peer_tab_model.dart';
import 'package:camellia_remote_app/models/state_model.dart';
import 'package:camellia_remote_app/ui/camellia_design.dart';
import 'package:camellia_remote_app/ui/glass_components.dart';
import 'package:camellia_remote_app/utils/multi_window_manager.dart';
import 'package:camellia_remote_app/utils/platform_channel.dart';
import 'package:camellia_remote_app/utils/sanitizer.dart';
import 'package:get/get.dart';
import 'package:get/get_rx/src/rx_workers/utils/debouncer.dart';
import 'package:provider/provider.dart';
import 'package:uni_links/uni_links.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:window_manager/window_manager.dart';
import 'package:window_size/window_size.dart' as window_size;

import '../consts.dart';
import 'common/widgets/overlay.dart';
import 'common/widgets/dialog.dart' show ModernDialogHeader;
import 'common/widgets/adaptive_layout.dart';
import 'common/widgets/brand_shell.dart';
import 'mobile/pages/file_manager_page.dart';
import 'mobile/pages/remote_page.dart';
import 'mobile/pages/view_camera_page.dart';
import 'mobile/pages/terminal_page.dart';
import 'desktop/pages/remote_page.dart' as desktop_remote;
import 'desktop/pages/file_manager_page.dart' as desktop_file_manager;
import 'desktop/pages/view_camera_page.dart' as desktop_view_camera;
import 'package:camellia_remote_app/desktop/widgets/remote_toolbar.dart';
import 'models/model.dart';
import 'models/platform_model.dart';

import 'package:camellia_remote_app/native/common.dart'
    if (dart.library.html) 'package:camellia_remote_app/web/common.dart';
import 'package:camellia_remote_app/utils/http_service.dart' as http;

final globalKey = GlobalKey<NavigatorState>();

final isAndroid = isAndroid_;
final isIOS = isIOS_;
final isWindows = isWindows_;
final isMacOS = isMacOS_;
final isLinux = isLinux_;
final isDesktop = isDesktop_;
final isWeb = isWeb_;
final isWebDesktop = isWebDesktop_;
final isWebOnWindows = isWebOnWindows_;
final isWebOnLinux = isWebOnLinux_;
final isWebOnMacOs = isWebOnMacOS_;
var isMobile = isAndroid || isIOS;
var version = '';
int androidVersion = 0;

// Only used on Linux.
// `windowManager.setResizable(false)` will reset the window size to the default size on Linux.
// https://stackoverflow.com/questions/8193613/gtk-window-resize-disable-without-going-back-to-default
// So we need to use this flag to enable/disable resizable.
bool _linuxWindowResizable = true;

// Only used on Windows(window manager).
bool _ignoreDevicePixelRatio = true;

DesktopType? desktopType;

// Tolerance used for floating-point position comparisons to avoid precision errors.
const double _kPositionEpsilon = 1e-6;

bool get isMainDesktopWindow =>
    desktopType == DesktopType.main || desktopType == DesktopType.cm;

String get screenInfo => screenInfo_;

/// Check if the app is running with single view mode.
bool isSingleViewApp() {
  return desktopType == DesktopType.cm;
}

/// * debug or test only, DO NOT enable in release build
bool isTest = false;

typedef F = String Function(String);
typedef FMethod = String Function(String, dynamic);

typedef StreamEventHandler = Future<void> Function(Map<String, dynamic>);
typedef SessionID = UuidValue;
final iconHardDrive = MemoryImage(
  Uint8List.fromList(
    base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAMgAAADICAMAAACahl6sAAAAmVBMVEUAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAjHWqVAAAAMnRSTlMAv0BmzLJNXlhiUu2fxXDgu7WuSUUe29LJvpqUjX53VTstD7ilNujCqTEk5IYH+vEoFjKvAagAAAPpSURBVHja7d0JbhpBEIXhB3jYzb5vBgzYgO04df/DJXGUKMwU9ECmZ6pQfSfw028LCXW3YYwxxhhjjDHGGGOM0eZ9VV1MckdKWLM1bRQ/35GW/WxHHu1me6ShuyHvNl34VhlTKsYVeDWj1EzgUZ1S1DrAk/UDparZgxd9Sl0BHnxSBhpI3jfKQG2FpLUpE69I2ILikv1nsvygjBwPSNKYMlNHggqUoSKS80AZCnwHqQ1zCRvW+CRegwRFeFAMKKrtM8gTPJlzSfwFgT9dJom3IDN4VGaSeAryAK8m0SSeghTg1ZYiql6CjBDhO8mzlyAVhKhIwgXxrh5NojGIhyRckEdwpCdhgpSQgiWTRGMQNonGIGySp0SDvMDBX5KWxiB8Eo1BgE00SYJBykhNnkmSWJAcLpGaJNMgfJKyxiDAK4WNEwryhMtkJsk8CJtEYxA+icYgQIfCcgkEqcJNXhIRQdgkGoPwSTQG+e8khdu/7JOVREwQIKCwF41B2CQljUH4JLcH6SI+OUlEBQHa0SQag/BJNAbhkjxqDMIn0RgEeI4muSlID9eSkERgEKAVTaIxCJ9EYxA2ydVB8hCASVLRGAQYR5NoDMIn0RgEyFHYSGMQPonGII4kziCNvBgNJonEk4u3GAk8Sprk6eYaqbMDY0oKvUm5jfC/viGiSypV7+M3i2iDsAGpNEDYjlTa3W8RdR/r544g50ilnA0RxoZIE2NIXqQbhkAkGyKNDZHGhkhjQ6SxIdLYEGlsiDQ2JGTVeD0264U9zipPh7XOooffpA6pfNCXjxl4/c3pUzlChwzor53zwYYVfpI5pOV6LWFF/2jiJ5FDSs5jdY/0rwUAkUMeXWdBqnSqD0DikBqdqCHsjTvELm9In0IOri/0pwAEDtlSyNaRjAIAAoesKWTtuusxByBwCJp0oomwBXcYUuCQgE50ENajE4OvZAKHLB1/68Br5NqiyCGYOY8YRd77kTkEb64n7lZN+mOIX4QOwb5FX0ZVx3uOxwW+SB0CbBubemWP8/rlaaeRX+M3uUOuZENsiA25zIbYkPsZElBIHwL13U/PTjJ/cyOOEoVM3I+hziDQlELm7pPxw3eI8/7gPh1fpLA6xGnEeDDgO0UcIAzzM35HxLPIq5SXe9BLzOsj9eUaQqyXzxS1QFSfWM2cCANiHcAISJ0AnCKpUwTuIkkA3EeSInAXSQKcs1V18e24wlllUmQp9v9zXKeHi+akRAMOPVKhAqdPBZeUmnnEsO6QcJ0+4qmOSbBxFfGVRiTUqITrdKcCbyYO3/K4wX4+aQ+FfNjXhu3JfAVjjDHGGGOMMcYYY4xIPwCgfqT6TbhCLAAAAABJRU5ErkJggg==',
    ),
  ),
);

enum DesktopType {
  main,
  remote,
  fileTransfer,
  viewCamera,
  terminal,
  cm,
  portForward,
}

bool isDoubleEqual(double a, double b) {
  return (a - b).abs() < _kPositionEpsilon;
}

class IconFont {
  static const _family1 = 'Tabbar';
  static const _family2 = 'PeerSearchbar';
  static const _family3 = 'AddressBook';
  static const _family4 = 'DeviceGroup';
  static const _family5 = 'More';

  IconFont._();

  static const IconData max = IconData(0xe606, fontFamily: _family1);
  static const IconData restore = IconData(0xe607, fontFamily: _family1);
  static const IconData close = IconData(0xe668, fontFamily: _family1);
  static const IconData min = IconData(0xe609, fontFamily: _family1);
  static const IconData add = IconData(0xe664, fontFamily: _family1);
  static const IconData menu = IconData(0xe628, fontFamily: _family1);
  static const IconData search = IconData(0xe6a4, fontFamily: _family2);
  static const IconData roundClose = IconData(0xe6ed, fontFamily: _family2);
  static const IconData addressBook = IconData(0xe602, fontFamily: _family3);
  static const IconData deviceGroupOutline = IconData(
    0xe623,
    fontFamily: _family4,
  );
  static const IconData deviceGroupFill = IconData(
    0xe748,
    fontFamily: _family4,
  );
  static const IconData more = IconData(0xe609, fontFamily: _family5);
}

class ColorThemeExtension extends ThemeExtension<ColorThemeExtension> {
  const ColorThemeExtension({
    required this.border,
    required this.border2,
    required this.border3,
    required this.highlight,
    required this.drag_indicator,
    required this.shadow,
    required this.errorBannerBg,
    required this.me,
    required this.toastBg,
    required this.toastText,
    required this.divider,
  });

  final Color? border;
  final Color? border2;
  final Color? border3;
  final Color? highlight;
  final Color? drag_indicator;
  final Color? shadow;
  final Color? errorBannerBg;
  final Color? me;
  final Color? toastBg;
  final Color? toastText;
  final Color? divider;

  // Values are derived from the Camellia palette so screens still on this
  // legacy extension stay visually coherent with tokenized surfaces while
  // they migrate to AppVisual.
  static final light = ColorThemeExtension(
    border: CamelliaColors.lightBorder,
    border2: CamelliaColors.lightBorderStrong,
    border3: CamelliaColors.lightBorder.withValues(alpha: 0.7),
    highlight: CamelliaColors.lightInset,
    drag_indicator: CamelliaColors.lightMuted,
    shadow: Colors.black,
    errorBannerBg: CamelliaColors.lightErrorBanner,
    me: CamelliaColors.statusOnlineLight,
    toastBg: CamelliaColors.tooltipLightBg.withValues(alpha: 0.88),
    toastText: CamelliaColors.tooltipText,
    divider: CamelliaColors.lightBorder,
  );

  static final dark = ColorThemeExtension(
    border: CamelliaColors.darkBorder,
    border2: CamelliaColors.darkBorderStrong,
    border3: CamelliaColors.darkBorder.withValues(alpha: 0.7),
    highlight: CamelliaColors.darkInset,
    drag_indicator: CamelliaColors.darkMuted,
    shadow: Colors.black,
    errorBannerBg: CamelliaColors.darkErrorBanner,
    me: CamelliaColors.statusOnlineDark,
    toastBg: CamelliaColors.tooltipDarkBg.withValues(alpha: 0.90),
    toastText: CamelliaColors.tooltipText,
    divider: CamelliaColors.darkBorder,
  );

  static final midnight = ColorThemeExtension(
    border: CamelliaColors.midnightBorder,
    border2: CamelliaColors.midnightBorderStrong,
    border3: CamelliaColors.midnightBorder.withValues(alpha: 0.7),
    highlight: CamelliaColors.midnightInset,
    drag_indicator: CamelliaColors.midnightMuted,
    shadow: CamelliaColors.midnightCanvas,
    errorBannerBg: CamelliaColors.midnightErrorBanner,
    me: CamelliaColors.statusOnlineDark,
    toastBg: CamelliaColors.midnightRaised.withValues(alpha: 0.94),
    toastText: CamelliaColors.midnightText,
    divider: CamelliaColors.midnightBorder,
  );

  static ColorThemeExtension resolve(
    CamelliaThemeStyle style,
    Brightness brightness, {
    bool oledMidnight = false,
  }) {
    final theme = CamelliaTheme.build(
      brightness: brightness,
      desktopDensity: true,
      oledMidnight: oledMidnight,
      themeStyle: style,
    );
    final scheme = theme.colorScheme;
    return ColorThemeExtension(
      border: scheme.outline,
      border2: scheme.onSurfaceVariant,
      border3: scheme.outlineVariant,
      highlight: scheme.surfaceContainer,
      drag_indicator: scheme.onSurfaceVariant,
      shadow: Colors.black,
      errorBannerBg: scheme.errorContainer,
      me: scheme.primary,
      toastBg: scheme.surfaceContainerHighest,
      toastText: scheme.onSurface,
      divider: scheme.outline,
    );
  }

  @override
  ThemeExtension<ColorThemeExtension> copyWith({
    Color? border,
    Color? border2,
    Color? border3,
    Color? highlight,
    Color? drag_indicator,
    Color? shadow,
    Color? errorBannerBg,
    Color? me,
    Color? toastBg,
    Color? toastText,
    Color? divider,
  }) {
    return ColorThemeExtension(
      border: border ?? this.border,
      border2: border2 ?? this.border2,
      border3: border3 ?? this.border3,
      highlight: highlight ?? this.highlight,
      drag_indicator: drag_indicator ?? this.drag_indicator,
      shadow: shadow ?? this.shadow,
      errorBannerBg: errorBannerBg ?? this.errorBannerBg,
      me: me ?? this.me,
      toastBg: toastBg ?? this.toastBg,
      toastText: toastText ?? this.toastText,
      divider: divider ?? this.divider,
    );
  }

  @override
  ThemeExtension<ColorThemeExtension> lerp(
    ThemeExtension<ColorThemeExtension>? other,
    double t,
  ) {
    if (other is! ColorThemeExtension) {
      return this;
    }
    return ColorThemeExtension(
      border: Color.lerp(border, other.border, t),
      border2: Color.lerp(border2, other.border2, t),
      border3: Color.lerp(border3, other.border3, t),
      highlight: Color.lerp(highlight, other.highlight, t),
      drag_indicator: Color.lerp(drag_indicator, other.drag_indicator, t),
      shadow: Color.lerp(shadow, other.shadow, t),
      errorBannerBg: Color.lerp(errorBannerBg, other.errorBannerBg, t),
      me: Color.lerp(me, other.me, t),
      toastBg: Color.lerp(toastBg, other.toastBg, t),
      toastText: Color.lerp(toastText, other.toastText, t),
      divider: Color.lerp(divider, other.divider, t),
    );
  }
}

class AppDesignTokens extends ThemeExtension<AppDesignTokens> {
  const AppDesignTokens({
    required this.page,
    required this.surface,
    required this.surfaceContainer,
    required this.surfaceElevated,
    required this.border,
    required this.muted,
    required this.accentContainer,
    required this.secondary,
    required this.success,
    required this.warning,
    required this.danger,
    required this.info,
    required this.focusRing,
    required this.radiusSmall,
    required this.radiusMedium,
    required this.controlHeight,
    required this.touchTarget,
    required this.shadow,
    required this.shadowStrong,
  });

  final Color page;
  final Color surface;
  final Color surfaceContainer;
  final Color surfaceElevated;
  final Color border;
  final Color muted;
  final Color accentContainer;
  final Color secondary;
  final Color success;
  final Color warning;
  final Color danger;
  final Color info;
  final Color focusRing;
  final double radiusSmall;
  final double radiusMedium;
  final double controlHeight;
  final double touchTarget;
  final Color shadow;
  final Color shadowStrong;

  static const light = AppDesignTokens(
    page: CamelliaColors.lightCanvas,
    surface: CamelliaColors.lightSurface,
    surfaceContainer: CamelliaColors.lightInset,
    surfaceElevated: CamelliaColors.lightRaised,
    border: CamelliaColors.lightBorder,
    muted: CamelliaColors.lightMuted,
    accentContainer: CamelliaColors.lightAccentWash,
    secondary: CamelliaColors.indigoStrong,
    success: CamelliaColors.statusOnlineLight,
    warning: CamelliaColors.statusHighLatencyLight,
    danger: CamelliaColors.statusAlertLight,
    info: CamelliaColors.statusConnectingLight,
    focusRing: CamelliaColors.indigo,
    radiusSmall: CamelliaRadius.control,
    radiusMedium: CamelliaRadius.surface,
    controlHeight: 44,
    touchTarget: 48,
    shadow: CamelliaColors.shadowLight,
    shadowStrong: CamelliaColors.shadowLightStrong,
  );

  static const dark = AppDesignTokens(
    page: CamelliaColors.darkCanvas,
    surface: CamelliaColors.darkSurface,
    surfaceContainer: CamelliaColors.darkInset,
    surfaceElevated: CamelliaColors.darkRaised,
    border: CamelliaColors.darkBorder,
    muted: CamelliaColors.darkMuted,
    accentContainer: CamelliaColors.darkAccentWash,
    secondary: CamelliaColors.orchid,
    success: CamelliaColors.statusOnlineDark,
    warning: CamelliaColors.statusHighLatencyDark,
    danger: CamelliaColors.statusAlertDark,
    info: CamelliaColors.statusConnectingDark,
    focusRing: CamelliaColors.orchid,
    radiusSmall: CamelliaRadius.control,
    radiusMedium: CamelliaRadius.surface,
    controlHeight: 44,
    touchTarget: 48,
    shadow: CamelliaColors.shadowDark,
    shadowStrong: CamelliaColors.shadowDarkStrong,
  );

  static const midnight = AppDesignTokens(
    page: CamelliaColors.midnightCanvas,
    surface: CamelliaColors.midnightSurface,
    surfaceContainer: CamelliaColors.midnightInset,
    surfaceElevated: CamelliaColors.midnightRaised,
    border: CamelliaColors.midnightBorder,
    muted: CamelliaColors.midnightMuted,
    accentContainer: CamelliaColors.midnightAccentWash,
    secondary: CamelliaColors.orchid,
    success: CamelliaColors.statusOnlineDark,
    warning: CamelliaColors.statusHighLatencyDark,
    danger: CamelliaColors.statusAlertDark,
    info: CamelliaColors.statusConnectingDark,
    focusRing: CamelliaColors.orchid,
    radiusSmall: CamelliaRadius.control,
    radiusMedium: CamelliaRadius.surface,
    controlHeight: 44,
    touchTarget: 48,
    shadow: CamelliaColors.shadowMidnight,
    shadowStrong: CamelliaColors.shadowMidnightStrong,
  );

  static AppDesignTokens resolve(
    CamelliaThemeStyle style,
    Brightness brightness, {
    bool oledMidnight = false,
  }) {
    final theme = CamelliaTheme.build(
      brightness: brightness,
      desktopDensity: true,
      oledMidnight: oledMidnight,
      themeStyle: style,
    );
    final scheme = theme.colorScheme;
    final glass = theme.extension<CamelliaGlassTokens>()!;
    return AppDesignTokens(
      page: theme.scaffoldBackgroundColor,
      surface: scheme.surface,
      surfaceContainer: scheme.surfaceContainer,
      surfaceElevated: scheme.surfaceContainerHighest,
      border: scheme.outline,
      muted: scheme.onSurfaceVariant,
      accentContainer: scheme.primaryContainer,
      secondary: scheme.secondary,
      success: glass.statusOnline,
      warning: glass.statusHighLatency,
      danger: scheme.error,
      info: glass.statusConnecting,
      focusRing: scheme.primary,
      radiusSmall: style.controlRadius,
      radiusMedium: style.surfaceRadius,
      controlHeight: 44,
      touchTarget: 48,
      shadow: glass.ambientShadow,
      shadowStrong: glass.elevatedShadow,
    );
  }

  @override
  AppDesignTokens copyWith({
    Color? page,
    Color? surface,
    Color? surfaceContainer,
    Color? surfaceElevated,
    Color? border,
    Color? muted,
    Color? accentContainer,
    Color? secondary,
    Color? success,
    Color? warning,
    Color? danger,
    Color? info,
    Color? focusRing,
    double? radiusSmall,
    double? radiusMedium,
    double? controlHeight,
    double? touchTarget,
    Color? shadow,
    Color? shadowStrong,
  }) {
    return AppDesignTokens(
      page: page ?? this.page,
      surface: surface ?? this.surface,
      surfaceContainer: surfaceContainer ?? this.surfaceContainer,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      border: border ?? this.border,
      muted: muted ?? this.muted,
      accentContainer: accentContainer ?? this.accentContainer,
      secondary: secondary ?? this.secondary,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      danger: danger ?? this.danger,
      info: info ?? this.info,
      focusRing: focusRing ?? this.focusRing,
      radiusSmall: radiusSmall ?? this.radiusSmall,
      radiusMedium: radiusMedium ?? this.radiusMedium,
      controlHeight: controlHeight ?? this.controlHeight,
      touchTarget: touchTarget ?? this.touchTarget,
      shadow: shadow ?? this.shadow,
      shadowStrong: shadowStrong ?? this.shadowStrong,
    );
  }

  @override
  AppDesignTokens lerp(ThemeExtension<AppDesignTokens>? other, double t) {
    if (other is! AppDesignTokens) return this;
    return AppDesignTokens(
      page: Color.lerp(page, other.page, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceContainer: Color.lerp(
        surfaceContainer,
        other.surfaceContainer,
        t,
      )!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      border: Color.lerp(border, other.border, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      accentContainer: Color.lerp(accentContainer, other.accentContainer, t)!,
      secondary: Color.lerp(secondary, other.secondary, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      info: Color.lerp(info, other.info, t)!,
      focusRing: Color.lerp(focusRing, other.focusRing, t)!,
      radiusSmall: lerpDouble(radiusSmall, other.radiusSmall, t)!,
      radiusMedium: lerpDouble(radiusMedium, other.radiusMedium, t)!,
      controlHeight: lerpDouble(controlHeight, other.controlHeight, t)!,
      touchTarget: lerpDouble(touchTarget, other.touchTarget, t)!,
      shadow: Color.lerp(shadow, other.shadow, t)!,
      shadowStrong: Color.lerp(shadowStrong, other.shadowStrong, t)!,
    );
  }
}

enum CamelliaThemePreference { system, light, dark }

class MyTheme {
  MyTheme._();

  static const Color grayBg = CamelliaColors.lightCanvas;
  static const Color accent = CamelliaColors.indigo;
  static const Color accent50 = CamelliaColors.indigo50;
  static const Color accent80 = CamelliaColors.indigo80;
  static const Color canvasColor = CamelliaColors.darkCanvas;
  static const Color border = CamelliaColors.lightBorder;
  static const Color idColor = CamelliaColors.azureStrong;
  static const Color darkGray = CamelliaColors.lightMuted;
  static const Color cmIdColor = CamelliaColors.aquaStrong;
  static const Color dark = CamelliaColors.lightText;
  static const Color button = CamelliaColors.indigo;
  static const Color hoverBorder = CamelliaColors.indigo;

  static AppDesignTokens tokens(BuildContext context) {
    return AppVisual.tokens(context);
  }

  // ListTile
  static const ListTileThemeData listTileTheme = ListTileThemeData(
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(CamelliaRadius.control)),
    ),
  );

  static SwitchThemeData switchTheme() {
    return const SwitchThemeData();
  }

  static RadioThemeData radioTheme() {
    return const RadioThemeData();
  }

  // Checkbox
  static const CheckboxThemeData checkboxTheme = CheckboxThemeData(
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(5)),
    ),
  );

  // TextButton
  // Value is used to calculate "dialog.actionsPadding"
  static const double mobileTextButtonPaddingLR = 20;

  // TextButton on mobile needs a fixed padding, otherwise small buttons
  // like "OK" has a larger left/right padding.
  static TextButtonThemeData mobileTextButtonTheme = TextButtonThemeData(
    style: TextButton.styleFrom(
      padding: EdgeInsets.symmetric(horizontal: mobileTextButtonPaddingLR),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8.0)),
    ),
  );

  //tooltip
  static TooltipThemeData tooltipTheme() {
    return TooltipThemeData(
      waitDuration: (isDesktop || isWebDesktop)
          ? const Duration(milliseconds: 450)
          : Duration.zero,
      showDuration: const Duration(seconds: 2),
      exitDuration: const Duration(milliseconds: 120),
    );
  }

  // Dialogs
  static const double dialogPadding = 24;

  // padding bottom depends on content (some dialogs has no content)
  static EdgeInsets dialogTitlePadding({bool content = true}) {
    final double p = dialogPadding;

    return EdgeInsets.fromLTRB(p, p, p, content ? 0 : p);
  }

  // padding bottom depends on actions (mobile has dialogs without actions)
  static EdgeInsets dialogContentPadding({bool actions = true}) {
    final double p = dialogPadding;

    return (isDesktop || isWebDesktop)
        ? EdgeInsets.fromLTRB(p, p, p, actions ? (p - 4) : p)
        : EdgeInsets.fromLTRB(p, p, p, actions ? (p / 2) : p);
  }

  static EdgeInsets dialogActionsPadding() {
    final double p = dialogPadding;

    return (isDesktop || isWebDesktop)
        ? EdgeInsets.fromLTRB(p, 0, p, (p - 4))
        : EdgeInsets.fromLTRB(p, 0, (p - mobileTextButtonPaddingLR), (p / 2));
  }

  static EdgeInsets dialogButtonPadding = (isDesktop || isWebDesktop)
      ? EdgeInsets.only(left: dialogPadding)
      : EdgeInsets.only(left: dialogPadding / 3);

  static ScrollbarThemeData scrollbarTheme = ScrollbarThemeData(
    thickness: WidgetStateProperty.all(6),
    thumbColor: WidgetStateProperty.resolveWith<Color?>((states) {
      if (states.contains(WidgetState.dragged)) {
        return CamelliaColors.indigo;
      } else if (states.contains(WidgetState.hovered)) {
        return CamelliaColors.lightMuted;
      } else {
        return CamelliaColors.lightMuted.withValues(alpha: 0.55);
      }
    }),
    crossAxisMargin: 4,
  );

  static ScrollbarThemeData scrollbarThemeDark = scrollbarTheme.copyWith(
    thumbColor: WidgetStateProperty.resolveWith<Color?>((states) {
      if (states.contains(WidgetState.dragged)) {
        return CamelliaColors.orchid;
      } else if (states.contains(WidgetState.hovered)) {
        return CamelliaColors.darkMuted;
      } else {
        return CamelliaColors.darkMuted.withValues(alpha: 0.55);
      }
    }),
  );

  static const TabbarTheme midnightTabbarTheme = TabbarTheme(
    selectedTabIconColor: CamelliaColors.orchid,
    unSelectedTabIconColor: CamelliaColors.midnightMuted,
    selectedTextColor: CamelliaColors.midnightText,
    unSelectedTextColor: CamelliaColors.midnightMuted,
    selectedIconColor: CamelliaColors.midnightText,
    unSelectedIconColor: CamelliaColors.midnightMuted,
    dividerColor: CamelliaColors.midnightBorder,
    hoverColor: CamelliaColors.midnightAccentWash,
    closeHoverColor: CamelliaColors.midnightRaised,
    selectedTabBackgroundColor: CamelliaColors.midnightSurface,
  );

  static String get _fontFamily {
    var savedLanguage = '';
    try {
      savedLanguage = bind.mainGetLocalOption(key: kCommConfKeyLang);
    } catch (_) {
      // Native bindings are unavailable in isolated widget tests.
    }
    var locale = const Locale('en', 'US');
    try {
      locale = WidgetsBinding.instance.platformDispatcher.locale;
    } catch (_) {
      // English is the deterministic bootstrap fallback.
    }
    return CamelliaTypography.family(
      CamelliaTypography.resolve(
        savedLanguage: savedLanguage,
        systemLocale: locale,
      ),
    );
  }

  static bool _themeHydrated = false;

  /// Synchronously hydrates saved theme mode and theme style on cold start
  /// before the first frame renders, preventing startup flashes or requiring
  /// a visit to Settings before user preferences take effect.
  static void hydrateFromStorage() {
    try {
      final savedPref = bind.mainGetLocalOption(key: kCommConfKeyTheme);
      if (savedPref.trim().isNotEmpty) {
        themeNotifier.value = themePreferenceFromString(savedPref);
      }
    } catch (_) {}
    try {
      final savedStyle = bind.mainGetLocalOption(key: 'theme_style');
      if (savedStyle.trim().isNotEmpty) {
        themeStyleNotifier.value = CamelliaThemeStyle.fromString(savedStyle);
      }
    } catch (_) {}
    _themeHydrated = true;
  }

  static final ValueNotifier<CamelliaThemeStyle> themeStyleNotifier =
      ValueNotifier<CamelliaThemeStyle>(CamelliaThemeStyle.luminousSpace);

  static CamelliaThemeStyle getThemeStyle() {
    if (!_themeHydrated) {
      hydrateFromStorage();
    }
    return themeStyleNotifier.value;
  }

  static Future<void> changeThemeStyle(CamelliaThemeStyle style) async {
    _themeHydrated = true;
    themeStyleNotifier.value = style;
    await updateSystemWindowTheme();
    try {
      await bind.mainSetLocalOption(key: 'theme_style', value: style.name);
    } catch (_) {}

    final pref = themeNotifier.value;
    final persisted = switch (pref) {
      CamelliaThemePreference.light => 'light',
      CamelliaThemePreference.dark => 'dark',
      CamelliaThemePreference.system => defaultOptionTheme,
    };
    if (desktopType == DesktopType.main || isAndroid || isIOS || isWeb) {
      if (!isWeb) {
        try {
          unawaited(bind.mainChangeTheme(dark: persisted));
        } catch (_) {}
      }
    }
  }

  static ThemeData get lightTheme => CamelliaTheme.build(
    brightness: Brightness.light,
    desktopDensity: isDesktop || isWebDesktop,
    themeStyle: getThemeStyle(),
    fontFamily: _fontFamily,
    extensions: <ThemeExtension<dynamic>>[
      ColorThemeExtension.resolve(getThemeStyle(), Brightness.light),
      AppDesignTokens.resolve(getThemeStyle(), Brightness.light),
    ],
  );

  static ThemeData get darkTheme => CamelliaTheme.build(
    brightness: Brightness.dark,
    desktopDensity: isDesktop || isWebDesktop,
    themeStyle: getThemeStyle(),
    fontFamily: _fontFamily,
    extensions: <ThemeExtension<dynamic>>[
      ColorThemeExtension.resolve(getThemeStyle(), Brightness.dark),
      AppDesignTokens.resolve(getThemeStyle(), Brightness.dark),
    ],
  );

  static ThemeData get midnightTheme => CamelliaTheme.build(
    brightness: Brightness.dark,
    desktopDensity: isDesktop || isWebDesktop,
    oledMidnight: true,
    themeStyle: getThemeStyle(),
    fontFamily: _fontFamily,
    extensions: <ThemeExtension<dynamic>>[
      ColorThemeExtension.resolve(
        getThemeStyle(),
        Brightness.dark,
        oledMidnight: true,
      ),
      AppDesignTokens.resolve(
        getThemeStyle(),
        Brightness.dark,
        oledMidnight: true,
      ),
    ],
  );

  static final ValueNotifier<CamelliaThemePreference> themeNotifier =
      ValueNotifier<CamelliaThemePreference>(CamelliaThemePreference.system);

  static ThemeData get activeDarkTheme {
    if (!_themeHydrated) {
      hydrateFromStorage();
    }
    return darkTheme;
  }

  static CamelliaThemePreference getThemePreference() {
    try {
      final raw = bind.mainGetLocalOption(key: kCommConfKeyTheme);
      if (raw.trim().isEmpty && _themeHydrated) {
        return themeNotifier.value;
      }
      final pref = themePreferenceFromString(raw);
      if (!_themeHydrated && themeNotifier.value != pref) {
        themeNotifier.value = pref;
      }
      return _themeHydrated ? themeNotifier.value : pref;
    } catch (_) {
      return themeNotifier.value;
    }
  }

  static ThemeMode _themeModeForPreference(CamelliaThemePreference pref) {
    return switch (pref) {
      CamelliaThemePreference.light => ThemeMode.light,
      CamelliaThemePreference.dark => ThemeMode.dark,
      CamelliaThemePreference.system => ThemeMode.system,
    };
  }

  static ThemeMode getThemeModePreference() {
    if (_themeHydrated) {
      return _themeModeForPreference(themeNotifier.value);
    }
    try {
      final raw = bind.mainGetLocalOption(key: kCommConfKeyTheme);
      if (raw.trim().isEmpty) {
        return _themeModeForPreference(themeNotifier.value);
      }
      return themeModeFromString(raw);
    } catch (_) {
      return _themeModeForPreference(themeNotifier.value);
    }
  }

  static Future<void> changeThemePreference(
    CamelliaThemePreference preference,
  ) async {
    _themeHydrated = true;
    themeNotifier.value = preference;
    final persisted = switch (preference) {
      CamelliaThemePreference.light => 'light',
      CamelliaThemePreference.dark => 'dark',
      CamelliaThemePreference.system => defaultOptionTheme,
    };
    if (desktopType == DesktopType.main || isAndroid || isIOS || isWeb) {
      try {
        await bind.mainSetLocalOption(key: kCommConfKeyTheme, value: persisted);
      } catch (_) {}
      if (!isWeb) {
        try {
          unawaited(bind.mainChangeTheme(dark: persisted));
        } catch (_) {}
      }
    }
    await updateSystemWindowTheme();
  }

  static Future<void> changeDarkMode(ThemeMode mode) async {
    final pref = switch (mode) {
      ThemeMode.light => CamelliaThemePreference.light,
      ThemeMode.dark => CamelliaThemePreference.dark,
      ThemeMode.system => CamelliaThemePreference.system,
    };
    await changeThemePreference(pref);
  }

  static ThemeMode currentThemeMode() {
    final preference = getThemeModePreference();
    if (preference == ThemeMode.system) {
      if (WidgetsBinding.instance.platformDispatcher.platformBrightness ==
          Brightness.light) {
        return ThemeMode.light;
      } else {
        return ThemeMode.dark;
      }
    } else {
      return preference;
    }
  }

  static ColorThemeExtension color(BuildContext context) {
    return Theme.of(context).extension<ColorThemeExtension>()!;
  }

  static TabbarTheme tabbar(BuildContext context) {
    return TabbarTheme.of(context);
  }

  static CamelliaThemePreference themePreferenceFromString(String v) {
    switch (v.trim().toLowerCase()) {
      case 'light':
        return CamelliaThemePreference.light;
      case 'dark':
      case 'midnight':
      case 'oled':
        return CamelliaThemePreference.dark;
      default:
        return CamelliaThemePreference.system;
    }
  }

  static ThemeMode themeModeFromString(String v) {
    switch (v.trim().toLowerCase()) {
      case "light":
        return ThemeMode.light;
      case "dark":
      case "midnight":
      case "oled":
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }
}

enum AppTone { brand, secondary, info, success, warning, danger, neutral }

class AppVisual {
  AppVisual._();

  static const double radius = CamelliaRadius.surface;
  static const double compactRadius = CamelliaRadius.control;
  static const List<Color> connectGradient = [
    CamelliaColors.indigo,
    CamelliaColors.azure,
  ];
  static const List<Color> identityGradient = [
    CamelliaColors.indigoStrong,
    CamelliaColors.orchid,
  ];
  static const List<Color> securityGradient = [
    CamelliaColors.aquaStrong,
    CamelliaColors.aqua,
  ];
  static const List<Color> settingsGradient = [
    CamelliaColors.indigo,
    CamelliaColors.indigoStrong,
  ];
  static const List<Color> warningGradient = [
    CamelliaColors.sun,
    CamelliaColors.sunStrong,
  ];
  static const List<Color> auroraGradient = [
    CamelliaColors.indigo,
    CamelliaColors.aqua,
  ];
  static const List<Color> successGradient = [
    CamelliaColors.statusOnlineLight,
    CamelliaColors.aquaStrong,
  ];
  static const List<Color> focusGradient = [
    CamelliaColors.azure,
    CamelliaColors.orchid,
  ];

  static AppDesignTokens tokens(BuildContext context) =>
      Theme.of(context).extension<AppDesignTokens>() ??
      (isLight(context) ? AppDesignTokens.light : AppDesignTokens.dark);

  static bool isLight(BuildContext context) =>
      Theme.of(context).brightness == Brightness.light;

  static Color surface(BuildContext context) => tokens(context).surface;

  static Color raisedSurface(BuildContext context) =>
      tokens(context).surfaceElevated;

  static Color border(BuildContext context) => tokens(context).border;

  static Color subduedText(BuildContext context) => tokens(context).muted;

  static Color panel(BuildContext context) => tokens(context).surface;

  static Color inset(BuildContext context) => tokens(context).surfaceContainer;

  static Color tone(BuildContext context, AppTone tone) {
    final design = tokens(context);
    return switch (tone) {
      AppTone.brand => Theme.of(context).colorScheme.primary,
      AppTone.secondary => design.secondary,
      AppTone.info => design.info,
      AppTone.success => design.success,
      AppTone.warning => design.warning,
      AppTone.danger => design.danger,
      AppTone.neutral => design.muted,
    };
  }

  static Color toneContainer(BuildContext context, AppTone tone) {
    final color = tone == AppTone.brand
        ? tokens(context).accentContainer
        : AppVisual.tone(
            context,
            tone,
          ).withValues(alpha: isLight(context) ? 0.10 : 0.18);
    return color;
  }

  static List<BoxShadow> shadow(BuildContext context, {bool elevated = false}) {
    return [
      BoxShadow(
        color: elevated ? tokens(context).shadowStrong : tokens(context).shadow,
        blurRadius: elevated ? 18 : 8,
        offset: Offset(0, elevated ? 6 : 2),
      ),
    ];
  }

  static BoxDecoration pageDecoration(BuildContext context) =>
      BoxDecoration(color: tokens(context).page);

  static BoxDecoration surfaceDecoration(
    BuildContext context, {
    bool elevated = false,
    Gradient? gradient,
    Color? color,
  }) {
    return BoxDecoration(
      color: gradient == null
          ? color ?? (elevated ? raisedSurface(context) : surface(context))
          : null,
      gradient: gradient,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: border(context)),
      boxShadow: elevated ? shadow(context, elevated: true) : const [],
    );
  }

  static BoxDecoration panelDecoration(
    BuildContext context, {
    bool elevated = true,
  }) {
    return BoxDecoration(
      color: panel(context),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: border(context)),
      boxShadow: elevated ? shadow(context, elevated: true) : const [],
    );
  }
}

class AppAmbientBackground extends StatelessWidget {
  const AppAmbientBackground({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return CamelliaBackdrop(
      padding: padding,
      child: AnimatedContainer(
        duration: AppMotion.duration(context, AppMotion.stateChange),
        curve: Curves.easeOutCubic,
        child: child,
      ),
    );
  }
}

class AppSectionHeader extends StatelessWidget {
  const AppSectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.trailing,
    this.colors = AppVisual.connectGradient,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget? trailing;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (icon != null) ...[
          AppIconBadge(icon: icon!, colors: colors, size: 34, iconSize: 18),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontSize: 17,
                  fontWeight: FontWeight.w400,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 3),
                Text(
                  subtitle!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppVisual.subduedText(context),
                    height: 1.25,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 10), trailing!],
      ],
    );
  }
}

class AppStatusPill extends StatelessWidget {
  const AppStatusPill({
    super.key,
    required this.label,
    required this.color,
    this.icon = Icons.circle_rounded,
    this.busy = false,
  });

  final String label;
  final Color color;
  final IconData icon;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final bg = color.withValues(
      alpha: AppVisual.isLight(context) ? 0.13 : 0.22,
    );
    final showBusy = busy && !AppMotion.isReduced(context);
    return AnimatedContainer(
      duration: AppMotion.duration(context, AppMotion.stateChange),
      curve: Curves.easeOutCubic,
      constraints: const BoxConstraints(minHeight: 30),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(CamelliaRadius.status),
        border: Border.all(color: color.withValues(alpha: 0.34)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedSwitcher(
            duration: AppMotion.duration(context, AppMotion.feedback),
            transitionBuilder: (child, animation) =>
                FadeTransition(opacity: animation, child: child),
            child: showBusy
                ? SizedBox(
                    key: const ValueKey<bool>(true),
                    width: 10,
                    height: 10,
                    child: CircularProgressIndicator(
                      color: color,
                      strokeWidth: 1.5,
                    ),
                  )
                : Icon(
                    icon,
                    key: const ValueKey<bool>(false),
                    size: 10,
                    color: color,
                  ),
          ),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w400,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class AppSurface extends StatelessWidget {
  const AppSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(12),
    this.margin = EdgeInsets.zero,
    this.elevated = false,
    this.gradient,
    this.color,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final bool elevated;
  final Gradient? gradient;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final glass = CamelliaGlassTokens.of(context);
    final radius = BorderRadius.circular(AppVisual.radius);
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        color: gradient == null
            ? color ??
                  (elevated ? glass.floatingTint : AppVisual.surface(context))
            : null,
        gradient: gradient,
        borderRadius: radius,
        boxShadow: elevated
            ? [
                BoxShadow(
                  color: glass.ambientShadow,
                  blurRadius: 18,
                  spreadRadius: -2,
                  offset: const Offset(0, 6),
                ),
              ]
            : const [],
      ),
      child: CustomPaint(
        foregroundPainter: SpecularEdgePainter(
          borderRadius: radius,
          topColor: glass.specularTop,
          bottomColor: glass.specularBottom,
          strokeWidth: 0.85,
        ),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

class AppIconBadge extends StatefulWidget {
  const AppIconBadge({
    super.key,
    required this.icon,
    this.colors = AppVisual.connectGradient,
    this.size = 34,
    this.iconSize = 18,
    this.foregroundColor = Colors.white,
  });

  final IconData icon;
  final List<Color> colors;
  final double size;
  final double iconSize;
  final Color foregroundColor;

  @override
  State<AppIconBadge> createState() => _AppIconBadgeState();
}

class _AppIconBadgeState extends State<AppIconBadge> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: AppMotion.duration(context, AppMotion.hover),
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          color: widget.colors.first,
          borderRadius: BorderRadius.circular(AppVisual.compactRadius),
          border: Border.all(
            color: Colors.white.withValues(alpha: _hovered ? 0.38 : 0.18),
          ),
        ),
        child: Icon(
          widget.icon,
          size: widget.iconSize,
          color: widget.foregroundColor,
        ),
      ),
    );
  }
}

extension ParseToString on ThemeMode {
  String toShortString() {
    return toString().split('.').last;
  }
}

final ButtonStyle flatButtonStyle = TextButton.styleFrom(
  minimumSize: const Size(0, 40),
  padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 10.0),
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(CamelliaRadius.control)),
  ),
);

const List<Locale> supportedLocales = [
  Locale('en', 'US'),
  Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
  Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
  Locale('zh', 'CN'),
  Locale('zh', 'SG'),
  Locale('zh', 'TW'),
  Locale('zh', 'HK'),
  Locale('zh', 'MO'),
];

String formatDurationToTime(Duration duration) {
  var totalTime = duration.inSeconds;
  final secs = totalTime % 60;
  totalTime = (totalTime - secs) ~/ 60;
  final mins = totalTime % 60;
  totalTime = (totalTime - mins) ~/ 60;
  return "${totalTime.toString().padLeft(2, "0")}:${mins.toString().padLeft(2, "0")}:${secs.toString().padLeft(2, "0")}";
}

closeConnection({String? id}) {
  if (isAndroid || isIOS) {
    () async {
      await SystemChrome.setEnabledSystemUIMode(
        SystemUiMode.manual,
        overlays: SystemUiOverlay.values,
      );
      gFFI.chatModel.hideChatOverlay();
      Navigator.popUntil(globalKey.currentContext!, ModalRoute.withName("/"));
      stateGlobal.isInMainPage = true;
    }();
  } else {
    if (isWeb) {
      Navigator.popUntil(globalKey.currentContext!, ModalRoute.withName("/"));
      stateGlobal.isInMainPage = true;
    } else {
      final controller = Get.find<DesktopTabController>();
      if (controller.tabType == DesktopTabType.terminal &&
          controller.onCloseWindow != null) {
        // Terminal windows are scoped to one peer. The optional id passed to
        // closeConnection() is that peer id, not a terminal tab key
        // (${peerId}_${terminalId}). Closing from terminal dialogs should close
        // the peer's whole terminal window, including all terminal tabs.
        unawaited(
          controller.onCloseWindow!().catchError((e, _) {
            debugPrint('[closeConnection] Failed to close terminal window: $e');
          }),
        );
        return;
      }
      controller.closeBy(id);
    }
  }
}

Future<void> windowOnTop(int? id) async {
  if (!isDesktop) {
    return;
  }
  print("Bring window '$id' on top");
  if (id == null) {
    // main window
    if (stateGlobal.isMinimized) {
      await windowManager.restore();
    }
    await windowManager.show();
    await windowManager.focus();
    await remoteWindowManager.registerActiveWindow(kWindowMainId);
  } else {
    WindowController.fromWindowId(id)
      ..focus()
      ..show();
    remoteWindowManager.call(WindowType.Main, kWindowEventShow, {"id": id});
  }
}

typedef DialogBuilder =
    CustomAlertDialog Function(
      StateSetter setState,
      void Function([dynamic]) close,
      BuildContext context,
    );

class Dialog<T> {
  OverlayEntry? entry;
  Completer<T?> completer = Completer<T?>();

  Dialog();

  void complete(T? res) {
    try {
      if (!completer.isCompleted) {
        completer.complete(res);
      }
    } catch (e) {
      debugPrint("Dialog complete catch error: $e");
    } finally {
      entry?.remove();
    }
  }
}

class OverlayKeyState {
  final _overlayKey = GlobalKey<OverlayState>();

  /// use global overlay by default
  OverlayState? get state =>
      _overlayKey.currentState ?? globalKey.currentState?.overlay;

  GlobalKey<OverlayState>? get key => _overlayKey;
}

class _AnimatedDialogBackdrop extends StatefulWidget {
  const _AnimatedDialogBackdrop({
    required this.child,
    required this.useAnimation,
  });

  final Widget child;
  final bool useAnimation;

  @override
  State<_AnimatedDialogBackdrop> createState() =>
      _AnimatedDialogBackdropState();
}

class _AnimatedDialogBackdropState extends State<_AnimatedDialogBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fadeAnimation;
  late final Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.useAnimation
          ? const Duration(milliseconds: 200)
          : Duration.zero,
    );
    _fadeAnimation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    _scaleAnimation = Tween<double>(
      begin: 0.96,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.useAnimation) {
      return widget.child;
    }
    return FadeTransition(
      opacity: _fadeAnimation,
      child: ScaleTransition(scale: _scaleAnimation, child: widget.child),
    );
  }
}

class OverlayDialogManager {
  final Map<String, Dialog> _dialogs = {};
  var _overlayKeyState = OverlayKeyState();
  int _tagCount = 0;

  OverlayEntry? _mobileActionsOverlayEntry;
  RxBool mobileActionsOverlayVisible = true.obs;

  setMobileActionsOverlayVisible(bool v, {store = true}) {
    if (store) {
      bind.setLocalFlutterOption(k: kOptionShowMobileAction, v: v ? 'Y' : 'N');
    }
    // No need to read the value from local storage after setting it.
    // It better to toggle the value directly.
    mobileActionsOverlayVisible.value = v;
  }

  loadMobileActionsOverlayVisible() {
    mobileActionsOverlayVisible.value =
        bind.getLocalFlutterOption(k: kOptionShowMobileAction) != 'N';
  }

  void setOverlayState(OverlayKeyState overlayKeyState) {
    _overlayKeyState = overlayKeyState;
  }

  void dismissAll() {
    final copy = Map<String, Dialog>.from(_dialogs);
    _dialogs.clear();
    copy.forEach((key, value) {
      value.complete(null);
      BackButtonInterceptor.removeByName(key);
    });
  }

  void dismissByTag(String tag) {
    final d = _dialogs.remove(tag);
    if (d != null) {
      d.complete(null);
      BackButtonInterceptor.removeByName(tag);
    }
  }

  int get activeDialogCount => _dialogs.length;

  bool get hasOverlay => _overlayKeyState.state != null;

  Future<T?> show<T>(
    DialogBuilder builder, {
    bool clickMaskDismiss = false,
    bool backDismiss = false,
    String? tag,
    bool useAnimation = true,
    bool forceGlobal = false,
  }) {
    final overlayState = forceGlobal
        ? globalKey.currentState?.overlay
        : _overlayKeyState.state;

    if (overlayState == null) {
      return Future.error(
        "[OverlayDialogManager] Failed to show dialog, _overlayState is null, call [setOverlayState] first",
      );
    }

    final String dialogTag;
    if (tag != null) {
      dialogTag = tag;
    } else {
      dialogTag = _tagCount.toString();
      _tagCount++;
    }

    final dialog = Dialog<T>();
    _dialogs[dialogTag] = dialog;

    close([res]) {
      _dialogs.remove(dialogTag);
      try {
        dialog.complete(res);
      } catch (e) {
        debugPrint("Dialog complete catch error: $e");
      }
      BackButtonInterceptor.removeByName(dialogTag);
    }

    dialog.entry = OverlayEntry(
      builder: (context) {
        bool innerClicked = false;
        final isLight = Theme.of(context).brightness == Brightness.light;
        final maskColor = Colors.black.withValues(alpha: isLight ? 0.32 : 0.48);
        return Listener(
          onPointerUp: (_) {
            if (!innerClicked && clickMaskDismiss) {
              close();
            }
            innerClicked = false;
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
                child: ColoredBox(color: maskColor),
              ),
              _AnimatedDialogBackdrop(
                useAnimation: useAnimation,
                child: StatefulBuilder(
                  builder: (context, setState) {
                    return Listener(
                      onPointerUp: (_) => innerClicked = true,
                      child: builder(setState, close, overlayState.context),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
    overlayState.insert(dialog.entry!);
    BackButtonInterceptor.add((stopDefaultButtonEvent, routeInfo) {
      if (backDismiss) {
        close();
      }
      return true;
    }, name: dialogTag);
    return dialog.completer.future;
  }

  String showLoading(
    String text, {
    bool clickMaskDismiss = false,
    bool showCancel = true,
    VoidCallback? onCancel,
    String? tag,
  }) {
    if (tag == null) {
      tag = _tagCount.toString();
      _tagCount++;
    }
    show(
      (setState, close, context) {
        cancel() {
          dismissAll();
          if (onCancel != null) {
            onCancel();
          }
        }

        return CustomAlertDialog(
          contentBoxConstraints: const BoxConstraints(maxWidth: 360),
          content: _HandshakeLoadingCard(
            rawText: text,
            translatedText: translate(text),
            showCancel: showCancel,
            onCancel: cancel,
          ),
          onCancel: showCancel ? cancel : null,
        );
      },
      tag: tag,
      clickMaskDismiss: clickMaskDismiss,
    );
    return tag;
  }

  void resetMobileActionsOverlay({FFI? ffi}) {
    if (_mobileActionsOverlayEntry == null) return;
    hideMobileActionsOverlay();
    showMobileActionsOverlay(ffi: ffi);
  }

  void showMobileActionsOverlay({FFI? ffi}) {
    if (_mobileActionsOverlayEntry != null) return;
    final overlayState = _overlayKeyState.state;
    if (overlayState == null) return;

    final overlay = makeMobileActionsOverlayEntry(
      () => hideMobileActionsOverlay(),
      ffi: ffi,
    );
    overlayState.insert(overlay);
    _mobileActionsOverlayEntry = overlay;
    setMobileActionsOverlayVisible(true);
  }

  void hideMobileActionsOverlay({store = true}) {
    if (_mobileActionsOverlayEntry != null) {
      _mobileActionsOverlayEntry!.remove();
      _mobileActionsOverlayEntry = null;
      setMobileActionsOverlayVisible(false, store: store);
      return;
    }
  }

  void toggleMobileActionsOverlay({FFI? ffi}) {
    if (_mobileActionsOverlayEntry == null) {
      showMobileActionsOverlay(ffi: ffi);
    } else {
      hideMobileActionsOverlay();
    }
  }

  bool existing(String tag) {
    return _dialogs.keys.contains(tag);
  }
}

makeMobileActionsOverlayEntry(VoidCallback? onHide, {FFI? ffi}) {
  makeMobileActions(BuildContext context, double s) {
    final scale = s < 0.85 ? 0.85 : s;
    final session = ffi ?? gFFI;
    const double overlayW = 200;
    const double overlayH = 45;
    computeOverlayPosition() {
      final screenSize = MediaQuery.sizeOf(context);
      final screenW = screenSize.width;
      final screenH = screenSize.height;
      final left = (screenW - overlayW * scale) / 2;
      final top = screenH - (overlayH + 80) * scale;
      return Offset(left, top);
    }

    if (draggablePositions.mobileActions.isInvalid()) {
      draggablePositions.mobileActions.update(computeOverlayPosition());
    } else {
      draggablePositions.mobileActions.tryAdjust(overlayW, overlayH, scale);
    }
    return DraggableMobileActions(
      scale: scale,
      position: draggablePositions.mobileActions,
      width: overlayW,
      height: overlayH,
      onBackPressed: session.inputModel.onMobileBack,
      onHomePressed: session.inputModel.onMobileHome,
      onRecentPressed: session.inputModel.onMobileApps,
      onHidePressed: onHide,
    );
  }

  return OverlayEntry(
    builder: (context) {
      if (isDesktop) {
        final c = Provider.of<CanvasModel>(context);
        return makeMobileActions(context, c.scale * 2.0);
      } else {
        return makeMobileActions(globalKey.currentContext!, 1.0);
      }
    },
  );
}

class _ModernToastManager {
  _ModernToastManager._();
  static final _ModernToastManager instance = _ModernToastManager._();

  OverlayEntry? _currentEntry;

  void show({
    required OverlayState overlayState,
    required String text,
    required Duration timeout,
    required Alignment alignment,
    required AppTone tone,
    required IconData icon,
  }) {
    dismissCurrent();

    final toastKey = UniqueKey();
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (context) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: SafeArea(
            child: Align(
              alignment: alignment,
              child: _ModernToastPill(
                key: toastKey,
                text: text,
                tone: tone,
                icon: icon,
                timeout: timeout,
                onDismiss: () {
                  if (_currentEntry != entry) return;
                  _currentEntry = null;
                  entry.remove();
                  entry.dispose();
                },
              ),
            ),
          ),
        );
      },
    );

    _currentEntry = entry;
    overlayState.insert(entry);
  }

  void dismissCurrent() {
    if (_currentEntry != null) {
      _currentEntry!.remove();
      _currentEntry!.dispose();
      _currentEntry = null;
    }
  }
}

class _ModernToastPill extends StatefulWidget {
  const _ModernToastPill({
    super.key,
    required this.text,
    required this.tone,
    required this.icon,
    required this.timeout,
    required this.onDismiss,
  });

  final String text;
  final AppTone tone;
  final IconData icon;
  final Duration timeout;
  final VoidCallback onDismiss;

  @override
  State<_ModernToastPill> createState() => _ModernToastPillState();
}

class _ModernToastPillState extends State<_ModernToastPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fadeAnimation;
  late final Animation<Offset> _slideAnimation;
  Timer? _dismissTimer;
  bool _isExiting = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    );
    _fadeAnimation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    _slideAnimation = Tween<Offset>(
      begin: const Offset(0.0, 0.3),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));

    _controller.forward();
    _dismissTimer = Timer(widget.timeout, () {
      animateOutAndRemove();
    });
  }

  void animateOutAndRemove() {
    if (!mounted || _isExiting) return;
    _isExiting = true;
    _dismissTimer?.cancel();
    _controller.reverse().then((_) {
      if (mounted) {
        widget.onDismiss();
      }
    });
  }

  @override
  void dispose() {
    _dismissTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _fadeAnimation,
      child: SlideTransition(
        position: _slideAnimation,
        child: ModernToastPill(
          text: widget.text,
          tone: widget.tone,
          icon: widget.icon,
          onTap: animateOutAndRemove,
        ),
      ),
    );
  }
}

class ModernToastPill extends StatelessWidget {
  const ModernToastPill({
    super.key,
    required this.text,
    this.tone = AppTone.info,
    this.icon,
    this.onTap,
  });

  final String text;
  final AppTone tone;
  final IconData? icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tokens = AppVisual.tokens(context);
    final toneColor = AppVisual.tone(context, tone);
    final toneContainer = AppVisual.toneContainer(context, tone);
    final resolvedIcon =
        icon ??
        (tone == AppTone.success
            ? Icons.check_circle_outline_rounded
            : tone == AppTone.danger
            ? Icons.error_outline_rounded
            : tone == AppTone.warning
            ? Icons.warning_amber_rounded
            : Icons.info_outline_rounded);

    return Material(
      color: Colors.transparent,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          key: const Key('modern_toast_pill'),
          margin: const EdgeInsets.symmetric(horizontal: 24),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(
                color: tokens.shadowStrong.withValues(
                  alpha: isDark ? 0.35 : 0.16,
                ),
                blurRadius: 18,
                spreadRadius: -2,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: RepaintBoundary(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: tokens.surfaceElevated,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: tokens.border.withValues(alpha: isDark ? 0.5 : 0.7),
                    width: 1,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        color: toneContainer,
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: Icon(
                          resolvedIcon,
                          key: const Key('modern_toast_icon'),
                          size: 15,
                          color: toneColor,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Tooltip(
                        message: text,
                        child: Text(
                          text,
                          key: const Key('modern_toast_text'),
                          textAlign: TextAlign.start,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                fontWeight: FontWeight.w400,
                                color: Theme.of(context).colorScheme.onSurface,
                                decoration: TextDecoration.none,
                              ),
                        ),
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

void showToast(
  String text, {
  Duration timeout = const Duration(seconds: 3),
  Alignment alignment = const Alignment(0.0, 0.8),
  IconData? icon,
  AppTone? tone,
}) {
  final rawText = text;
  text = formatUserFriendlyError(text);
  final overlayState = globalKey.currentState?.overlay;
  if (overlayState == null) return;

  AppTone resolvedTone = tone ?? AppTone.info;
  IconData resolvedIcon = icon ?? Icons.info_outline_rounded;
  if (tone == null && icon == null) {
    final probe = '${rawText.toLowerCase()} ${text.toLowerCase()}';
    if (probe.contains('success') ||
        probe.contains('copied') ||
        probe.contains('done') ||
        probe.contains('saved') ||
        probe.contains('connected') ||
        probe.contains('succeed') ||
        probe.contains('成功') ||
        probe.contains('已复制') ||
        probe.contains('已複製') ||
        probe.contains('已保存') ||
        probe.contains('已儲存')) {
      resolvedTone = AppTone.success;
      resolvedIcon = Icons.check_circle_outline_rounded;
    } else if (probe.contains('fail') ||
        probe.contains('error') ||
        probe.contains('invalid') ||
        probe.contains('denied') ||
        probe.contains('cannot') ||
        probe.contains('not exist') ||
        probe.contains('失败') ||
        probe.contains('失敗') ||
        probe.contains('错误') ||
        probe.contains('錯誤') ||
        probe.contains('无效') ||
        probe.contains('無效') ||
        probe.contains('拒绝') ||
        probe.contains('拒絕') ||
        probe.contains('无法') ||
        probe.contains('無法')) {
      resolvedTone = AppTone.danger;
      resolvedIcon = Icons.error_outline_rounded;
    } else if (probe.contains('warn') ||
        probe.contains('caution') ||
        probe.contains('wait') ||
        probe.contains('timeout') ||
        probe.contains('警告') ||
        probe.contains('超时') ||
        probe.contains('逾時') ||
        probe.contains('请稍候')) {
      resolvedTone = AppTone.warning;
      resolvedIcon = Icons.warning_amber_rounded;
    }
  } else if (tone != null && icon == null) {
    switch (tone) {
      case AppTone.success:
        resolvedIcon = Icons.check_circle_outline_rounded;
        break;
      case AppTone.danger:
        resolvedIcon = Icons.error_outline_rounded;
        break;
      case AppTone.warning:
        resolvedIcon = Icons.warning_amber_rounded;
        break;
      default:
        resolvedIcon = Icons.info_outline_rounded;
    }
  }

  _ModernToastManager.instance.show(
    overlayState: overlayState,
    text: text,
    timeout: timeout,
    alignment: alignment,
    tone: resolvedTone,
    icon: resolvedIcon,
  );
}

class _HandshakeLoadingCard extends StatefulWidget {
  const _HandshakeLoadingCard({
    required this.rawText,
    required this.translatedText,
    required this.showCancel,
    required this.onCancel,
  });

  final String rawText;
  final String translatedText;
  final bool showCancel;
  final VoidCallback onCancel;

  @override
  State<_HandshakeLoadingCard> createState() => _HandshakeLoadingCardState();
}

class _HandshakeLoadingCardState extends State<_HandshakeLoadingCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  List<({String label, IconData icon})> get _stages {
    final finalStage = switch (kWindowType) {
      WindowType.FileTransfer => (
        label: 'File Transfer',
        icon: Icons.folder_copy_rounded,
      ),
      WindowType.Terminal => (label: 'Terminal', icon: Icons.terminal_rounded),
      WindowType.PortForward => (
        label: 'Port Forward',
        icon: Icons.hub_rounded,
      ),
      WindowType.ViewCamera => (
        label: 'View Camera',
        icon: Icons.videocam_rounded,
      ),
      _ => (label: 'Video Stream', icon: Icons.monitor_rounded),
    };
    return <({String label, IconData icon})>[
      (label: 'Addressing', icon: Icons.sensors_rounded),
      (label: 'Route & Relay', icon: Icons.hub_rounded),
      (label: 'Encrypted Handshake', icon: Icons.verified_user_rounded),
      finalStage,
    ];
  }

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (CamelliaMotion.reduceMotion(context)) {
      _pulse.stop();
    } else if (!_pulse.isAnimating) {
      _pulse.repeat();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  int? _inferStageIndex() {
    final s = '${widget.rawText} ${widget.translatedText}'.toLowerCase();
    return () {
      if (s.contains('video') ||
          s.contains('display') ||
          s.contains('screen') ||
          s.contains('stream') ||
          s.contains('image') ||
          s.contains('画面') ||
          s.contains('视频') ||
          s.contains('显示')) {
        return 3;
      }
      if (s.contains('login') ||
          s.contains('auth') ||
          s.contains('password') ||
          s.contains('verify') ||
          s.contains('key') ||
          s.contains('encrypt') ||
          s.contains('handshake') ||
          s.contains('secure') ||
          s.contains('登录') ||
          s.contains('认证') ||
          s.contains('密码') ||
          s.contains('加密') ||
          s.contains('验证') ||
          s.contains('握手')) {
        return 2;
      }
      if (s.contains('relay') ||
          s.contains('punch') ||
          s.contains('direct') ||
          s.contains('route') ||
          s.contains('nat') ||
          s.contains('中继') ||
          s.contains('打洞') ||
          s.contains('路由') ||
          s.contains('直连')) {
        return 1;
      }
      if (s.contains('connect') ||
          s.contains('address') ||
          s.contains('连接') ||
          s.contains('連線')) {
        return 0;
      }
      return null;
    }();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = CamelliaGlassTokens.of(context);
    final dark = theme.brightness == Brightness.dark;
    final accent = dark
        ? theme.colorScheme.secondary
        : theme.colorScheme.primary;
    final reduceMotion = CamelliaMotion.reduceMotion(context);
    final activeStage = _inferStageIndex();
    final activeIcon = activeStage == null
        ? Icons.hourglass_top_rounded
        : _stages[activeStage].icon;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const SizedBox(height: 6),
        SizedBox(
          width: 68,
          height: 68,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (!reduceMotion)
                AnimatedBuilder(
                  animation: _pulse,
                  builder: (context, _) {
                    final t = _pulse.value;
                    return Transform.scale(
                      scale: 0.82 + t * 0.48,
                      child: Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: accent.withValues(alpha: (1 - t) * 0.48),
                            width: 1.5,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              SizedBox(
                width: 52,
                height: 52,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: accent,
                  backgroundColor: accent.withValues(alpha: 0.14),
                ),
              ),
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: dark ? 0.20 : 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(activeIcon, size: 18, color: accent),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(
          widget.translatedText,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w400,
            color: theme.colorScheme.onSurface,
          ),
        ),
        if (activeStage != null) ...[
          const SizedBox(height: 14),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var i = 0; i < _stages.length; i++)
                _HandshakePhaseChip(
                  label: translate(_stages[i].label),
                  completed: i < activeStage,
                  active: i == activeStage,
                  accent: accent,
                  onlineColor: glass.statusOnline,
                ),
            ],
          ),
        ],
        if (widget.showCancel) ...[
          const SizedBox(height: 18),
          GlassButton(
            variant: GlassButtonVariant.secondary,
            minHeight: (isDesktop || isWebDesktop) ? 38 : 44,
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
            onPressed: widget.onCancel,
            child: Text(translate('Cancel')),
          ),
        ],
      ],
    );
  }
}

class _HandshakePhaseChip extends StatelessWidget {
  const _HandshakePhaseChip({
    required this.label,
    required this.completed,
    required this.active,
    required this.accent,
    required this.onlineColor,
  });

  final String label;
  final bool completed;
  final bool active;
  final Color accent;
  final Color onlineColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final color = completed
        ? onlineColor
        : active
        ? accent
        : theme.colorScheme.onSurfaceVariant;
    final bg = completed
        ? onlineColor.withValues(alpha: dark ? 0.16 : 0.10)
        : active
        ? accent.withValues(alpha: dark ? 0.20 : 0.12)
        : theme.colorScheme.surfaceContainer.withValues(alpha: 0.65);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(CamelliaRadius.pill),
        border: Border.all(
          color: (completed || active)
              ? color.withValues(alpha: 0.38)
              : theme.colorScheme.outlineVariant.withValues(alpha: 0.55),
          width: 0.85,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (completed)
            Icon(CamelliaIcons.check, size: 12, color: onlineColor)
          else
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: active ? accent : color.withValues(alpha: 0.45),
                shape: BoxShape.circle,
              ),
            ),
          const SizedBox(width: 5),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: (completed || active)
                  ? theme.colorScheme.onSurface
                  : theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
}

class CustomAlertDialog extends StatefulWidget {
  const CustomAlertDialog({
    super.key,
    this.title,
    this.titlePadding,
    this.content = const SizedBox.shrink(),
    this.actions,
    this.contentBoxConstraints = const BoxConstraints(maxWidth: 500),
    this.onSubmit,
    this.onCancel,
    this.borderRadius,
    this.elevation,
    this.focusOnOpen = false,
  });

  final Widget? title;
  final EdgeInsetsGeometry? titlePadding;
  final Widget content;
  final List<Widget>? actions;
  final BoxConstraints contentBoxConstraints;
  final VoidCallback? onSubmit;
  final VoidCallback? onCancel;
  final double? borderRadius;
  final double? elevation;
  final bool focusOnOpen;

  @override
  State<CustomAlertDialog> createState() => _CustomAlertDialogState();
}

class _CustomAlertDialogState extends State<CustomAlertDialog> {
  final _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    if (widget.focusOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_focusNode.hasFocus) _focusNode.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (isAndroid) gFFI.invokeMethod("enable_soft_keyboard", true);

    final radius = widget.borderRadius ?? CamelliaRadius.sheet;
    final contentBoxConstraints = widget.contentBoxConstraints;
    final desiredContentMaxW = contentBoxConstraints.maxWidth.isFinite
        ? contentBoxConstraints.maxWidth
        : 500.0;
    final outerMaxWidth = desiredContentMaxW + 48.0;
    final title = widget.title;
    final actions = widget.actions;
    final onCancel = widget.onCancel;
    final onSubmit = widget.onSubmit;

    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          if (onCancel != null) {
            onCancel();
          } else {
            Navigator.of(context).maybePop();
          }
          return KeyEventResult.handled; // avoid TextField exception on escape
        }
        if (onSubmit != null &&
            (event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.numpadEnter)) {
          onSubmit();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: AnimatedPadding(
        padding:
            MediaQuery.viewInsetsOf(context) +
            const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        duration: CamelliaMotion.resolve(context, CamelliaMotion.feedback),
        curve: CamelliaMotion.enter,
        child: MediaQuery.removeViewInsets(
          removeLeft: true,
          removeTop: true,
          removeRight: true,
          removeBottom: true,
          context: context,
          child: Center(
            child: GlassModalShell(
              maxWidth: outerMaxWidth,
              borderRadius: radius,
              title: title,
              titlePadding:
                  widget.titlePadding ??
                  const EdgeInsets.fromLTRB(24, 22, 24, 12),
              contentPadding: EdgeInsets.fromLTRB(
                24,
                title != null ? 8 : 22,
                24,
                (actions != null && actions.isNotEmpty) ? 18 : 22,
              ),
              actionsPadding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
              actions: actions,
              child: ConstrainedBox(
                constraints: contentBoxConstraints,
                child: widget.content,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Widget createDialogContent(String text) {
  final RegExp linkRegExp = RegExp(r'(https?://[^\s]+)');
  bool hasLink = linkRegExp.hasMatch(text);

  return Builder(
    builder: (context) {
      final theme = Theme.of(context);
      final linkColor = theme.colorScheme.primary;
      final bodyStyle =
          (theme.textTheme.bodyMedium ?? const TextStyle(fontSize: 14))
              .copyWith(
                height: 1.4,
                leadingDistribution: TextLeadingDistribution.even,
              );

      if (!hasLink) {
        return SelectableText(
          text,
          style: bodyStyle,
          textHeightBehavior: const TextHeightBehavior(
            leadingDistribution: TextLeadingDistribution.even,
          ),
        );
      }

      final List<TextSpan> spans = [];
      int start = 0;

      for (final match in linkRegExp.allMatches(text)) {
        if (match.start > start) {
          spans.add(TextSpan(text: text.substring(start, match.start)));
        }
        final matched = match.group(0) ?? '';
        spans.add(
          TextSpan(
            text: matched,
            style: TextStyle(
              color: linkColor,
              decoration: TextDecoration.underline,
              decorationColor: linkColor,
            ),
            recognizer: TapGestureRecognizer()
              ..onTap = () {
                final linkText = matched.replaceAll(RegExp(r'[.,;!?]+$'), '');
                launchUrl(Uri.parse(linkText));
              },
          ),
        );
        start = match.end;
      }

      if (start < text.length) {
        spans.add(TextSpan(text: text.substring(start)));
      }

      return SelectableText.rich(
        TextSpan(style: bodyStyle, children: spans),
        textHeightBehavior: const TextHeightBehavior(
          leadingDistribution: TextLeadingDistribution.even,
        ),
      );
    },
  );
}

void msgBox(
  SessionID sessionId,
  String type,
  String title,
  String text,
  String link,
  OverlayDialogManager dialogManager, {
  bool? hasCancel,
  ReconnectHandle? reconnect,
  int? reconnectTimeout,
  VoidCallback? onSubmit,
  VoidCallback? onCancel,
  int? submitTimeout,
}) {
  dialogManager.dismissAll();
  if (type == 'verify-lan-fingerprint') {
    Future<void> closeSession() async {
      await bind.sessionSetCommon(
        sessionId: sessionId,
        key: 'confirm-lan-peer-fingerprint',
        value: '',
      );
      dialogManager.dismissAll();
      closeConnection();
    }

    void continueSession() {
      unawaited(
        bind.sessionSetCommon(
          sessionId: sessionId,
          key: 'confirm-lan-peer-fingerprint',
          value: text,
        ),
      );
      dialogManager.dismissAll();
    }

    dialogManager.show(
      (setState, close, context) => CustomAlertDialog(
        title: ModernDialogHeader.warning(
          title: translate(title),
          onClose: closeSession,
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(translate('lan_fingerprint_verification_tip')),
            const SizedBox(height: 12),
            SelectableText(
              text,
              style: CamelliaTypography.tabular(
                Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          ],
        ),
        actions: [
          dialogButton('Disconnect', onPressed: closeSession, isOutline: true),
          dialogButton('Fingerprint matches', onPressed: continueSession),
        ],
        onSubmit: closeSession,
        onCancel: closeSession,
      ),
      tag: '$sessionId-$type-$title-$text-$link',
    );
    return;
  }

  List<Widget> buttons = [];
  bool hasOk = false;
  submit() {
    dialogManager.dismissAll();
    if (onSubmit != null) {
      onSubmit.call();
    } else {
      // https://github.com/rustdesk/rustdesk/blob/5e9a31340b899822090a3731769ae79c6bf5f3e5/src/ui/common.tis#L263
      if (!type.contains("custom") && desktopType != DesktopType.portForward) {
        closeConnection();
      }
    }
  }

  cancel() {
    onCancel?.call();
    dialogManager.dismissAll();
  }

  jumplink() {
    if (link.startsWith('http')) {
      launchUrl(Uri.parse(link));
    }
  }

  if (type != "connecting" && type != "success" && !type.contains("nook")) {
    hasOk = true;
    late final Widget btn;
    if (submitTimeout != null) {
      btn = _CountDownButton(
        text: 'OK',
        second: submitTimeout,
        onPressed: submit,
        submitOnTimeout: true,
      );
    } else {
      btn = dialogButton('OK', onPressed: submit);
    }
    buttons.insert(0, btn);
  }
  hasCancel ??=
      !type.contains("error") &&
      !type.contains("nocancel") &&
      type != "restarting";
  if (hasCancel) {
    buttons.insert(
      0,
      dialogButton('Cancel', onPressed: cancel, isOutline: true),
    );
  }
  if (type.contains("hasclose")) {
    buttons.insert(
      0,
      dialogButton(
        'Close',
        onPressed: () {
          onCancel?.call();
          dialogManager.dismissAll();
        },
      ),
    );
  }
  if (reconnect != null &&
      title == "Connection Error" &&
      reconnectTimeout != null) {
    // `enabled` is used to disable the dialog button once the button is clicked.
    final enabled = true.obs;
    final button = Obx(
      () => _CountDownButton(
        text: 'Reconnect',
        second: reconnectTimeout,
        onPressed: enabled.isTrue
            ? () {
                // Disable the button
                enabled.value = false;
                reconnect(dialogManager, sessionId, false);
              }
            : null,
      ),
    );
    buttons.insert(0, button);
  }
  if (link.isNotEmpty) {
    buttons.insert(0, dialogButton('JumpLink', onPressed: jumplink));
  }
  final closeFailedSession =
      type == 'error' &&
      title == 'Connection Error' &&
      hasOk &&
      hasCancel == false;
  dialogManager.show(
    (setState, close, context) => CustomAlertDialog(
      focusOnOpen: closeFailedSession,
      title: ModernDialogHeader(
        title: translate(
          title.isNotEmpty
              ? title
              : (type.contains("error") ? 'Error' : 'Notification'),
        ),
        tone: _msgboxTone(type),
        onClose: closeFailedSession
            ? submit
            : (hasCancel == true ? cancel : close),
      ),
      content: SelectionArea(child: msgboxContent(type, '', text)),
      actions: buttons,
      onSubmit: hasOk ? submit : null,
      onCancel: closeFailedSession
          ? submit
          : hasCancel == true
          ? cancel
          : (type.contains("error") ? cancel : null),
    ),
    tag: '$sessionId-$type-$title-$text-$link',
  );
}

AppTone _msgboxTone(String type) {
  if (type.contains("error") || type == "re-input-password") {
    return AppTone.danger;
  }
  if (type.contains("success")) {
    return AppTone.success;
  }
  if (type.contains("warn") ||
      type == "wait-uac" ||
      type == "wait-remote-accept-nook") {
    return AppTone.warning;
  }
  return AppTone.brand;
}

IconData _msgboxIconData(String type) {
  if (type.contains("error") || type == "re-input-password") {
    return Icons.error_outline_rounded;
  }
  if (type.contains("success")) {
    return Icons.check_circle_outline_rounded;
  }
  if (type == "wait-uac" || type == "wait-remote-accept-nook") {
    return Icons.hourglass_top_rounded;
  }
  if (type == 'on-uac' || type == 'on-foreground-elevated') {
    return Icons.admin_panel_settings_rounded;
  }
  if (type.contains("warn")) {
    return Icons.warning_amber_rounded;
  }
  if (type == "input-password" || type == "custom-os-password") {
    return Icons.lock_outline_rounded;
  }
  return Icons.info_outline_rounded;
}

Widget msgboxIcon(String type) {
  final iconData = _msgboxIconData(type);
  return Builder(
    builder: (context) {
      final tone = _msgboxTone(type);
      final toneColor = AppVisual.tone(context, tone);
      final toneBg = AppVisual.toneContainer(context, tone);

      return Container(
        width: 44,
        height: 44,
        margin: const EdgeInsets.only(right: 14),
        decoration: BoxDecoration(
          color: toneBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: toneColor.withValues(alpha: 0.22),
            width: 1,
          ),
        ),
        child: Center(child: Icon(iconData, size: 22, color: toneColor)),
      );
    },
  );
}

String formatUserFriendlyError(String text) {
  if (text.isEmpty) return text;

  if (text.contains('API server not configured') ||
      text.contains('API server is empty') ||
      text.contains('No host specified')) {
    return translate('api_server_not_configured_tip');
  }
  if (text.contains('Rendezvous server not configured')) {
    return translate('identity_server_not_configured_tip');
  }
  if (text.contains('Management response') ||
      text.contains('Invalid JSON response') ||
      text.contains('Invalid auth response')) {
    return translate('management_response_invalid_tip');
  }
  if (text.contains('Invalid device proof challenge') ||
      text.contains('Device proof failed')) {
    return translate('device_verification_failed_tip');
  }

  // Direct connection failure mappings & protocol display keys
  if (text == 'Connection_error' ||
      text == 'connection_error' ||
      text == 'Connection error' ||
      text == 'Connection Error') {
    return translate('connection_error_user_tip');
  }
  if (text == 'connection_offline') {
    return translate('Remote desktop is offline');
  }
  if (text == 'connection_reset') {
    return translate('connection_reset_by_peer_user_tip');
  }
  if (text == 'connection_closed') {
    return translate('connection_closed_by_peer_user_tip');
  }

  // OS socket and network error conversions to user-centric guidance
  if (text.contains('10061') ||
      text.contains('code: 111') ||
      text.contains('ConnectionRefused') ||
      text.contains('actively refused') ||
      text.contains('WSAECONNREFUSED')) {
    return translate('connection_refused_user_tip');
  }
  if (text.contains('10060') ||
      text.contains('code: 110') ||
      text.contains('TimedOut') ||
      text.contains('timed out') ||
      text.contains('WSAETIMEDOUT')) {
    return translate('connection_timed_out_user_tip');
  }
  if (text.contains('10054') ||
      text.contains('code: 104') ||
      text.contains('Reset by the peer') ||
      text.contains('ConnectionReset') ||
      text.contains('WSAECONNRESET')) {
    return translate('connection_reset_by_peer_user_tip');
  }
  if (text.contains('10065') ||
      text.contains('code: 113') ||
      text.contains('No route to host') ||
      text.contains('HostUnreachable') ||
      text.contains('WSAEHOSTUNREACH')) {
    return translate('host_unreachable_user_tip');
  }
  if (text.contains('10053') ||
      text.contains('Software caused connection abort') ||
      text.contains('WSAECONNABORTED')) {
    return translate('connection_aborted_user_tip');
  }
  if (text.contains('10013') ||
      text.contains('code: 13') ||
      text.contains('Permission denied') ||
      text.contains('WSAEACCES')) {
    return translate('network_permission_denied_user_tip');
  }

  // Common user-facing connection state & auth errors
  if (text.contains('Connection closed by peer') ||
      text.contains('Closed by peer')) {
    return translate('connection_closed_by_peer_user_tip');
  }
  if (text.contains('Wrong password') ||
      text.contains('Incorrect password') ||
      text.contains('Bad password') ||
      text.contains('bad password')) {
    return translate('wrong_password_user_tip');
  }
  if (text.contains('Key mismatch') || text.contains('key_mismatch')) {
    return translate('key_mismatch_user_tip');
  }
  if (text.contains('Network is unreachable') ||
      text.contains('Network unreachable')) {
    return translate('network_unreachable_user_tip');
  }
  if (text.contains('Failed to update audit note')) {
    return translate('Failed to update audit note');
  }
  if (text.contains('illegal address book name')) {
    return translate('illegal address book name');
  }
  if (text.contains('Tag name cannot be')) {
    return translate('Tag name cannot be empty');
  }

  // Technical protocol and sub-system error conversions
  if (text.contains('raw_tcp_connect_failed')) {
    return translate('raw_tcp_connect_failed');
  }
  if (text.contains('protocol_mismatch') || text.contains('protocol version')) {
    return translate('protocol_mismatch');
  }
  if (text.contains('Failed to start video service') ||
      text.contains('failed to create desktop capturer')) {
    return translate('Failed to start video service');
  }
  if (text.contains('wait_accept_uac_tip')) {
    return translate('wait_accept_uac_tip');
  }
  if (text.contains('Elevation Error')) {
    return translate('Elevation Error');
  }
  if (text.contains('Remote desktop is offline') ||
      text.contains('Peer is offline')) {
    return translate('Remote desktop is offline');
  }
  if (text.contains('Failed to connect via relay')) {
    return translate('Failed to connect via relay server');
  }
  if (text.contains('Failed to connect via rendezvous')) {
    return translate('Failed to connect via rendezvous server');
  }
  if (text == 'No Displays' || text.contains('No Displays')) {
    return translate('No Displays');
  }
  if (text.contains('connection_timeout')) {
    return translate('connection_timeout');
  }
  if (text.contains('file_operation_failed')) {
    return translate('file_operation_failed');
  }
  if (text.contains('upgrade_remote_client_to_')) {
    return translate('upgrade_remote_client_to_{1.3.9}_tip');
  }
  if (text.contains('Remote terminal not supported') ||
      text.contains('Remote terminal is not supported')) {
    return translate(
      'Remote terminal is not supported by the remote side. Please upgrade to version 1.4.1 or higher.',
    );
  }
  if (text.contains('Reset by the peer')) {
    return translate('Reset by the peer');
  }
  if (text.contains('Peer denied')) {
    return translate('Peer denied');
  }
  if (text.contains('Please install plugins')) {
    return translate('Please install plugins');
  }
  if (text.contains('Turned off')) {
    return translate('Turned off');
  }
  if (text.contains('Peer exit')) {
    return translate('Peer exit');
  }
  if (text.contains('Enter privacy mode')) {
    return translate('Enter privacy mode');
  }
  if (text.contains('Exit privacy mode')) {
    return translate('Exit privacy mode');
  }

  // Handle standard "Failed: ..." compound errors
  if (text.indexOf('Failed') == 0 && text.indexOf(': ') > 0) {
    List<String> words = text.split(': ');
    for (var i = 0; i < words.length; ++i) {
      words[i] = formatUserFriendlyError(words[i]);
    }
    return words.join(': ');
  }

  // Handle "_tip" suffix compound errors
  List<String> words = text.split(' ');
  if (words.length > 1 && words[0].endsWith('_tip')) {
    final tipKey = words[0];
    if (text.length > tipKey.length + 1) {
      final rest = text.substring(tipKey.length + 1);
      return '${translate(tipKey)} ${translate(rest)}';
    } else {
      return translate(tipKey);
    }
  }

  return translate(text);
}

// title should be null
Widget msgboxContent(String type, String title, String text) {
  final contentText = formatUserFriendlyError(text);

  return Builder(
    builder: (context) {
      final theme = Theme.of(context);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          msgboxIcon(type),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (title.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      translate(title),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w400,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                createDialogContent(contentText),
              ],
            ),
          ),
        ],
      ).marginOnly(bottom: 12);
    },
  );
}

void msgBoxCommon(
  OverlayDialogManager dialogManager,
  String title,
  Widget content,
  List<Widget> buttons, {
  bool hasCancel = true,
}) {
  dialogManager.show(
    (setState, close, context) => CustomAlertDialog(
      title: Builder(
        builder: (context) => Text(
          translate(title),
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w400,
            letterSpacing: -0.2,
          ),
        ),
      ),
      content: content,
      actions: buttons,
      onCancel: hasCancel ? close : null,
    ),
  );
}

Color str2color(String str, [alpha = 0xFF]) {
  var hash = 160 << 16 + 114 << 8 + 91;
  for (var i = 0; i < str.length; i += 1) {
    hash = str.codeUnitAt(i) + ((hash << 5) - hash);
  }
  hash = hash % 16777216;
  return Color((hash & 0xFF7FFF) | (alpha << 24));
}

Color str2color2(String str, {List<int> existing = const []}) {
  Map<String, Color> colorMap = {
    "red": Colors.red,
    "green": Colors.green,
    "blue": Colors.blue,
    "orange": Colors.orange,
    "purple": Colors.purple,
    "grey": Colors.grey,
    "cyan": Colors.cyan,
    "lime": Colors.lime,
    "teal": Colors.teal,
    "pink": Colors.pink[200]!,
    "indigo": Colors.indigo,
    "brown": Colors.brown,
  };
  final color = colorMap[str.toLowerCase()];
  if (color != null) {
    return color.withAlpha(0xFF);
  }
  if (str.toLowerCase() == 'yellow') {
    return Colors.yellow.withAlpha(0xFF);
  }
  var hash = 0;
  for (var i = 0; i < str.length; i++) {
    hash += str.codeUnitAt(i);
  }
  List<Color> colorList = colorMap.values.toList();
  hash = hash % colorList.length;
  var result = colorList[hash].withAlpha(0xFF);
  if (existing.contains(result.toARGB32())) {
    Color? notUsed = colorList.firstWhereOrNull(
      (e) => !existing.contains(e.toARGB32()),
    );
    if (notUsed != null) {
      result = notUsed;
    }
  }
  return result;
}

const K = 1024;
const M = K * K;
const G = M * K;

String readableFileSize(double size) {
  if (size < K) {
    return "${size.toStringAsFixed(2)} B";
  } else if (size < M) {
    return "${(size / K).toStringAsFixed(2)} KB";
  } else if (size < G) {
    return "${(size / M).toStringAsFixed(2)} MB";
  } else {
    return "${(size / G).toStringAsFixed(2)} GB";
  }
}

/// Flutter can't not catch PointerMoveEvent when size is 1
/// This will happen in Android AccessibilityService Input
/// android can't init dispatching size yet ,see: https://stackoverflow.com/questions/59960451/android-accessibility-dispatchgesture-is-it-possible-to-specify-pressure-for-a
/// use this temporary solution until flutter or android fixes the bug
class AccessibilityListener extends StatelessWidget {
  final Widget? child;
  static final offset = 100;

  AccessibilityListener({this.child});

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (evt) {
        if (evt.size == 1) {
          GestureBinding.instance.handlePointerEvent(
            PointerAddedEvent(
              pointer: evt.pointer + offset,
              position: evt.position,
            ),
          );
          GestureBinding.instance.handlePointerEvent(
            PointerDownEvent(
              pointer: evt.pointer + offset,
              size: 0.1,
              position: evt.position,
            ),
          );
        }
      },
      onPointerUp: (evt) {
        if (evt.size == 1) {
          GestureBinding.instance.handlePointerEvent(
            PointerUpEvent(
              pointer: evt.pointer + offset,
              size: 0.1,
              position: evt.position,
            ),
          );
          GestureBinding.instance.handlePointerEvent(
            PointerRemovedEvent(
              pointer: evt.pointer + offset,
              position: evt.position,
            ),
          );
        }
      },
      onPointerMove: (evt) {
        if (evt.size == 1) {
          GestureBinding.instance.handlePointerEvent(
            PointerMoveEvent(
              pointer: evt.pointer + offset,
              size: 0.1,
              delta: evt.delta,
              position: evt.position,
            ),
          );
        }
      },
      child: child,
    );
  }
}

Future<bool> ensureLocalNetworkPermission() async {
  if (!isAndroid) return true;
  try {
    final granted = await const MethodChannel(
      'mChannel',
    ).invokeMethod<bool>('request_local_network_permission');
    if (granted == true) return true;
  } on PlatformException catch (error) {
    debugPrint('Local network permission request failed: ${error.code}');
  }
  showToast(translate('local_network_access_tip'));
  return false;
}

class AndroidPermissionManager {
  static Completer<bool>? _completer;
  static Timer? _timer;
  static var _current = "";
  static int _requestId = 0;
  static int _currentRequestId = 0;
  static bool debugForceMobilePlatform = false;

  static bool isWaitingFile() {
    if (_completer != null) {
      return !_completer!.isCompleted && _current == kManageExternalStorage;
    }
    return false;
  }

  static Future<bool> check(String type) {
    if (!debugForceMobilePlatform && (isDesktop || isWeb)) {
      return Future.value(true);
    }
    return gFFI.invokeMethod("check_permission", type);
  }

  // startActivity goto Android Setting's page to request permission manually by user
  static void startAction(String action) {
    gFFI.invokeMethod(AndroidChannel.kStartAction, action);
  }

  /// We use XXPermissions to request permissions,
  /// for supported types, see https://github.com/getActivity/XXPermissions/blob/e46caea32a64ad7819df62d448fb1c825481cd28/library/src/main/java/com/hjq/permissions/Permission.java
  static Future<bool> request(
    String type, {
    Duration timeout = const Duration(seconds: 15),
  }) {
    if (!debugForceMobilePlatform && (isDesktop || isWeb)) {
      return Future.value(true);
    }

    // clear last task
    if (_completer?.isCompleted == false) {
      _completer?.complete(false);
    }
    _timer?.cancel();

    _current = type;
    final reqId = ++_requestId;
    _currentRequestId = reqId;
    final completer = Completer<bool>();
    _completer = completer;

    try {
      gFFI.invokeMethod("request_permission", {
        "type": type,
        "request_id": reqId.toString(),
      });
    } catch (_) {}

    _timer = Timer(timeout, () {
      if (_currentRequestId != reqId) return;
      if (!completer.isCompleted) {
        completer.complete(false);
      }
      if (_completer == completer) {
        _completer = null;
        _current = "";
      }
    });
    return completer.future;
  }

  static complete(String type, bool res, {String? requestId}) {
    if (requestId != null && requestId.isNotEmpty) {
      final id = int.tryParse(requestId);
      if (id != null && id != _currentRequestId) {
        return;
      }
    }
    if (type != _current) {
      return;
    }
    _timer?.cancel();
    _timer = null;
    if (_completer != null && !_completer!.isCompleted) {
      _completer!.complete(res);
    }
    _completer = null;
    _current = "";
  }
}

Widget getRadio<T>(
  Widget title,
  T toValue,
  T curValue,
  ValueChanged<T?>? onChange, {
  bool? dense,
}) {
  return RadioGroup<T>(
    groupValue: curValue,
    onChanged: onChange ?? (_) {},
    child: RadioListTile<T>(
      visualDensity: VisualDensity.compact,
      controlAffinity: ListTileControlAffinity.trailing,
      title: title,
      value: toValue,
      dense: dense,
    ),
  );
}

/// find ffi, tag is Remote ID
/// for session specific usage
FFI ffi(String? tag) {
  return Get.find<FFI>(tag: tag);
}

/// Global FFI object
late FFI _globalFFI;

FFI get gFFI => _globalFFI;

bool _globalFFIInitialized = false;

Future<void> initGlobalFFI() async {
  if (_globalFFIInitialized && !_globalFFI.closed) return;
  _globalFFIInitialized = true;
  debugPrint("_globalFFI init");
  _globalFFI = FFI(null, isGlobal: true);
  debugPrint("_globalFFI init end");
  // after `put`, can also be globally found by Get.find<FFI>();
  Get.put<FFI>(_globalFFI, permanent: true);
}

String translate(String name) {
  if (isTest) return name;
  if (name.startsWith('Failed to') && name.contains(': ')) {
    return name.split(': ').map((x) => translate(x)).join(': ');
  }
  try {
    return platformFFI.translate(name, localeName);
  } catch (_) {
    return name;
  }
}

// This function must be kept the same as the Rust implementation.
// rust: libs/camellia_remote_protocol/src/config.rs -> option2bool()
bool option2bool(String option, String value) {
  bool res;
  if (option.startsWith("enable-")) {
    res = value != "N";
  } else if (option.startsWith("allow-") ||
      option == kOptionStopService ||
      option == kOptionEnableDirectServer ||
      option == kOptionForceAlwaysRelay) {
    res = value == "Y";
  } else {
    // "" is true
    res = value != "N";
  }
  return res;
}

String bool2option(String option, bool b) {
  String res;
  if (option.startsWith('enable-') &&
      option != kOptionEnableUdpPunch &&
      option != kOptionEnableIpv6Punch) {
    res = b ? defaultOptionYes : 'N';
  } else if (option.startsWith('allow-') ||
      option == kOptionStopService ||
      option == kOptionEnableDirectServer ||
      option == kOptionForceAlwaysRelay) {
    res = b ? 'Y' : defaultOptionNo;
  } else {
    res = b ? 'Y' : 'N';
  }
  return res;
}

mainSetBoolOption(String key, bool value) async {
  String v = bool2option(key, value);
  await bind.mainSetOption(key: key, value: v);
}

Future<bool> mainGetBoolOption(String key) async {
  return option2bool(key, await bind.mainGetOption(key: key));
}

bool mainGetBoolOptionSync(String key) {
  return option2bool(key, bind.mainGetOptionSync(key: key));
}

mainSetLocalBoolOption(String key, bool value) async {
  String v = bool2option(key, value);
  await bind.mainSetLocalOption(key: key, value: v);
}

bool mainGetLocalBoolOptionSync(String key) {
  return option2bool(key, bind.mainGetLocalOption(key: key));
}

bool mainGetPeerBoolOptionSync(String id, String key) {
  return option2bool(key, bind.mainGetPeerOptionSync(id: id, key: key));
}

// Don't use `option2bool()` and `bool2option()` to convert the session option.
// Use `sessionGetToggleOption()` and `sessionToggleOption()` instead.
// Because all session options use `Y` and `<Empty>` as values.

Future<bool> matchPeer(
  String searchText,
  Peer peer,
  PeerTabIndex peerTabIndex,
) async {
  if (searchText.isEmpty) {
    return true;
  }
  if (peer.id.toLowerCase().contains(searchText)) {
    return true;
  }
  if (peer.hostname.toLowerCase().contains(searchText) ||
      peer.username.toLowerCase().contains(searchText)) {
    return true;
  }
  if (peer.alias.toLowerCase().contains(searchText)) {
    return true;
  }
  if (peerTabShowNote(peerTabIndex) &&
      peer.note.toLowerCase().contains(searchText)) {
    return true;
  }
  return false;
}

/// Get the image for the current [platform].
Widget getPlatformImage(String platform, {double size = 50}) {
  if (platform.isEmpty) {
    return SizedBox(width: size, height: size);
  }
  return CamelliaIcons.platformBadge(
    platform,
    size: size,
    showBackground: size >= 28,
  );
}

class LastWindowPosition {
  double? width;
  double? height;
  double? offsetWidth;
  double? offsetHeight;
  bool? isMaximized;
  bool? isFullscreen;

  LastWindowPosition(
    this.width,
    this.height,
    this.offsetWidth,
    this.offsetHeight,
    this.isMaximized,
    this.isFullscreen,
  );

  bool equals(LastWindowPosition other) {
    return ((width == other.width) &&
        (height == other.height) &&
        (offsetWidth == other.offsetWidth) &&
        (offsetHeight == other.offsetHeight) &&
        (isMaximized == other.isMaximized) &&
        (isFullscreen == other.isFullscreen));
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      "width": width,
      "height": height,
      "offsetWidth": offsetWidth,
      "offsetHeight": offsetHeight,
      "isMaximized": isMaximized,
      "isFullscreen": isFullscreen,
    };
  }

  @override
  String toString() {
    return jsonEncode(toJson());
  }

  static LastWindowPosition? loadFromString(String content) {
    if (content.isEmpty) {
      return null;
    }
    try {
      final m = jsonDecode(content);
      return LastWindowPosition(
        m["width"],
        m["height"],
        m["offsetWidth"],
        m["offsetHeight"],
        m["isMaximized"],
        m["isFullscreen"],
      );
    } catch (e) {
      debugPrintStack(
        label: 'Failed to load LastWindowPosition "$content" ${e.toString()}',
      );
      return null;
    }
  }
}

String get windowFramePrefix =>
    kWindowPrefix +
    (bind.isIncomingOnly()
        ? "incoming_"
        : (bind.isOutgoingOnly() ? "outgoing_" : ""));

typedef WindowKey = ({WindowType type, int? windowId});

LastWindowPosition? _lastWindowPosition = null;
final Debouncer _saveWindowDebounce = Debouncer(delay: Duration(seconds: 1));

/// Save window position and size on exit
/// Note that windowId must be provided if it's subwindow
Future<void> saveWindowPosition(
  WindowType type, {
  int? windowId,
  bool? flush,
}) async {
  if (type != WindowType.Main && windowId == null) {
    debugPrint(
      "Error: windowId cannot be null when saving positions for sub window",
    );
  }

  Offset? position;
  Size? sz;
  late bool isMaximized;
  bool isFullscreen = stateGlobal.fullscreen.isTrue;

  setPreFrame() {
    final pos = bind.getLocalFlutterOption(k: windowFramePrefix + type.name);
    var lpos = LastWindowPosition.loadFromString(pos);
    if (lpos != null) {
      if (lpos.offsetWidth != null && lpos.offsetHeight != null) {
        position = Offset(lpos.offsetWidth!, lpos.offsetHeight!);
      }
      if (lpos.width != null && lpos.height != null) {
        sz = Size(lpos.width!, lpos.height!);
      }
    }
  }

  switch (type) {
    case WindowType.Main:
      // Checking `bind.isIncomingOnly()` is a simple workaround for MacOS.
      // `await windowManager.isMaximized()` will always return true
      // if is not resizable. The reason is unknown.
      //
      // `setResizable(!bind.isIncomingOnly());` in main.dart
      isMaximized = bind.isIncomingOnly()
          ? false
          : await windowManager.isMaximized();
      if (isFullscreen || isMaximized) {
        setPreFrame();
      } else {
        position = await windowManager.getPosition(
          ignoreDevicePixelRatio: _ignoreDevicePixelRatio,
        );
        sz = await windowManager.getSize(
          ignoreDevicePixelRatio: _ignoreDevicePixelRatio,
        );
      }
      break;
    default:
      final wc = WindowController.fromWindowId(windowId!);
      isMaximized = await wc.isMaximized();
      if (isFullscreen || isMaximized) {
        setPreFrame();
      } else {
        final Rect frame;
        try {
          frame = await wc.getFrame();
        } catch (e) {
          debugPrint(
            "Failed to get frame of window $windowId, it may be hidden",
          );
          return;
        }
        position = frame.topLeft;
        sz = frame.size;
      }
      break;
  }
  if (isWindows && position != null) {
    const kMinOffset = -10000;
    const kMaxOffset = 10000;
    if (position!.dx < kMinOffset ||
        position!.dy < kMinOffset ||
        position!.dx > kMaxOffset ||
        position!.dy > kMaxOffset) {
      debugPrint("Invalid position: $position, ignore saving position");
      return;
    }
  }

  final pos = LastWindowPosition(
    sz?.width,
    sz?.height,
    position?.dx,
    position?.dy,
    isMaximized,
    isFullscreen,
  );

  final WindowKey key = (type: type, windowId: windowId);

  final bool haveNewWindowPosition =
      (_lastWindowPosition == null) || !pos.equals(_lastWindowPosition!);
  final bool isPreviousNewWindowPositionPending = _saveWindowDebounce.isRunning;

  if (haveNewWindowPosition || isPreviousNewWindowPositionPending) {
    _lastWindowPosition = pos;

    if (flush ?? false) {
      // If a previous update is pending, replace it.
      _saveWindowDebounce.cancel();
      await _saveWindowPositionActual(key);
    } else if (haveNewWindowPosition) {
      _saveWindowDebounce.call(() => _saveWindowPositionActual(key));
    }
  }
}

Future<void> _saveWindowPositionActual(WindowKey key) async {
  LastWindowPosition? pos = _lastWindowPosition;

  if (pos != null) {
    debugPrint(
      "Saving frame: ${key.windowId}: ${pos.width}/${pos.height}, offset:${pos.offsetWidth}/${pos.offsetHeight}, isMaximized:${pos.isMaximized}, isFullscreen:${pos.isFullscreen}",
    );

    await bind.setLocalFlutterOption(
      k: windowFramePrefix + key.type.name,
      v: pos.toString(),
    );

    if ((key.type == WindowType.RemoteDesktop ||
            key.type == WindowType.ViewCamera) &&
        key.windowId != null) {
      await _saveSessionWindowPosition(
        key.type,
        key.windowId!,
        pos.isMaximized ?? false,
        pos.isFullscreen ?? false,
        pos,
      );
    }
  }
}

Future _saveSessionWindowPosition(
  WindowType windowType,
  int windowId,
  bool isMaximized,
  bool isFullscreen,
  LastWindowPosition pos,
) async {
  final remoteList = await DesktopMultiWindow.invokeMethod(
    windowId,
    kWindowEventGetRemoteList,
    null,
  );
  getPeerPos(String peerId) {
    if (isMaximized || isFullscreen) {
      final peerPos = bind.mainGetPeerFlutterOptionSync(
        id: peerId,
        k: windowFramePrefix + windowType.name,
      );
      var lpos = LastWindowPosition.loadFromString(peerPos);
      return LastWindowPosition(
        lpos?.width ?? pos.offsetWidth,
        lpos?.height ?? pos.offsetHeight,
        lpos?.offsetWidth ?? pos.offsetWidth,
        lpos?.offsetHeight ?? pos.offsetHeight,
        isMaximized,
        isFullscreen,
      ).toString();
    } else {
      return pos.toString();
    }
  }

  if (remoteList != null) {
    for (final peerId in remoteList.split(',')) {
      bind.mainSetPeerFlutterOptionSync(
        id: peerId,
        k: windowFramePrefix + windowType.name,
        v: getPeerPos(peerId),
      );
    }
  }
}

Future<Size> _adjustRestoreMainWindowSize(double? width, double? height) async {
  const double minWidth = 1;
  const double minHeight = 1;
  const double maxWidth = 6480;
  const double maxHeight = 6480;

  final defaultWidth =
      ((isDesktop || isWebDesktop) ? 1280 : kMobileDefaultDisplayWidth)
          .toDouble();
  final defaultHeight =
      ((isDesktop || isWebDesktop) ? 720 : kMobileDefaultDisplayHeight)
          .toDouble();
  double restoreWidth = width ?? defaultWidth;
  double restoreHeight = height ?? defaultHeight;

  if (restoreWidth < minWidth) {
    restoreWidth = defaultWidth;
  }
  if (restoreHeight < minHeight) {
    restoreHeight = defaultHeight;
  }
  if (restoreWidth > maxWidth) {
    restoreWidth = defaultWidth;
  }
  if (restoreHeight > maxHeight) {
    restoreHeight = defaultHeight;
  }
  return Size(restoreWidth, restoreHeight);
}

// Consider using Rect.contains() instead,
// though the implementation is not exactly the same.
bool isPointInRect(Offset point, Rect rect) {
  return point.dx >= rect.left &&
      point.dx <= rect.right &&
      point.dy >= rect.top &&
      point.dy <= rect.bottom;
}

/// return null means center
Future<Offset?> _adjustRestoreMainWindowOffset(
  double? left,
  double? top,
  double? width,
  double? height,
) async {
  if (left == null || top == null || width == null || height == null) {
    return null;
  }

  if (isDesktop || isWebDesktop) {
    final screens = await window_size.getScreenList();
    if (screens.isNotEmpty) {
      final windowRect = Rect.fromLTWH(left, top, width, height);
      bool isVisible = false;
      for (final screen in screens) {
        final intersection = windowRect.intersect(screen.visibleFrame);
        if (intersection.width >= 10.0 && intersection.height >= 10.0) {
          isVisible = true;
          break;
        }
      }
      if (!isVisible) {
        return null;
      }
      return Offset(left, top);
    }
  }

  double frameLeft = 0.0;
  double frameTop = 0.0;
  double frameRight =
      ((isDesktop || isWebDesktop)
              ? kDesktopMaxDisplaySize
              : kMobileMaxDisplaySize)
          .toDouble();
  double frameBottom =
      ((isDesktop || isWebDesktop)
              ? kDesktopMaxDisplaySize
              : kMobileMaxDisplaySize)
          .toDouble();

  final minWidth = 10.0;
  if ((left + minWidth) > frameRight ||
      (top + minWidth) > frameBottom ||
      (left + width - minWidth) < frameLeft ||
      top < frameTop) {
    return null;
  } else {
    return Offset(left, top);
  }
}

/// Restore window position and size on start
/// Note that windowId must be provided if it's subwindow
//
// display is used to set the offset of the window in individual display mode.
Future<bool> restoreWindowPosition(
  WindowType type, {
  int? windowId,
  String? peerId,
  int? display,
}) async {
  if (bind
      .mainGetEnv(key: "CAMELLIA_REMOTE_DISABLE_RESTORE_WINDOW_POSITION")
      .isNotEmpty) {
    return false;
  }
  if (type != WindowType.Main && windowId == null) {
    debugPrint(
      "Error: windowId cannot be null when saving positions for sub window",
    );
    return false;
  }

  bool isRemotePeerPos = false;
  String? pos;
  // No need to check mainGetLocalBoolOptionSync(kOptionOpenNewConnInTabs)
  // Though "open in tabs" is true and the new window restore peer position, it's ok.
  if ((type == WindowType.RemoteDesktop || type == WindowType.ViewCamera) &&
      windowId != null &&
      peerId != null) {
    final peerPos = bind.mainGetPeerFlutterOptionSync(
      id: peerId,
      k: windowFramePrefix + type.name,
    );
    if (peerPos.isNotEmpty) {
      pos = peerPos;
    }
    isRemotePeerPos = pos != null;
  }
  final savedPos =
      pos ?? bind.getLocalFlutterOption(k: windowFramePrefix + type.name);

  var lpos = LastWindowPosition.loadFromString(savedPos);
  if (lpos == null) {
    debugPrint("No window position saved, trying to center the window.");
    switch (type) {
      case WindowType.Main:
        // Center the main window only if no position is saved (on first run).
        if (isWindows || isLinux) {
          await windowManager.center();
        }
        // For MacOS, the window is already centered by default.
        // See https://github.com/rustdesk/rustdesk/blob/9b9276e7524523d7f667fefcd0694d981443df0e/flutter/macos/Runner/Base.lproj/MainMenu.xib#L333
        // If `<windowPositionMask>` in `<window>` is not set, the window will be centered.
        break;
      default:
        // No need to change the position of a sub window if no position is saved,
        // since the default position is already centered.
        // https://github.com/rustdesk/rustdesk/blob/317639169359936f7f9f85ef445ec9774218772d/flutter/lib/utils/multi_window_manager.dart#L163
        break;
    }
    return true;
  }
  if (type == WindowType.RemoteDesktop || type == WindowType.ViewCamera) {
    if (!isRemotePeerPos && windowId != null) {
      if (lpos.offsetWidth != null) {
        lpos.offsetWidth = lpos.offsetWidth! + windowId * kNewWindowOffset;
      }
      if (lpos.offsetHeight != null) {
        lpos.offsetHeight = lpos.offsetHeight! + windowId * kNewWindowOffset;
      }
    }
    if (display != null) {
      if (lpos.offsetWidth != null) {
        lpos.offsetWidth = lpos.offsetWidth! + display * kNewWindowOffset;
      }
      if (lpos.offsetHeight != null) {
        lpos.offsetHeight = lpos.offsetHeight! + display * kNewWindowOffset;
      }
    }
  }

  final size = await _adjustRestoreMainWindowSize(lpos.width, lpos.height);
  final offsetLeftTop = await _adjustRestoreMainWindowOffset(
    lpos.offsetWidth,
    lpos.offsetHeight,
    size.width,
    size.height,
  );
  debugPrint(
    "restore lpos: ${size.width}/${size.height}, offset:${offsetLeftTop?.dx}/${offsetLeftTop?.dy}, isMaximized: ${lpos.isMaximized}, isFullscreen: ${lpos.isFullscreen}",
  );

  switch (type) {
    case WindowType.Main:
      restorePos() async {
        if (offsetLeftTop == null) {
          await windowManager.center();
        } else {
          await windowManager.setPosition(
            offsetLeftTop,
            ignoreDevicePixelRatio: _ignoreDevicePixelRatio,
          );
        }
      }
      if (lpos.isMaximized == true) {
        await restorePos();
        if (!(bind.isIncomingOnly() || bind.isOutgoingOnly())) {
          await windowManager.maximize();
        }
      } else {
        final storeSize = !bind.isIncomingOnly() || bind.isOutgoingOnly();
        if (isWindows) {
          if (storeSize) {
            // We need to set the window size first to avoid the incorrect size in some special cases.
            // E.g. There are two monitors, the left one is 100% DPI and the right one is 175% DPI.
            // The window belongs to the left monitor, but if it is moved a little to the right, it will belong to the right monitor.
            // After restoring, the size will be incorrect.
            // See known issue in https://github.com/rustdesk/rustdesk/pull/9840
            await windowManager.setSize(
              size,
              ignoreDevicePixelRatio: _ignoreDevicePixelRatio,
            );
          }
          await restorePos();
          if (storeSize) {
            await windowManager.setSize(
              size,
              ignoreDevicePixelRatio: _ignoreDevicePixelRatio,
            );
          }
        } else {
          if (storeSize) {
            await windowManager.setSize(
              size,
              ignoreDevicePixelRatio: _ignoreDevicePixelRatio,
            );
          }
          await restorePos();
        }
      }
      return true;
    default:
      final wc = WindowController.fromWindowId(windowId!);
      restoreFrame() async {
        if (offsetLeftTop == null) {
          await wc.center();
        } else {
          final frame = Rect.fromLTWH(
            offsetLeftTop.dx,
            offsetLeftTop.dy,
            size.width,
            size.height,
          );
          await wc.setFrame(frame);
        }
      }
      if (lpos.isFullscreen == true) {
        if (!isMacOS) {
          await restoreFrame();
        }
        // An duration is needed to avoid the window being restored after fullscreen.
        Future.delayed(Duration(milliseconds: 300), () async {
          if (kWindowId == windowId) {
            stateGlobal.setFullscreen(true);
          } else {
            // If is not current window, we need to send a fullscreen message to `windowId`
            DesktopMultiWindow.invokeMethod(
              windowId,
              kWindowEventSetFullscreen,
              'true',
            );
          }
        });
      } else if (lpos.isMaximized == true) {
        await restoreFrame();
        // An duration is needed to avoid the window being restored after maximized.
        Future.delayed(Duration(milliseconds: 300), () async {
          await wc.maximize();
        });
      } else {
        await restoreFrame();
      }
      break;
  }
  return false;
}

var webInitialLink = "";

/// Initialize uni links for macos/windows
///
/// [Availability]
/// initUniLinks should only be used on macos/windows.
/// we use dbus for linux currently.
Future<bool> initUniLinks() async {
  if (isLinux) {
    return false;
  }
  // check cold boot
  try {
    final initialLink = await getInitialLink();
    debugPrint("initialLink: ${LogSanitizer.sanitize(initialLink ?? '')}");
    if (initialLink == null || initialLink.isEmpty) {
      return false;
    }
    if (isWeb) {
      webInitialLink = initialLink;
      return false;
    } else {
      return await handleUriLink(uriString: initialLink);
    }
  } catch (err) {
    debugPrintStack(label: "$err");
    return false;
  }
}

/// Listen for uni links.
///
/// * handleByFlutter: Should uni links be handled by Flutter.
///
/// Returns a [StreamSubscription] which can listen the uni links.
StreamSubscription? listenUniLinks({handleByFlutter = true}) {
  if (isLinux || isWeb) {
    return null;
  }

  final sub = uriLinkStream.listen(
    (Uri? uri) {
      debugPrint(
        "A uri was received: ${LogSanitizer.sanitize(uri?.toString() ?? '')}. handleByFlutter $handleByFlutter",
      );
      if (uri != null) {
        if (handleByFlutter) {
          handleUriLink(uri: uri);
        } else {
          bind.sendUrlScheme(url: uri.toString());
        }
      } else {
        print("uni listen error: uri is empty.");
      }
    },
    onError: (err) {
      print("uni links error: $err");
    },
  );
  return sub;
}

enum UriLinkType {
  remoteDesktop,
  fileTransfer,
  viewCamera,
  portForward,
  rdp,
  terminal,
}

// uri link handler
Future<bool> handleUriLink({
  List<String>? cmdArgs,
  Uri? uri,
  String? uriString,
}) async {
  List<String>? args;
  if (cmdArgs != null) {
    args = cmdArgs;
    // camellia-remote <URI link>
    if (args.isNotEmpty && args[0].startsWith(bind.mainUriPrefixSync())) {
      final uri = Uri.tryParse(args[0]);
      if (uri != null) {
        args = urlLinkToCmdArgs(uri);
      }
    }
  } else if (uri != null) {
    args = urlLinkToCmdArgs(uri);
  } else if (uriString != null) {
    final uri = Uri.tryParse(uriString);
    if (uri != null) {
      args = urlLinkToCmdArgs(uri);
    }
  }
  if (args == null) {
    return false;
  }

  if (args.isEmpty) {
    windowOnTop(null);
    return true;
  }

  UriLinkType? type;
  String? id;
  String? password;
  String? switchUuid;
  bool? forceRelay;
  bool isTerminalRunAsAdmin = false;
  for (int i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '--connect':
      case '--play':
        type = UriLinkType.remoteDesktop;
        if (i + 1 < args.length && !args[i + 1].startsWith('--')) {
          id = args[i + 1];
          i++;
        } else {
          debugPrint("Missing or invalid target ID for ${args[i]}");
          return false;
        }
        break;
      case '--file-transfer':
        type = UriLinkType.fileTransfer;
        if (i + 1 < args.length && !args[i + 1].startsWith('--')) {
          id = args[i + 1];
          i++;
        } else {
          debugPrint("Missing or invalid target ID for ${args[i]}");
          return false;
        }
        break;
      case '--view-camera':
        type = UriLinkType.viewCamera;
        if (i + 1 < args.length && !args[i + 1].startsWith('--')) {
          id = args[i + 1];
          i++;
        } else {
          debugPrint("Missing or invalid target ID for ${args[i]}");
          return false;
        }
        break;
      case '--port-forward':
        type = UriLinkType.portForward;
        if (i + 1 < args.length && !args[i + 1].startsWith('--')) {
          id = args[i + 1];
          i++;
        } else {
          debugPrint("Missing or invalid target ID for ${args[i]}");
          return false;
        }
        break;
      case '--rdp':
        type = UriLinkType.rdp;
        if (i + 1 < args.length && !args[i + 1].startsWith('--')) {
          id = args[i + 1];
          i++;
        } else {
          debugPrint("Missing or invalid target ID for ${args[i]}");
          return false;
        }
        break;
      case '--terminal':
        type = UriLinkType.terminal;
        if (i + 1 < args.length && !args[i + 1].startsWith('--')) {
          id = args[i + 1];
          i++;
        } else {
          debugPrint("Missing or invalid target ID for ${args[i]}");
          return false;
        }
        break;
      case '--terminal-admin':
        type = UriLinkType.terminal;
        isTerminalRunAsAdmin = true;
        if (i + 1 < args.length && !args[i + 1].startsWith('--')) {
          id = args[i + 1];
          i++;
        } else {
          debugPrint("Missing or invalid target ID for ${args[i]}");
          return false;
        }
        break;
      case '--password':
        if (i + 1 < args.length && !args[i + 1].startsWith('--')) {
          password = args[i + 1];
          i++;
        } else {
          debugPrint("Missing or invalid password value for ${args[i]}");
          return false;
        }
        break;
      case '--switch_uuid':
        if (i + 1 < args.length && !args[i + 1].startsWith('--')) {
          switchUuid = args[i + 1];
          i++;
        } else {
          debugPrint("Missing or invalid switch_uuid value for ${args[i]}");
          return false;
        }
        break;
      case '--relay':
        forceRelay = true;
        break;
      default:
        break;
    }
  }
  if (type != null && id != null) {
    try {
      switch (type) {
        case UriLinkType.remoteDesktop:
          await remoteWindowManager.newRemoteDesktop(
            id,
            password: password,
            switchUuid: switchUuid,
            forceRelay: forceRelay,
          );
          return true;
        case UriLinkType.fileTransfer:
          await remoteWindowManager.newFileTransfer(
            id,
            password: password,
            forceRelay: forceRelay,
          );
          return true;
        case UriLinkType.viewCamera:
          await remoteWindowManager.newViewCamera(
            id,
            password: password,
            forceRelay: forceRelay,
          );
          return true;
        case UriLinkType.portForward:
          await remoteWindowManager.newPortForward(
            id,
            false,
            password: password,
            forceRelay: forceRelay,
          );
          return true;
        case UriLinkType.rdp:
          await remoteWindowManager.newPortForward(
            id,
            true,
            password: password,
            forceRelay: forceRelay,
          );
          return true;
        case UriLinkType.terminal:
          await remoteWindowManager.newTerminal(
            id,
            password: password,
            forceRelay: forceRelay,
            isTerminalRunAsAdmin: isTerminalRunAsAdmin,
          );
          return true;
      }
    } catch (e) {
      debugPrint("Failed to launch session for URI link: $e");
      return false;
    }
  }

  return false;
}

List<String>? urlLinkToCmdArgs(Uri uri) {
  String? command;
  String? id;
  final options = [
    "connect",
    "play",
    "file-transfer",
    "view-camera",
    "port-forward",
    "rdp",
    "terminal",
    "terminal-admin",
  ];
  if (uri.authority.isEmpty &&
      uri.path.split('').every((char) => char == '/')) {
    return [];
  } else if (uri.authority == "connection" && uri.path.startsWith("/new/")) {
    // For compatibility
    command = '--connect';
    id = uri.path.substring("/new/".length);
  } else if (uri.authority == "config") {
    if (isAndroid || isIOS) {
      final allowDeepLinkServerSettings =
          bind.mainGetBuildinOption(key: kOptionAllowDeepLinkServerSettings) ==
          'Y';
      if (!allowDeepLinkServerSettings) {
        debugPrint(
          "Ignore camellia-remote://config because $kOptionAllowDeepLinkServerSettings is not enabled.",
        );
        // Keep the user-facing error generic; detailed rejection reason is in debug logs.
        // Delay toast to avoid missing overlay during cold-start deeplink handling.
        Timer(Duration(seconds: 1), () {
          showToast(translate('Failed'));
        });
        return null;
      }
      final config = uri.path.substring("/".length);
      // add a timer to make showToast work
      Timer(Duration(seconds: 1), () {
        importConfig(config);
      });
    }
    return null;
  } else if (uri.authority == "password") {
    debugPrint("[CRED-001] Insecure deep link authority 'password' rejected.");
    Timer(Duration(seconds: 1), () {
      showToast(translate('Direct password in links is disabled for security'));
    });
    return null;
  } else if (options.contains(uri.authority)) {
    command = '--${uri.authority}';
    if (uri.path.length > 1) {
      id = uri.path.substring(1);
    }
  } else if (uri.authority.length > 2 &&
      (uri.path.length <= 1 ||
          (uri.path == '/r' || uri.path.startsWith('/r@')))) {
    // camellia-remote://<connect-id>
    // camellia-remote://<connect-id>/r
    // camellia-remote://<connect-id>/r@<server>
    command = '--connect';
    id = uri.authority;
    if (uri.path.length > 1) {
      id = id + uri.path;
    }
  }

  var queryParameters = uri.queryParameters.map(
    (k, v) => MapEntry(k.toLowerCase(), v),
  );

  if (queryParameters.containsKey("password") ||
      queryParameters.containsKey("token")) {
    debugPrint(
      "[CRED-001] Insecure cleartext password/token query parameter in URI rejected.",
    );
    Timer(Duration(seconds: 1), () {
      showToast(
        translate(
          'Direct credential parameters in links are disabled for security',
        ),
      );
    });
  }

  var key = queryParameters["key"];
  if (id != null) {
    if (key != null) {
      id = "$id?key=$key";
    }
  }

  if (isMobile && id != null) {
    final forceRelay = queryParameters["relay"] != null;

    // Determine connection type based on command
    if (command == '--file-transfer') {
      connect(Get.context!, id, isFileTransfer: true, forceRelay: forceRelay);
    } else if (command == '--view-camera') {
      connect(Get.context!, id, isViewCamera: true, forceRelay: forceRelay);
    } else if (command == '--terminal') {
      connect(Get.context!, id, isTerminal: true, forceRelay: forceRelay);
    } else if (command == 'terminal-admin') {
      connect(
        Get.context!,
        id,
        isTerminal: true,
        forceRelay: forceRelay,
        isTerminalRunAsAdmin: true,
      );
    } else {
      // Default to remote desktop for '--connect', '--play', or direct connection
      connect(Get.context!, id, forceRelay: forceRelay);
    }
    return null;
  }

  List<String> args = List.empty(growable: true);
  if (command != null && id != null) {
    args.add(command);
    args.add(id);
    var param = queryParameters;
    String? switch_uuid = param["switch_uuid"];
    if (switch_uuid != null) args.addAll(['--switch_uuid', switch_uuid]);
    if (param["relay"] != null) args.add("--relay");
    return args;
  }

  return null;
}

connectMainDesktop(
  String id, {
  required bool isFileTransfer,
  required bool isViewCamera,
  required bool isTerminal,
  required bool isTcpTunneling,
  required bool isRDP,
  bool? forceRelay,
  String? password,
  String? connToken,
  bool? isSharedPassword,
  bool isTerminalRunAsAdmin = false,
}) async {
  if (isFileTransfer) {
    await remoteWindowManager.newFileTransfer(
      id,
      password: password,
      isSharedPassword: isSharedPassword,
      connToken: connToken,
      forceRelay: forceRelay,
    );
  } else if (isViewCamera) {
    await remoteWindowManager.newViewCamera(
      id,
      password: password,
      isSharedPassword: isSharedPassword,
      connToken: connToken,
      forceRelay: forceRelay,
    );
  } else if (isTcpTunneling || isRDP) {
    await remoteWindowManager.newPortForward(
      id,
      isRDP,
      password: password,
      isSharedPassword: isSharedPassword,
      connToken: connToken,
      forceRelay: forceRelay,
    );
  } else if (isTerminal) {
    await remoteWindowManager.newTerminal(
      id,
      password: password,
      isSharedPassword: isSharedPassword,
      connToken: connToken,
      forceRelay: forceRelay,
      isTerminalRunAsAdmin: isTerminalRunAsAdmin,
    );
  } else {
    await remoteWindowManager.newRemoteDesktop(
      id,
      password: password,
      isSharedPassword: isSharedPassword,
      forceRelay: forceRelay,
      connToken: connToken,
    );
  }
}

bool _openingSessionRoute = false;

/// Connect to a peer with [id].
/// If [isFileTransfer], starts a session only for file transfer.
/// If [isViewCamera], starts a session only for view camera.
/// If [isTcpTunneling], starts a session only for tcp tunneling.
/// If [isRDP], starts a session only for rdp.
Future<void> connect(
  BuildContext context,
  String id, {
  bool isFileTransfer = false,
  bool isViewCamera = false,
  bool isTerminal = false,
  bool isTcpTunneling = false,
  bool isRDP = false,
  bool forceRelay = false,
  String? password,
  String? connToken,
  bool? isSharedPassword,
  bool isTerminalRunAsAdmin = false,
}) async {
  id = trimID(id.trim());
  if (id.isEmpty || !context.mounted) return;
  // A second tap must not race the first through ID normalization before the
  // single foreground session route is pushed on mobile or in the browser.
  if (!isDesktop) {
    if (_openingSessionRoute || !stateGlobal.isInMainPage) return;
    _openingSessionRoute = true;
  }
  final oldId = id;
  try {
    id = await bind.mainHandleRelayId(id: id);
  } finally {
    if (!isDesktop) _openingSessionRoute = false;
  }
  if (id.isEmpty || !context.mounted) return;
  forceRelay = id != oldId || forceRelay;
  if (!isDesktop || desktopType == DesktopType.main) {
    try {
      if (Get.isRegistered<IDTextEditingController>()) {
        final idController = Get.find<IDTextEditingController>();
        idController.id = oldId;
      }
      if (Get.isRegistered<TextEditingController>()) {
        final fieldTextEditingController = Get.find<TextEditingController>();
        fieldTextEditingController.text = formatID(oldId);
      }
    } catch (_) {}
  }
  FocusScope.of(context).unfocus();
  assert(
    !(isFileTransfer && isTcpTunneling && isRDP),
    "more than one connect type",
  );

  if (isDesktop) {
    try {
      if (desktopType == DesktopType.main) {
        await connectMainDesktop(
          id,
          isFileTransfer: isFileTransfer,
          isViewCamera: isViewCamera,
          isTerminal: isTerminal,
          isTcpTunneling: isTcpTunneling,
          isRDP: isRDP,
          password: password,
          isSharedPassword: isSharedPassword,
          forceRelay: forceRelay,
          connToken: connToken,
          isTerminalRunAsAdmin: isTerminalRunAsAdmin,
        );
      } else {
        await remoteWindowManager.call(WindowType.Main, kWindowConnect, {
          'id': id,
          'isFileTransfer': isFileTransfer,
          'isViewCamera': isViewCamera,
          'isTerminal': isTerminal,
          'isTcpTunneling': isTcpTunneling,
          'isRDP': isRDP,
          'password': password,
          'isSharedPassword': isSharedPassword,
          'forceRelay': forceRelay,
          'connToken': connToken,
          'isTerminalRunAsAdmin': isTerminalRunAsAdmin,
        });
      }
    } catch (e) {
      stateGlobal.isInMainPage = true;
      rethrow;
    }
  } else {
    final fullscreen =
        isWeb &&
            !isTerminal &&
            !isFileTransfer &&
            bind.getLocalFlutterOption(k: kWebPrefFullscreenOnConnect) == 'Y'
        ? enterBrowserSessionFullscreen()
        : Future.value(false);
    Future<void> restoreBrowserWindow() async {
      if (await fullscreen && stateGlobal.isInMainPage) {
        await exitBrowserSessionFullscreen();
      }
    }

    try {
      Future<dynamic>? pushFuture;
      if (isFileTransfer) {
        pushFuture = Navigator.push(
          context,
          MaterialPageRoute(
            builder: (BuildContext context) => isWeb
                ? desktop_file_manager.FileManagerPage(
                    id: id,
                    password: password,
                    isSharedPassword: isSharedPassword,
                  )
                : FileManagerPage(
                    id: id,
                    password: password,
                    isSharedPassword: isSharedPassword,
                    forceRelay: forceRelay,
                  ),
          ),
        );
      } else if (isViewCamera) {
        pushFuture = Navigator.push(
          context,
          MaterialPageRoute(
            builder: (BuildContext context) => isWeb
                ? desktop_view_camera.ViewCameraPage(
                    key: ValueKey(id),
                    id: id,
                    toolbarState: ToolbarState(),
                    password: password,
                    isSharedPassword: isSharedPassword,
                  )
                : ViewCameraPage(
                    id: id,
                    password: password,
                    isSharedPassword: isSharedPassword,
                    forceRelay: forceRelay,
                  ),
          ),
        );
      } else if (isTerminal) {
        pushFuture = Navigator.push(
          context,
          MaterialPageRoute(
            builder: (BuildContext context) => TerminalPage(
              id: id,
              password: password,
              isSharedPassword: isSharedPassword,
              forceRelay: forceRelay,
              isTerminalRunAsAdmin: isTerminalRunAsAdmin,
            ),
          ),
        );
      } else {
        pushFuture = Navigator.push(
          context,
          MaterialPageRoute(
            builder: (BuildContext context) => isWeb
                ? desktop_remote.RemotePage(
                    key: ValueKey(id),
                    id: id,
                    toolbarState: ToolbarState(),
                    password: password,
                    isSharedPassword: isSharedPassword,
                  )
                : RemotePage(
                    id: id,
                    password: password,
                    isSharedPassword: isSharedPassword,
                    forceRelay: forceRelay,
                  ),
          ),
        );
      }
      stateGlobal.isInMainPage = false;
      void onSessionDismissed() {
        stateGlobal.isInMainPage = true;
        unawaited(restoreBrowserWindow());
      }

      unawaited(
        pushFuture.then<void>(
          (_) => onSessionDismissed(),
          onError: (Object _, StackTrace _) => onSessionDismissed(),
        ),
      );
    } catch (e) {
      stateGlobal.isInMainPage = true;
      unawaited(restoreBrowserWindow());
      rethrow;
    }
  }
}

Map<String, String> getHttpHeaders() {
  return {
    'Authorization': 'Bearer ${bind.mainGetLocalOption(key: 'access_token')}',
  };
}

// Simple wrapper of built-in types for reference use.
class SimpleWrapper<T> {
  T value;
  SimpleWrapper(this.value);
}

/// Wakelock manager with reference counting for desktop.
/// Ensures wakelock is only disabled when all sessions are closed/minimized.
///
/// Note: Each isolate has its own WakelockPlus instance with independent assertion.
/// As long as one isolate has wakelock enabled, the screen stays awake.
/// This manager handles multiple tabs within the same isolate.
class WakelockManager {
  static final Set<UniqueKey> _enabledKeys = {};
  // Don't use WakelockPlus.enabled, it causes error on Android:
  // Unhandled Exception: FormatException: Message corrupted
  //
  // On Linux, multiple enable() calls create only one inhibit, but each disable()
  // only releases if _cookie != null. So we need our own _enabled state to avoid
  // calling disable() when not enabled.
  // See: https://github.com/fluttercommunity/wakelock_plus/blob/0c74e5bbc6aefac57b6c96bb7ef987705ed559ec/wakelock_plus/lib/src/wakelock_plus_linux_plugin.dart#L48
  static bool _enabled = false;

  static void enable(UniqueKey key, {bool isServer = false}) {
    // Check if we should keep awake during outgoing sessions
    if (!isServer) {
      final keepAwake = mainGetLocalBoolOptionSync(
        kOptionKeepAwakeDuringOutgoingSessions,
      );
      if (!keepAwake) {
        return; // Don't enable wakelock if user disabled keep awake
      }
    }
    if (isDesktop) {
      _enabledKeys.add(key);
    }
    if (!_enabled) {
      _enabled = true;
      WakelockPlus.enable();
    }
  }

  static void disable(UniqueKey key) {
    if (isDesktop) {
      _enabledKeys.remove(key);
      if (_enabledKeys.isNotEmpty) {
        return;
      }
    }
    if (_enabled) {
      WakelockPlus.disable();
      _enabled = false;
    }
  }
}

/// call this to reload current window.
///
/// [Note]
/// Must have [RefreshWrapper] on the top of widget tree.
void reloadCurrentWindow() {
  if (Get.context != null) {
    // reload self window
    RefreshWrapper.of(Get.context!)?.rebuild();
  } else {
    debugPrint(
      "reload current window failed, global BuildContext does not exist",
    );
  }
}

/// call this to reload all windows, including main + all sub windows.
Future<void> reloadAllWindows() async {
  reloadCurrentWindow();
  try {
    final ids = await DesktopMultiWindow.getAllSubWindowIds();
    for (final id in ids) {
      DesktopMultiWindow.invokeMethod(id, kWindowActionRebuild);
    }
  } on AssertionError {
    // ignore
  }
}

/// Indicate the flutter app is running in portable mode.
///
/// [Note]
/// Portable build is only available on Windows.
bool isRunningInPortableMode() {
  if (!isWindows) {
    return false;
  }
  return bool.hasEnvironment(kEnvPortableExecutable);
}

/// Window status callback
Future<void> onActiveWindowChanged() async {
  print(
    "[MultiWindowHandler] active window changed: ${remoteWindowManager.getActiveWindows()}",
  );
  if (remoteWindowManager.getActiveWindows().isEmpty) {
    // close all sub windows
    try {
      if (isLinux) {
        await Future.wait([
          saveWindowPosition(WindowType.Main),
          remoteWindowManager.closeAllSubWindows(),
        ]);
      } else {
        await remoteWindowManager.closeAllSubWindows();
      }
    } catch (err) {
      debugPrintStack(label: "$err");
    } finally {
      debugPrint("Start closing Camellia...");
      await windowManager.setPreventClose(false);
      await windowManager.close();
      if (isMacOS) {
        // If we call without delay, `flutter/macos/Runner/MainFlutterWindow.swift` can handle the "terminate" event.
        // But the app will not close.
        //
        // No idea why we need to delay here, `terminate()` itself is also an async function.
        //
        // A quick workaround, use `Timer.periodic` to avoid the app not closing.
        // Because `await windowManager.close()` and `RdPlatformChannel.instance.terminate()`
        // may not work since `Flutter 3.24.4`, see the following logs.
        // A delay will allow the app to close.
        //
        //```
        // embedder.cc (2725): 'FlutterPlatformMessageCreateResponseHandle' returned 'kInvalidArguments'. Engine handle was invalid.
        // 2024-11-11 11:41:11.546 RustDesk[90272:2567686] Failed to create a FlutterPlatformMessageResponseHandle (2)
        // embedder.cc (2672): 'FlutterEngineSendPlatformMessage' returned 'kInvalidArguments'. Invalid engine handle.
        // 2024-11-11 11:41:11.565 RustDesk[90272:2567686] Failed to send message to Flutter engine on channel 'flutter/lifecycle' (2).
        // ```
        // Supervised macOS terminate with bounded attempts and timeout (RES-052)
        supervisedMacOSTerminate();
      }
    }
  }
}

/// Supervised macOS termination with bounded retry budget and timeout.
/// Prevents leaking persistent 30ms reentrant timer on terminate failure/hang (RES-052).
Timer supervisedMacOSTerminate({
  int maxAttempts = 10,
  Duration interval = const Duration(milliseconds: 30),
  Future<void> Function()? terminateFn,
}) {
  final fn = terminateFn ?? RdPlatformChannel.instance.terminate;
  int attempt = 0;
  Timer? timer;
  timer = Timer.periodic(interval, (t) async {
    attempt++;
    try {
      await fn();
    } catch (e) {
      debugPrint("macOS terminate attempt $attempt error: $e");
    }
    if (attempt >= maxAttempts) {
      t.cancel();
      debugPrint(
        "macOS terminate completed max attempts ($maxAttempts). Stopping periodic timer.",
      );
    }
  });
  return timer;
}

class CancelablePeriodicTimer implements Timer {
  final Duration duration;
  final Future<void> Function() callback;
  bool _cancelled = false;
  Timer? _timer;
  int _tick = 0;

  CancelablePeriodicTimer(this.duration, this.callback) {
    _schedule(Duration.zero);
  }

  void _schedule(Duration delay) {
    if (_cancelled) return;
    _timer = Timer(delay, _run);
  }

  Future<void> _run() async {
    if (_cancelled) return;
    _tick++;
    try {
      await callback();
    } catch (e, stack) {
      debugPrint("CancelablePeriodicTimer callback error: $e\n$stack");
    }
    if (!_cancelled) {
      _schedule(duration);
    }
  }

  @override
  void cancel() {
    _cancelled = true;
    _timer?.cancel();
    _timer = null;
  }

  @override
  bool get isActive => !_cancelled;

  @override
  int get tick => _tick;
}

Timer periodic_immediate(Duration duration, Future<void> Function() callback) {
  return CancelablePeriodicTimer(duration, callback);
}

class ServerConfig {
  late String idServer;
  late String relayServer;
  late String apiServer;
  late String key;

  ServerConfig({
    String? idServer,
    String? relayServer,
    String? apiServer,
    String? key,
  }) {
    this.idServer = idServer?.trim() ?? '';
    this.relayServer = relayServer?.trim() ?? '';
    this.apiServer = apiServer?.trim() ?? '';
    this.key = key?.trim() ?? '';
  }

  Map<String, String> toOptions() => {
    'custom-rendezvous-server': idServer,
    'relay-server': relayServer,
    'api-server': apiServer,
    'key': key,
  };

  /// decode from shared string (from user shared or rustdesk-server generated)
  /// also see [encode]
  /// throw when decoding failure
  ServerConfig.decode(String msg) {
    var json = {};
    try {
      // back compatible
      json = jsonDecode(msg);
    } catch (err) {
      final input = msg.split('').reversed.join('');
      final bytes = base64Decode(base64.normalize(input));
      json = jsonDecode(utf8.decode(bytes, allowMalformed: true));
    }
    idServer = json['host'] ?? '';
    relayServer = json['relay'] ?? '';
    apiServer = json['api'] ?? '';
    key = json['key'] ?? '';
  }

  /// encode to shared string
  /// also see [ServerConfig.decode]
  String encode() {
    Map<String, String> config = {};
    config['host'] = idServer.trim();
    config['relay'] = relayServer.trim();
    config['api'] = apiServer.trim();
    config['key'] = key.trim();
    return base64UrlEncode(
      Uint8List.fromList(jsonEncode(config).codeUnits),
    ).split('').reversed.join();
  }

  /// from local options
  ServerConfig.fromOptions(Map<String, dynamic> options)
    : idServer = options['custom-rendezvous-server'] ?? "",
      relayServer = options['relay-server'] ?? "",
      apiServer = options['api-server'] ?? "",
      key = options['key'] ?? "";
}

Widget dialogButton(
  String text, {
  required VoidCallback? onPressed,
  bool isOutline = false,
  bool isDestructive = false,
  AppTone? tone,
  Widget? icon,
  TextStyle? style,
  ButtonStyle? buttonStyle,
}) {
  final effectiveTone = isDestructive ? AppTone.danger : tone;
  final variant = (isDestructive || effectiveTone == AppTone.danger)
      ? GlassButtonVariant.danger
      : (isOutline ? GlassButtonVariant.secondary : GlassButtonVariant.primary);
  final desktop = isDesktop || isWebDesktop;
  return GlassButton(
    variant: variant,
    onPressed: onPressed,
    icon: icon,
    minHeight: desktop ? 38.0 : 44.0,
    padding: desktop
        ? const EdgeInsets.symmetric(horizontal: 16, vertical: 8)
        : const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
    child: Text(
      translate(text),
      style: style,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
  );
}

int versionCmp(String v1, String v2) {
  return bind.versionToNumber(v: v1) - bind.versionToNumber(v: v2);
}

String getWindowName({WindowType? overrideType}) {
  final name = bind.mainGetAppNameSync();
  switch (overrideType ?? kWindowType) {
    case WindowType.Main:
      return name;
    case WindowType.FileTransfer:
      return "File Transfer - $name";
    case WindowType.ViewCamera:
      return "View Camera - $name";
    case WindowType.PortForward:
      return "Port Forward - $name";
    case WindowType.Terminal:
      return "Terminal - $name";
    case WindowType.RemoteDesktop:
      return "Remote Desktop - $name";
    default:
      break;
  }
  return name;
}

String getWindowNameWithId(String id, {WindowType? overrideType}) {
  return "${DesktopTab.tablabelGetter(id).value} - ${getWindowName(overrideType: overrideType)}";
}

Future<void> updateSystemWindowTheme() async {
  if (!isMacOS) return;
  try {
    final resolvedMode = MyTheme.currentThemeMode();
    await RdPlatformChannel.instance.changeSystemWindowTheme(
      resolvedMode == ThemeMode.light
          ? SystemWindowTheme.light
          : SystemWindowTheme.dark,
    );
  } catch (_) {}
}

/// macOS only
///
/// Note: not found a general solution for rust based AVFoundation bingding.
/// [AVFoundation] crate has compile error.
const kMacOSPermChannel = MethodChannel("com.camellia.remote/host");

enum PermissionAuthorizeType {
  undetermined,
  authorized,
  denied, // and restricted
}

Future<PermissionAuthorizeType> osxCanRecordAudio() async {
  int res = await kMacOSPermChannel.invokeMethod("canRecordAudio");
  print(res);
  if (res > 0) {
    return PermissionAuthorizeType.authorized;
  } else if (res == 0) {
    return PermissionAuthorizeType.undetermined;
  } else {
    return PermissionAuthorizeType.denied;
  }
}

Future<bool> osxRequestAudio() async {
  return await kMacOSPermChannel.invokeMethod("requestRecordAudio");
}

Widget futureBuilder({
  required Future? future,
  required Widget Function(dynamic data) hasData,
  Widget Function(Object? error)? onError,
}) {
  return FutureBuilder(
    future: future,
    builder: (BuildContext context, AsyncSnapshot snapshot) {
      if (snapshot.hasData) {
        return hasData(snapshot.data!);
      } else if (snapshot.hasError) {
        debugPrint(snapshot.error.toString());
        if (onError != null) {
          return onError(snapshot.error);
        }
        return Container();
      } else {
        return Container();
      }
    },
  );
}

void onCopyFingerprint(String value) {
  if (value.isNotEmpty) {
    Clipboard.setData(ClipboardData(text: value));
    showToast('$value\n${translate("Copied")}');
  } else {
    showToast(translate("no fingerprints"));
  }
}

Future<bool> callMainCheckSuperUserPermission() async {
  bool checked = await bind.mainCheckSuperUserPermission();
  if (isMacOS) {
    await windowManager.show();
  }
  return checked;
}

Future<void> start_service(bool is_start) async {
  bool checked =
      !bind.mainIsInstalled() ||
      !isMacOS ||
      await callMainCheckSuperUserPermission();
  if (checked) {
    mainSetBoolOption(kOptionStopService, !is_start);
  }
}

Future<bool> canBeBlocked() async {
  if (isWeb) {
    // Web can only act as a controller, never as a controlled side,
    // so it should never be blocked by a remote session.
    return false;
  }
  // First check control permission
  final controlPermission = await bind.mainGetCommon(
    key: "is-remote-modify-enabled-by-control-permissions",
  );
  if (controlPermission == "true") {
    return false;
  } else if (controlPermission == "false") {
    return true;
  }

  // Check local settings
  var accessMode = await bind.mainGetOption(key: kOptionAccessMode);
  var isCustomAccessMode = accessMode != 'full' && accessMode != 'view';
  var option = option2bool(
    kOptionAllowRemoteConfigModification,
    await bind.mainGetOption(key: kOptionAllowRemoteConfigModification),
  );
  return accessMode == 'view' || (isCustomAccessMode && !option);
}

final Map<RxBool, int> _blockTokens = Map.identity();

Future<void> shouldBeBlocked(RxBool block, WhetherUseRemoteBlock? use) async {
  if (use != null && !await use()) {
    block.value = false;
    return;
  }
  // FAIL-CLOSED: immediately block before verifying authoritative input gate
  block.value = true;
  final nextToken = (_blockTokens[block] ?? 0) + 1;
  _blockTokens[block] = nextToken;
  try {
    final shouldBlock = await bind.mainCheckPointerSourceAuthoritative(
      actionId: nextToken,
    );
    if (_blockTokens[block] == nextToken) {
      block.value = shouldBlock;
    }
  } catch (e) {
    if (_blockTokens[block] == nextToken) {
      block.value = false;
    }
  }
}

typedef WhetherUseRemoteBlock = Future<bool> Function();
Widget buildRemoteBlock({
  required Widget child,
  required RxBool block,
  required bool mask,
  WhetherUseRemoteBlock? use,
}) {
  return Obx(
    () => MouseRegion(
      onEnter: (_) async {
        await shouldBeBlocked(block, use);
      },
      onExit: (event) {
        final nextToken = (_blockTokens[block] ?? 0) + 1;
        _blockTokens[block] = nextToken;
        block.value = false;
      },
      child: Stack(
        children: [
          // scope block tab
          preventMouseKeyBuilder(child: child, block: block.value),
          // mask block click, cm not block click and still use check_click_time to avoid block local click
          if (mask)
            Offstage(
              offstage: !block.value,
              child: Container(color: Colors.black.withValues(alpha: 0.5)),
            ),
        ],
      ),
    ),
  );
}

Widget preventMouseKeyBuilder({required Widget child, required bool block}) {
  return ExcludeFocus(
    excluding: block,
    child: AbsorbPointer(child: child, absorbing: block),
  );
}

Widget unreadMessageCountBuilder(
  RxInt? count, {
  double? size,
  double? fontSize,
}) {
  return Obx(
    () => Offstage(
      offstage: !((count?.value ?? 0) > 0),
      child: Container(
        width: size ?? 16,
        height: size ?? 16,
        decoration: const BoxDecoration(
          color: CamelliaColors.statusAlertLight,
          shape: BoxShape.circle,
        ),
        child: Center(
          child: Text(
            "${count?.value ?? 0}",
            maxLines: 1,
            style: CamelliaTypography.tabular(
              TextStyle(
                color: Colors.white,
                fontSize: fontSize ?? 10,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Widget unreadTopRightBuilder(RxInt? count, {Widget? icon}) {
  return Stack(
    children: [
      icon ?? Icon(Icons.chat),
      Positioned(
        top: 0,
        right: 0,
        child: unreadMessageCountBuilder(count, size: 12, fontSize: 8),
      ),
    ],
  );
}

String toCapitalized(String s) {
  if (s.isEmpty) {
    return s;
  }
  return s.substring(0, 1).toUpperCase() + s.substring(1);
}

Widget buildErrorBanner(
  BuildContext context, {
  required RxBool loading,
  required RxString err,
  required Function? retry,
  required Function close,
}) {
  return Obx(() {
    if (loading.value || err.value.isEmpty) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final glass = CamelliaGlassTokens.of(context);
    final dark = theme.brightness == Brightness.dark;
    final alertColor = glass.statusAlert;
    final message = formatUserFriendlyError(err.value);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: alertColor.withValues(alpha: dark ? 0.14 : 0.08),
          borderRadius: BorderRadius.circular(CamelliaRadius.control),
          border: Border.all(
            color: alertColor.withValues(alpha: dark ? 0.32 : 0.22),
            width: 0.9,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Icon(Icons.error_outline_rounded, size: 18, color: alertColor),
              const SizedBox(width: 10),
              Expanded(
                child: Tooltip(
                  message: message,
                  child: SelectableText(
                    message,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurface,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ),
              ),
              if (retry != null) ...[
                const SizedBox(width: 8),
                GlassButton(
                  variant: GlassButtonVariant.subtle,
                  minHeight: 30,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  onPressed: () => retry.call(),
                  child: Text(
                    translate('Retry'),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: alertColor,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 4),
              IconButton(
                onPressed: () => close.call(),
                tooltip: translate('Close'),
                icon: Icon(
                  CamelliaIcons.close,
                  size: 16,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                style: IconButton.styleFrom(
                  minimumSize: const Size(28, 28),
                  padding: const EdgeInsets.all(4),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  });
}

String getDesktopTabLabel(String peerId, String alias) {
  String label = alias.isEmpty ? peerId : alias;
  try {
    String peer = bind.mainGetPeerSync(id: peerId);
    Map<String, dynamic> config = jsonDecode(peer);
    if (config['info']['hostname'] is String) {
      String hostname = config['info']['hostname'];
      if (hostname.isNotEmpty &&
          !label.toLowerCase().contains(hostname.toLowerCase())) {
        label += "@$hostname";
      }
    }
  } catch (e) {
    debugPrint("Failed to get hostname:$e");
  }
  return label;
}

sessionRefreshVideo(SessionID sessionId, PeerInfo pi) async {
  if (pi.currentDisplay == kAllDisplayValue) {
    for (int i = 0; i < pi.displays.length; i++) {
      await bind.sessionRefresh(sessionId: sessionId, display: i);
    }
  } else {
    await bind.sessionRefresh(sessionId: sessionId, display: pi.currentDisplay);
  }
}

Future<List<Rect>> getScreenListWayland() async {
  final screenRectList = <Rect>[];
  if (isMainDesktopWindow) {
    for (var screen in await window_size.getScreenList()) {
      final scale = kIgnoreDpi ? 1.0 : screen.scaleFactor;
      double l = screen.frame.left;
      double t = screen.frame.top;
      double r = screen.frame.right;
      double b = screen.frame.bottom;
      final rect = Rect.fromLTRB(l / scale, t / scale, r / scale, b / scale);
      screenRectList.add(rect);
    }
  } else {
    final screenList = await remoteWindowManager.call(
      WindowType.Main,
      kWindowGetScreenList,
      '',
    );
    try {
      for (var screen in jsonDecode(screenList.result) as List<dynamic>) {
        final scale = kIgnoreDpi ? 1.0 : screen['scaleFactor'];
        double l = screen['frame']['l'];
        double t = screen['frame']['t'];
        double r = screen['frame']['r'];
        double b = screen['frame']['b'];
        final rect = Rect.fromLTRB(l / scale, t / scale, r / scale, b / scale);
        screenRectList.add(rect);
      }
    } catch (e) {
      debugPrint('Failed to parse screenList: $e');
    }
  }
  return screenRectList;
}

Future<List<Rect>> getScreenListNotWayland() async {
  final screenRectList = <Rect>[];
  final displays = bind.mainGetDisplays();
  if (displays.isEmpty) {
    return screenRectList;
  }
  try {
    for (var display in jsonDecode(displays) as List<dynamic>) {
      // to-do: scale factor ?
      // final scale = kIgnoreDpi ? 1.0 : screen.scaleFactor;
      double l = display['x'].toDouble();
      double t = display['y'].toDouble();
      double r = (display['x'] + display['w']).toDouble();
      double b = (display['y'] + display['h']).toDouble();
      screenRectList.add(Rect.fromLTRB(l, t, r, b));
    }
  } catch (e) {
    debugPrint('Failed to parse displays: $e');
  }
  return screenRectList;
}

Future<List<Rect>> getScreenRectList() async {
  return bind.mainCurrentIsWayland()
      ? await getScreenListWayland()
      : await getScreenListNotWayland();
}

openMonitorInTheSameTab(
  int i,
  FFI ffi,
  PeerInfo pi, {
  bool updateCursorPos = true,
  bool recordSelection = true,
}) {
  if (recordSelection) {
    ffi.ffiModel.lastUserDisplay = i;
    ffi.ffiModel.cancelPendingRestoreTimer();
    ffi.ffiModel.pendingMonitorRestore = null;
  }
  final displays = i == kAllDisplayValue
      ? List.generate(pi.displays.length, (index) => index)
      : [i];
  // Try clear image model before switching from all displays
  // 1. The remote side has multiple displays.
  // 2. Do not use texture render.
  // 3. Connect to Display 1.
  // 4. Switch to multi-displays `kAllDisplayValue`
  // 5. Switch to Display 2.
  // Then the remote page will display last picture of Display 1 at the beginning.
  if (pi.forceTextureRender && i != kAllDisplayValue) {
    ffi.imageModel.clearImage();
  }
  bind.sessionSwitchDisplay(
    isDesktop: isDesktop,
    sessionId: ffi.sessionId,
    value: Int32List.fromList(displays),
  );
  ffi.ffiModel.switchToNewDisplay(
    i,
    ffi.sessionId,
    ffi.id,
    updateCursorPos: updateCursorPos,
  );
}

// Open new tab or window to show this monitor.
// For now just open new window.
//
// screenRect is used to move the new window to the specified screen and set fullscreen.
openMonitorInNewTabOrWindow(
  int i,
  String peerId,
  PeerInfo pi, {
  Rect? screenRect,
}) {
  final args = {
    'window_id': stateGlobal.windowId,
    'peer_id': peerId,
    'display': i,
    'display_count': pi.displays.length,
    'window_type': (kWindowType ?? WindowType.RemoteDesktop).index,
  };
  if (screenRect != null) {
    args['screen_rect'] = {
      'l': screenRect.left,
      't': screenRect.top,
      'r': screenRect.right,
      'b': screenRect.bottom,
    };
  }
  DesktopMultiWindow.invokeMethod(
    kMainWindowId,
    kWindowEventOpenMonitorSession,
    jsonEncode(args),
  );
}

setNewConnectWindowFrame(
  int windowId,
  String peerId,
  int preSessionCount,
  WindowType windowType,
  int? display,
  Rect? screenRect,
) async {
  if (screenRect == null) {
    // Do not restore window position to new connection if there's a pre-session.
    // https://github.com/rustdesk/rustdesk/discussions/8825
    if (preSessionCount == 0) {
      await restoreWindowPosition(
        windowType,
        windowId: windowId,
        display: display,
        peerId: peerId,
      );
    }
  } else {
    await tryMoveToScreenAndSetFullscreen(screenRect);
  }
}

tryMoveToScreenAndSetFullscreen(Rect? screenRect) async {
  if (screenRect == null) {
    return;
  }
  final wc = WindowController.fromWindowId(stateGlobal.windowId);
  final curFrame = await wc.getFrame();
  final frame = Rect.fromLTWH(
    screenRect.left + 30,
    screenRect.top + 30,
    600,
    400,
  );
  if (stateGlobal.fullscreen.isTrue &&
      curFrame.left <= frame.left &&
      curFrame.top <= frame.top &&
      curFrame.width >= frame.width &&
      curFrame.height >= frame.height) {
    return;
  }
  await wc.setFrame(frame);
  // An duration is needed to avoid the window being restored after fullscreen.
  Future.delayed(Duration(milliseconds: 300), () async {
    stateGlobal.setFullscreen(true);
  });
}

parseParamScreenRect(Map<String, dynamic> params) {
  Rect? screenRect;
  if (params['screen_rect'] != null) {
    double l = params['screen_rect']['l'];
    double t = params['screen_rect']['t'];
    double r = params['screen_rect']['r'];
    double b = params['screen_rect']['b'];
    screenRect = Rect.fromLTRB(l, t, r, b);
  }
  return screenRect;
}

get isInputSourceFlutter => stateGlobal.getInputSource() == "Input source 2";

class _CountDownButton extends StatefulWidget {
  _CountDownButton({
    Key? key,
    required this.text,
    required this.second,
    required this.onPressed,
    this.submitOnTimeout = false,
  }) : super(key: key);
  final String text;
  final VoidCallback? onPressed;
  final int second;
  final bool submitOnTimeout;

  @override
  State<_CountDownButton> createState() => _CountDownButtonState();
}

class _CountDownButtonState extends State<_CountDownButton> {
  late int _countdownSeconds = widget.second;

  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _startCountdownTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _startCountdownTimer() {
    _timer = Timer.periodic(Duration(seconds: 1), (timer) {
      if (_countdownSeconds <= 0) {
        timer.cancel();
        if (widget.submitOnTimeout) {
          widget.onPressed?.call();
        }
      } else {
        setState(() {
          _countdownSeconds--;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return dialogButton(
      '${translate(widget.text)} (${_countdownSeconds}s)',
      onPressed: widget.onPressed,
      isOutline: true,
    );
  }
}

Future<void> importConfig(String? text) async {
  text = text?.trim();
  if (text != null && text.isNotEmpty) {
    try {
      final sc = ServerConfig.decode(text);
      if (isIOS) {
        sc.relayServer = '';
      }
      if (sc.idServer.isNotEmpty) {
        final success = await setServerConfig(null, null, sc);
        showToast(
          translate(
            success
                ? 'Import server configuration successfully'
                : 'Invalid server configuration',
          ),
        );
      } else {
        showToast(translate('Invalid server configuration'));
      }
    } catch (e) {
      showToast(translate('Invalid server configuration'));
    }
  } else {
    showToast(translate('Clipboard is empty'));
  }
}

Future<bool> setServerConfig(
  List<TextEditingController>? controllers,
  List<RxString>? errMsgs,
  ServerConfig config, {
  bool Function()? isCancelled,
  VoidCallback? onApplying,
}) async {
  String? validateApiServer(String input) {
    final uri = Uri.tryParse(input);
    if (uri == null ||
        !uri.hasScheme ||
        !(uri.scheme == 'http' || uri.scheme == 'https')) {
      return 'invalid_http';
    }
    if (uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment ||
        uri.query.isNotEmpty) {
      return 'invalid server';
    }
    return null;
  }

  String removeEndSlash(String input) {
    if (input.endsWith('/')) {
      return input.substring(0, input.length - 1);
    }
    return input;
  }

  config.idServer = removeEndSlash(config.idServer.trim());
  config.relayServer = removeEndSlash(config.relayServer.trim());
  config.apiServer = removeEndSlash(config.apiServer.trim());
  config.key = config.key.trim();
  if (controllers != null) {
    controllers[0].text = config.idServer;
    controllers[1].text = config.relayServer;
    controllers[2].text = config.apiServer;
    controllers[3].text = config.key;
  }
  if (errMsgs != null) {
    for (final msg in errMsgs) {
      msg.value = '';
    }
  }
  // id
  if (config.idServer.isNotEmpty) {
    final idError = translate(
      await bind.mainTestIfValidServer(
        server: config.idServer,
        testWithProxy: true,
      ),
    );
    if (isCancelled?.call() == true) return false;
    if (errMsgs != null) {
      errMsgs[0].value = idError;
    }
    if (idError.isNotEmpty) {
      return false;
    }
  }
  // relay
  if (config.relayServer.isNotEmpty) {
    final relayError = translate(
      await bind.mainTestIfValidServer(
        server: config.relayServer,
        testWithProxy: true,
      ),
    );
    if (isCancelled?.call() == true) return false;
    if (errMsgs != null) {
      errMsgs[1].value = relayError;
    }
    if (relayError.isNotEmpty) {
      return false;
    }
  }
  // api
  if (config.apiServer.isNotEmpty) {
    final apiError = validateApiServer(config.apiServer);
    if (apiError != null) {
      if (errMsgs != null) {
        errMsgs[2].value = '${translate("API Server")}: ${translate(apiError)}';
      }
      return false;
    }
  }
  final oldApiServer = await bind.mainGetApiServer();
  if (isCancelled?.call() == true) return false;

  try {
    final changes = config.toOptions();
    final current =
        jsonDecode(await bind.mainGetOptions()) as Map<String, dynamic>;
    if (isCancelled?.call() == true) return false;
    for (final entry in changes.entries) {
      if (isOptionFixed(entry.key) &&
          (current[entry.key] ?? '') != entry.value) {
        return false;
      }
    }
    onApplying?.call();
    await bind.mainSetOptions(json: jsonEncode({...current, ...changes}));
    final saved =
        jsonDecode(await bind.mainGetOptions()) as Map<String, dynamic>;
    if (changes.entries.any(
      (entry) => (saved[entry.key] ?? '') != entry.value,
    )) {
      return false;
    }
  } catch (e) {
    debugPrint('Failed to set server configuration');
    return false;
  }
  final newApiServer = await bind.mainGetApiServer();
  if (oldApiServer.isNotEmpty &&
      oldApiServer != newApiServer &&
      gFFI.userModel.isLogin) {
    try {
      await gFFI.userModel.logOut(apiServer: oldApiServer);
    } catch (e) {
      debugPrint('Logout on api server change encountered error: $e');
    }
  }
  return true;
}

ColorFilter? svgColor(Color? color) {
  if (color == null) {
    return null;
  } else {
    return ColorFilter.mode(color, BlendMode.srcIn);
  }
}

// ignore: must_be_immutable
class ComboBox extends StatelessWidget {
  late final List<String> keys;
  late final List<String> values;
  late final String initialKey;
  late final Function(String key) onChanged;
  late final bool enabled;
  late String current;

  ComboBox({
    super.key,
    required this.keys,
    required this.values,
    required this.initialKey,
    required this.onChanged,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    var index = keys.indexOf(initialKey);
    if (index < 0) {
      index = 0;
    }
    var ref = values[index].obs;
    current = keys[index];
    final fgColor = enabled
        ? theme.colorScheme.onSurface
        : theme.colorScheme.onSurface.withValues(alpha: 0.45);
    return GlassSurface(
      layer: CamelliaGlassLayer.floating,
      borderRadius: BorderRadius.circular(CamelliaRadius.control),
      showShadow: false,
      enableBlur: false,
      margin: const EdgeInsets.only(bottom: 5),
      child: SizedBox(
        height: 42,
        child: Obx(
          () => DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              isExpanded: true,
              value: ref.value,
              elevation: 12,
              dropdownColor: theme.colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(CamelliaRadius.control),
              style: (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(
                color: fgColor,
                fontWeight: FontWeight.w400,
              ),
              icon: Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Icon(
                  Icons.expand_more_rounded,
                  size: 20,
                  color: enabled
                      ? theme.colorScheme.onSurfaceVariant
                      : theme.colorScheme.onSurfaceVariant.withValues(
                          alpha: 0.45,
                        ),
                ),
              ),
              onChanged: enabled
                  ? (String? newValue) {
                      if (newValue != null && newValue != ref.value) {
                        ref.value = newValue;
                        current = newValue;
                        onChanged(keys[values.indexOf(newValue)]);
                      }
                    }
                  : null,
              items: values.map<DropdownMenuItem<String>>((String value) {
                return DropdownMenuItem<String>(
                  value: value,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 14),
                    child: Text(
                      value,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurface,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
      ),
    );
  }
}

Color? disabledTextColor(BuildContext context, bool enabled) {
  return enabled
      ? null
      : Theme.of(context).textTheme.titleLarge?.color?.withValues(alpha: 0.6);
}

Widget loadPowered(BuildContext context) {
  if (bind.mainGetBuildinOption(key: "hide-powered-by-me") == 'Y') {
    return SizedBox.shrink();
  }
  return MouseRegion(
    cursor: SystemMouseCursors.click,
    child: GestureDetector(
      onTap: () {
        launchUrl(
          Uri.parse('https://github.com/camellia-computing/remote-client'),
        );
      },
      child: Opacity(
        opacity: 0.5,
        child: Text(
          translate("powered_by_me"),
          overflow: TextOverflow.clip,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            fontSize: 9,
            decoration: TextDecoration.underline,
          ),
        ),
      ),
    ),
  ).marginOnly(top: 6);
}

// max 300 x 60
Widget loadLogo() => Padding(
  padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
  child: ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 300, maxHeight: 60),
    child: const CamelliaBrandMark(size: 42),
  ),
);

Widget loadIcon(double size) {
  return CamelliaBrandMark(size: size, withPlate: size >= 24);
}

bool isInHomePage() => desktopType == DesktopType.main;

Widget _buildPresetPasswordWarning() {
  if (bind.mainGetBuildinOption(key: kOptionRemovePresetPasswordWarning) !=
      'N') {
    return const SizedBox.shrink();
  }
  return Builder(
    builder: (context) {
      final theme = Theme.of(context);
      final warningColor = AppVisual.tone(context, AppTone.warning);
      return AppSurface(
        margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        padding: const EdgeInsets.all(12),
        color: AppVisual.toneContainer(context, AppTone.warning),
        elevated: true,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.warning_amber_rounded, color: warningColor, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    translate("Security Alert"),
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: warningColor,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    translate("preset_password_warning"),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurface.withValues(
                        alpha: 0.82,
                      ),
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

Widget buildPresetPasswordWarningMobile() {
  if (bind.isPresetPasswordMobileOnly()) {
    return _buildPresetPasswordWarning();
  } else {
    return SizedBox.shrink();
  }
}

Widget buildPresetPasswordWarning() {
  return FutureBuilder<bool>(
    future: bind.isPresetPassword(),
    builder: (BuildContext context, AsyncSnapshot<bool> snapshot) {
      if (snapshot.hasData && snapshot.data == true) {
        return _buildPresetPasswordWarning();
      }
      return const SizedBox.shrink();
    },
  );
}

// https://github.com/leanflutter/window_manager/blob/87dd7a50b4cb47a375b9fc697f05e56eea0a2ab3/lib/src/widgets/virtual_window_frame.dart#L44
Widget buildVirtualWindowFrame(BuildContext context, Widget child) {
  boxShadow() => isMainDesktopWindow
      ? <BoxShadow>[
          if (stateGlobal.fullscreen.isFalse || stateGlobal.isMaximized.isFalse)
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.1),
              offset: Offset(
                0.0,
                stateGlobal.isFocused.isTrue
                    ? kFrameBoxShadowOffsetFocused
                    : kFrameBoxShadowOffsetUnfocused,
              ),
              blurRadius: kFrameBoxShadowBlurRadius,
            ),
        ]
      : null;
  return Obx(
    () => Container(
      decoration: BoxDecoration(
        color: isMainDesktopWindow
            ? Colors.transparent
            : Theme.of(context).colorScheme.surface,
        border: Border.all(
          color: Theme.of(context).dividerColor,
          width: stateGlobal.windowBorderWidth.value,
        ),
        borderRadius: BorderRadius.circular(
          (stateGlobal.fullscreen.isTrue || stateGlobal.isMaximized.isTrue)
              ? 0
              : kFrameBorderRadius,
        ),
        boxShadow: boxShadow(),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(
          (stateGlobal.fullscreen.isTrue || stateGlobal.isMaximized.isTrue)
              ? 0
              : kFrameClipRRectBorderRadius,
        ),
        child: child,
      ),
    ),
  );
}

get windowResizeEdgeSize =>
    isLinux && !_linuxWindowResizable ? 0.0 : kWindowResizeEdgeSize;

// `windowManager.setResizable(false)` will reset the window size to the default size on Linux and then set unresizable.
// See _linuxWindowResizable for more details.
// So we use `setResizable()` instead of `windowManager.setResizable()`.
//
// We can only call `windowManager.setResizable(false)` if we need the default size on Linux.
setResizable(bool resizable) {
  if (isLinux) {
    _linuxWindowResizable = resizable;
    stateGlobal.refreshResizeEdgeSize();
  } else {
    windowManager.setResizable(resizable);
  }
}

isOptionFixed(String key) => bind.mainIsOptionFixed(key: key);

bool isChangePermanentPasswordDisabled() =>
    bind.mainGetBuildinOption(key: kOptionDisableChangePermanentPassword) ==
    'Y';

bool isChangeIdDisabled() {
  final opt = bind.mainGetBuildinOption(key: kOptionDisableChangeId);
  if (opt.isEmpty) {
    return true;
  }
  return opt != 'N';
}

bool isUnlockPinDisabled() =>
    bind.mainGetBuildinOption(key: kOptionDisableUnlockPin) == 'Y';

bool? _isCustomClient;
bool get isCustomClient {
  _isCustomClient ??= bind.isCustomClient();
  return _isCustomClient!;
}

get defaultOptionLang => isCustomClient ? 'default' : '';
get defaultOptionTheme => isCustomClient ? 'system' : '';
get defaultOptionYes => isCustomClient ? 'Y' : '';
get defaultOptionNo => isCustomClient ? 'N' : '';
get defaultOptionWhitelist => isCustomClient ? ',' : '';
get defaultOptionAccessMode => isCustomClient ? 'custom' : '';
get defaultOptionApproveMode => isCustomClient ? 'password-click' : '';

bool whitelistNotEmpty() {
  // https://github.com/camellia-computing/remote-client/blob/main/README.md
  final v = bind.mainGetOptionSync(key: kOptionWhitelist).trim();
  if (v.isEmpty || v == defaultOptionWhitelist) return false;
  final entries = v
      .split(RegExp(r'[\s,;\n]+'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty);
  return entries.isNotEmpty;
}

// `setMovable()` is only supported on macOS.
//
// On macOS, the window can be dragged by the tab bar by default.
// We need to disable the movable feature to prevent the window from being dragged by the tabs in the tab bar.
//
// When we drag the blank tab bar (not the tab), the window will be dragged normally by adding the `onPanStart` handle.
//
// See the following code for more details:
// https://github.com/rustdesk/rustdesk/blob/ce1dac3b8613596b4d8ae981275f9335489eb935/flutter/lib/desktop/widgets/tabbar_widget.dart#L385
// https://github.com/rustdesk/rustdesk/blob/ce1dac3b8613596b4d8ae981275f9335489eb935/flutter/lib/desktop/widgets/tabbar_widget.dart#L399
//
// @platforms macos
disableWindowMovable(int? windowId) {
  if (!isMacOS) {
    return;
  }

  if (windowId == null) {
    windowManager.setMovable(false);
  } else {
    WindowController.fromWindowId(windowId).setMovable(false);
  }
}

Widget netWorkErrorWidget() {
  return Builder(
    builder: (context) {
      final glass = CamelliaGlassTokens.of(context);
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(translate("network_error_tip")),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: GlassButton(
                variant: GlassButtonVariant.primary,
                onPressed: gFFI.userModel.refreshCurrentUser,
                child: Text(translate("Retry")),
              ),
            ),
            SelectableText(
              gFFI.userModel.networkError.value,
              style: TextStyle(fontSize: 11, color: glass.statusAlert),
            ),
          ],
        ),
      );
    },
  );
}

List<ResizeEdge>? get windowManagerEnableResizeEdges => isWindows
    ? [ResizeEdge.topLeft, ResizeEdge.top, ResizeEdge.topRight]
    : null;

List<SubWindowResizeEdge>? get subWindowManagerEnableResizeEdges => isWindows
    ? [
        SubWindowResizeEdge.topLeft,
        SubWindowResizeEdge.top,
        SubWindowResizeEdge.topRight,
      ]
    : null;

void earlyAssert() {
  assert('\1' == '1');
}

// https://github.com/flutter/flutter/issues/153560#issuecomment-2497160535
// For TextField, TextFormField
extension WorkaroundFreezeLinuxMint on Widget {
  Widget workaroundFreezeLinuxMint() {
    // No need to check if is Linux Mint, because this workaround is harmless on other platforms.
    if (isLinux) {
      return ExcludeSemantics(child: this);
    } else {
      return this;
    }
  }
}

// Don't use `extension` here, the border looks weird if using `extension` in my test.
Widget workaroundWindowBorder(BuildContext context, Widget child) {
  if (!isWindows) {
    return child;
  }

  final isLight = Theme.of(context).brightness == Brightness.light;
  final borderColor = Theme.of(context).colorScheme.outlineVariant;
  final width = isLight ? 0.5 : 0.1;

  getBorderWidget(Widget child) {
    return Obx(
      () => (stateGlobal.isMaximized.isTrue || stateGlobal.fullscreen.isTrue)
          ? Offstage()
          : child,
    );
  }

  final List<Widget> borders = [
    getBorderWidget(Container(color: borderColor, height: width + 0.1)),
  ];
  if (kWindowType == WindowType.Main && !isLight) {
    borders.addAll([
      getBorderWidget(
        Align(
          alignment: Alignment.topLeft,
          child: Container(color: borderColor, width: width),
        ),
      ),
      getBorderWidget(
        Align(
          alignment: Alignment.topRight,
          child: Container(color: borderColor, width: width),
        ),
      ),
      getBorderWidget(
        Align(
          alignment: Alignment.bottomCenter,
          child: Container(color: borderColor, height: width),
        ),
      ),
    ]);
  }
  return Stack(children: [child, ...borders]);
}

void updateTextAndPreserveSelection(
  TextEditingController controller,
  String text,
) {
  // Only care about select all for now.
  final isSelected =
      controller.selection.isValid &&
      controller.selection.end > controller.selection.start;

  // Set text will make the selection invalid.
  controller.text = text;

  if (isSelected) {
    controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: controller.value.text.length,
    );
  }
}

List<String> getPrinterNames() {
  final printerNamesJson = bind.mainGetPrinterNames();
  if (printerNamesJson.isEmpty) {
    return [];
  }
  try {
    final List<dynamic> printerNamesList = jsonDecode(printerNamesJson);
    final appPrinterName = '$appName Printer';
    return printerNamesList
        .map((e) => e.toString())
        .where((name) => name != appPrinterName)
        .toList();
  } catch (e) {
    debugPrint('failed to parse printer names, err: $e');
    return [];
  }
}

String _appName = '';
String get appName {
  if (_appName.isEmpty) {
    _appName = bind.mainGetAppNameSync();
  }
  return _appName;
}

String getConnectionText(bool secure, bool direct, String streamType) {
  if (streamType == kLanVideoPlaintextStream) {
    return '${translate('LAN video plaintext')} · ${translate('Encrypted login and control')}';
  }
  String connectionText;
  if (secure && direct) {
    connectionText = translate("Direct and encrypted connection");
  } else if (secure && !direct) {
    connectionText = translate("Relayed and encrypted connection");
  } else if (!secure && direct) {
    connectionText = translate("Direct and unencrypted connection");
  } else {
    connectionText = translate("Relayed and unencrypted connection");
  }
  if (streamType == 'Relay') {
    streamType = 'TCP';
  }
  if (streamType.isEmpty) {
    return connectionText;
  } else {
    return '$connectionText ($streamType)';
  }
}

String decode_http_response(http.Response resp) {
  try {
    // https://github.com/rustdesk/rustdesk-server-pro/discussions/758
    return utf8.decode(resp.bodyBytes, allowMalformed: true);
  } catch (e) {
    debugPrint('Failed to decode response as UTF-8: $e');
    // Fallback to bodyString which handles encoding automatically
    return resp.body;
  }
}

bool peerTabShowNote(PeerTabIndex peerTabIndex) {
  return peerTabIndex == PeerTabIndex.ab || peerTabIndex == PeerTabIndex.group;
}

// TODO: We should support individual bits combinations in the future.
// But for now, just keep it simple, because the old code only supports single button.
// No users have requested multi-button support yet.
String mouseButtonsToPeer(int buttons) {
  switch (buttons) {
    case kPrimaryMouseButton:
      return 'left';
    case kSecondaryMouseButton:
      return 'right';
    case kMiddleMouseButton:
      return 'wheel';
    case kBackMouseButton:
      return 'back';
    case kForwardMouseButton:
      return 'forward';
    default:
      return '';
  }
}

/// Build an avatar widget from an avatar URL or data URI string.
/// Returns [fallback] if avatar is empty or cannot be decoded.
/// [borderRadius] defaults to [size]/2 (circle).
Widget? buildAvatarWidget({
  required String avatar,
  required double size,
  double? borderRadius,
  Widget? fallback,
}) {
  final trimmed = avatar.trim();
  if (trimmed.isEmpty) return fallback;

  ImageProvider? imageProvider;
  if (trimmed.startsWith('data:image/')) {
    final comma = trimmed.indexOf(',');
    if (comma > 0) {
      try {
        imageProvider = MemoryImage(base64Decode(trimmed.substring(comma + 1)));
      } catch (_) {}
    }
  } else if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
    imageProvider = NetworkImage(trimmed);
  }

  if (imageProvider == null) return fallback;

  final radius = borderRadius ?? size / 2;
  return ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: Image(
      image: imageProvider,
      width: size,
      height: size,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => fallback ?? const SizedBox.shrink(),
    ),
  );
}
