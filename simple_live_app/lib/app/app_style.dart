import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_live_app/app/constant.dart';

/// 影院风语义色板，统一管理浅色/深色模式下的表面层级与描边
@immutable
class CinemaColors extends ThemeExtension<CinemaColors> {
  final Color canvas;
  final Color surface;
  final Color surfaceElevated;
  final Color card;
  final Color cardHover;
  final Color border;
  final Color borderStrong;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color liveRed;
  final Color onlineGreen;
  final Color scAmber;

  const CinemaColors({
    required this.canvas,
    required this.surface,
    required this.surfaceElevated,
    required this.card,
    required this.cardHover,
    required this.border,
    required this.borderStrong,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.liveRed,
    required this.onlineGreen,
    required this.scAmber,
  });

  /// 深色流媒体影院色阶（主基调）
  static const dark = CinemaColors(
    canvas: Color(0xFF0B0D12),
    surface: Color(0xFF11151E),
    surfaceElevated: Color(0xFF161B26),
    card: Color(0xFF151A24),
    cardHover: Color(0xFF1B2230),
    border: Color(0x14FFFFFF),
    borderStrong: Color(0x26FFFFFF),
    textPrimary: Color(0xFFF1F5F9),
    textSecondary: Color(0xFF94A3B8),
    textMuted: Color(0xFF64748B),
    liveRed: Color(0xFFF43F5E),
    onlineGreen: Color(0xFF22C55E),
    scAmber: Color(0xFFF59E0B),
  );

  /// 浅色高质感卡片色阶
  static const light = CinemaColors(
    canvas: Color(0xFFF3F5F9),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFEDF1F7),
    card: Color(0xFFFFFFFF),
    cardHover: Color(0xFFF8FAFC),
    border: Color(0x140F172A),
    borderStrong: Color(0x240F172A),
    textPrimary: Color(0xFF0F172A),
    textSecondary: Color(0xFF475569),
    textMuted: Color(0xFF94A3B8),
    liveRed: Color(0xFFE11D48),
    onlineGreen: Color(0xFF16A34A),
    scAmber: Color(0xFFD97706),
  );

  @override
  CinemaColors copyWith({
    Color? canvas,
    Color? surface,
    Color? surfaceElevated,
    Color? card,
    Color? cardHover,
    Color? border,
    Color? borderStrong,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? liveRed,
    Color? onlineGreen,
    Color? scAmber,
  }) {
    return CinemaColors(
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      card: card ?? this.card,
      cardHover: cardHover ?? this.cardHover,
      border: border ?? this.border,
      borderStrong: borderStrong ?? this.borderStrong,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      liveRed: liveRed ?? this.liveRed,
      onlineGreen: onlineGreen ?? this.onlineGreen,
      scAmber: scAmber ?? this.scAmber,
    );
  }

  @override
  CinemaColors lerp(ThemeExtension<CinemaColors>? other, double t) {
    if (other is! CinemaColors) return this;
    return CinemaColors(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      card: Color.lerp(card, other.card, t)!,
      cardHover: Color.lerp(cardHover, other.cardHover, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      liveRed: Color.lerp(liveRed, other.liveRed, t)!,
      onlineGreen: Color.lerp(onlineGreen, other.onlineGreen, t)!,
      scAmber: Color.lerp(scAmber, other.scAmber, t)!,
    );
  }
}

/// 便捷读取影院色板，避免业务组件写死颜色
extension CinemaThemeContext on BuildContext {
  CinemaColors get cinema {
    final ext = Theme.of(this).extension<CinemaColors>();
    if (ext != null) return ext;
    return Theme.of(this).brightness == Brightness.dark
        ? CinemaColors.dark
        : CinemaColors.light;
  }
}

class AppColors {
  static const Color defaultAccent = Color(0xFF38BDF8);

  static ColorScheme lightColorScheme = buildLightScheme(
    ColorScheme.fromSeed(
      seedColor: defaultAccent,
      brightness: Brightness.light,
    ),
  );

  static ColorScheme darkColorScheme = buildDarkScheme(
    ColorScheme.fromSeed(
      seedColor: defaultAccent,
      brightness: Brightness.dark,
    ),
  );

  static const Color black333 = Color(0xFF333333);

  /// 将基础亮色 Scheme 对齐到统一浅色表面层级
  static ColorScheme buildLightScheme(ColorScheme base) {
    return base.copyWith(
      surface: CinemaColors.light.surface,
      surfaceContainerLowest: CinemaColors.light.surface,
      surfaceContainerLow: CinemaColors.light.canvas,
      surfaceContainer: CinemaColors.light.surfaceElevated,
      surfaceContainerHigh: const Color(0xFFE4E9F2),
      outline: CinemaColors.light.borderStrong,
      outlineVariant: CinemaColors.light.border,
      onSurface: CinemaColors.light.textPrimary,
      onSurfaceVariant: CinemaColors.light.textSecondary,
    );
  }

  /// 将基础暗色 Scheme 覆盖为深灰蓝影院表面层级（同步决定 Windows 原生标题栏底色）
  static ColorScheme buildDarkScheme(ColorScheme base) {
    return base.copyWith(
      surface: CinemaColors.dark.surface,
      surfaceContainerLowest: CinemaColors.dark.canvas,
      surfaceContainerLow: CinemaColors.dark.card,
      surfaceContainer: CinemaColors.dark.surfaceElevated,
      surfaceContainerHigh: CinemaColors.dark.cardHover,
      outline: CinemaColors.dark.borderStrong,
      outlineVariant: CinemaColors.dark.border,
      onSurface: CinemaColors.dark.textPrimary,
      onSurfaceVariant: CinemaColors.dark.textSecondary,
    );
  }

  /// 各直播平台标识点色，用于顶栏胶囊和卡片角标
  static Color siteAccentColor(String siteId) {
    switch (siteId) {
      case Constant.kBiliBili:
        return const Color(0xFFFB7299);
      case Constant.kDouyu:
        return const Color(0xFFFF6B00);
      case Constant.kHuya:
        return const Color(0xFFFFA914);
      case Constant.kDouyin:
        return const Color(0xFFFE2C55);
      case Constant.kTwitch:
        return const Color(0xFF9146FF);
      default:
        return defaultAccent;
    }
  }
}

class AppStyle {
  /// 构建浅色主题
  static ThemeData light({String? fontFamily, ColorScheme? colorScheme}) {
    final scheme = AppColors.buildLightScheme(
      colorScheme ?? AppColors.lightColorScheme,
    );
    return _buildTheme(
      scheme: scheme,
      cinema: CinemaColors.light,
      fontFamily: fontFamily,
      isDark: false,
    );
  }

  /// 构建深色影院主题
  static ThemeData darkTheme({String? fontFamily, ColorScheme? colorScheme}) {
    final scheme = AppColors.buildDarkScheme(
      colorScheme ?? AppColors.darkColorScheme,
    );
    return _buildTheme(
      scheme: scheme,
      cinema: CinemaColors.dark,
      fontFamily: fontFamily,
      isDark: true,
    );
  }

  /// 统一构建 Material 3 主题，确保浅/深两套组件样式对称一致
  static ThemeData _buildTheme({
    required ColorScheme scheme,
    required CinemaColors cinema,
    required String? fontFamily,
    required bool isDark,
  }) {
    final baseTheme = ThemeData(
      useMaterial3: true,
      brightness: isDark ? Brightness.dark : Brightness.light,
      colorScheme: scheme,
      fontFamily: fontFamily,
      visualDensity: VisualDensity.standard,
      scaffoldBackgroundColor: cinema.canvas,
      cardColor: cinema.card,
      canvasColor: cinema.surface,
      dividerColor: cinema.border,
      extensions: [cinema],
    );

    final textTheme = baseTheme.textTheme.apply(
      fontFamily: fontFamily,
      bodyColor: cinema.textPrimary,
      displayColor: cinema.textPrimary,
    );

    return baseTheme.copyWith(
      textTheme: textTheme,
      primaryTextTheme: textTheme,
      appBarTheme: AppBarTheme(
        // AppBar 与 Windows 原生标题栏共用 surface 色，避免滚动变色割裂
        backgroundColor: cinema.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: cinema.textPrimary,
        ),
        foregroundColor: cinema.textPrimary,
        iconTheme: IconThemeData(color: cinema.textSecondary, size: 20),
        systemOverlayStyle:
            (isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
                .copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: Colors.transparent,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: cinema.border,
        thickness: 1,
        space: 1,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cinema.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: radius16,
          side: BorderSide(color: cinema.border),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: cinema.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: cinema.surfaceElevated,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: radius12,
          side: BorderSide(color: cinema.borderStrong),
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: cinema.textSecondary,
        textColor: cinema.textPrimary,
        shape: RoundedRectangleBorder(borderRadius: radius12),
      ),
      tabBarTheme: TabBarThemeData(
        dividerColor: Colors.transparent,
        labelColor: cinema.textPrimary,
        unselectedLabelColor: cinema.textSecondary,
        indicatorColor: scheme.primary,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: cinema.surfaceElevated,
        hintStyle: TextStyle(color: cinema.textMuted, fontSize: 13),
        border: OutlineInputBorder(
          borderRadius: radius24,
          borderSide: BorderSide(color: cinema.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: radius24,
          borderSide: BorderSide(color: cinema.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: radius24,
          borderSide: BorderSide(color: scheme.primary.withValues(alpha: 0.7)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: cinema.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: scheme.primary.withValues(alpha: 0.16),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: cinema.surface,
        indicatorColor: scheme.primary.withValues(alpha: 0.16),
      ),
    );
  }

  /// 等宽数字样式，用于人气、观看时长与倒计时对齐
  static const List<FontFeature> tabularNums = [FontFeature.tabularFigures()];

  static const vGap4 = SizedBox(height: 4);
  static const vGap8 = SizedBox(height: 8);
  static const vGap12 = SizedBox(height: 12);
  static const vGap16 = SizedBox(height: 16);
  static const vGap24 = SizedBox(height: 24);
  static const vGap32 = SizedBox(height: 32);
  static const vGap48 = SizedBox(height: 48);

  static const hGap4 = SizedBox(width: 4);
  static const hGap8 = SizedBox(width: 8);
  static const hGap12 = SizedBox(width: 12);
  static const hGap16 = SizedBox(width: 16);
  static const hGap24 = SizedBox(width: 24);
  static const hGap32 = SizedBox(width: 32);
  static const hGap48 = SizedBox(width: 48);

  static const edgeInsetsH4 = EdgeInsets.symmetric(horizontal: 4);
  static const edgeInsetsH8 = EdgeInsets.symmetric(horizontal: 8);
  static const edgeInsetsH12 = EdgeInsets.symmetric(horizontal: 12);
  static const edgeInsetsH16 = EdgeInsets.symmetric(horizontal: 16);
  static const edgeInsetsH20 = EdgeInsets.symmetric(horizontal: 20);
  static const edgeInsetsH24 = EdgeInsets.symmetric(horizontal: 24);

  static const edgeInsetsV4 = EdgeInsets.symmetric(vertical: 4);
  static const edgeInsetsV8 = EdgeInsets.symmetric(vertical: 8);
  static const edgeInsetsV12 = EdgeInsets.symmetric(vertical: 12);
  static const edgeInsetsV24 = EdgeInsets.symmetric(vertical: 24);

  static const edgeInsetsA4 = EdgeInsets.all(4);
  static const edgeInsetsA8 = EdgeInsets.all(8);
  static const edgeInsetsA12 = EdgeInsets.all(12);
  static const edgeInsetsA16 = EdgeInsets.all(16);
  static const edgeInsetsA20 = EdgeInsets.all(20);
  static const edgeInsetsA24 = EdgeInsets.all(24);

  static const edgeInsetsR4 = EdgeInsets.only(right: 4);
  static const edgeInsetsR8 = EdgeInsets.only(right: 8);
  static const edgeInsetsR12 = EdgeInsets.only(right: 12);
  static const edgeInsetsR16 = EdgeInsets.only(right: 16);
  static const edgeInsetsR20 = EdgeInsets.only(right: 20);
  static const edgeInsetsR24 = EdgeInsets.only(right: 24);

  static const edgeInsetsL4 = EdgeInsets.only(left: 4);
  static const edgeInsetsL8 = EdgeInsets.only(left: 8);
  static const edgeInsetsL12 = EdgeInsets.only(left: 12);
  static const edgeInsetsL16 = EdgeInsets.only(left: 16);
  static const edgeInsetsL20 = EdgeInsets.only(left: 20);
  static const edgeInsetsL24 = EdgeInsets.only(left: 24);

  static const edgeInsetsT4 = EdgeInsets.only(top: 4);
  static const edgeInsetsT8 = EdgeInsets.only(top: 8);
  static const edgeInsetsT12 = EdgeInsets.only(top: 12);
  static const edgeInsetsT24 = EdgeInsets.only(top: 24);

  static const edgeInsetsB4 = EdgeInsets.only(bottom: 4);
  static const edgeInsetsB8 = EdgeInsets.only(bottom: 8);
  static const edgeInsetsB12 = EdgeInsets.only(bottom: 12);
  static const edgeInsetsB24 = EdgeInsets.only(bottom: 24);

  static BorderRadius radius4 = BorderRadius.circular(4);
  static BorderRadius radius6 = BorderRadius.circular(6);
  static BorderRadius radius8 = BorderRadius.circular(8);
  static BorderRadius radius12 = BorderRadius.circular(12);
  static BorderRadius radius16 = BorderRadius.circular(16);
  static BorderRadius radius24 = BorderRadius.circular(24);
  static BorderRadius radius32 = BorderRadius.circular(32);
  static BorderRadius radius48 = BorderRadius.circular(48);

  /// 顶部状态栏的高度
  static double get statusBarHeight => MediaQuery.of(Get.context!).padding.top;

  /// 底部导航条的高度
  static double get bottomBarHeight =>
      MediaQuery.of(Get.context!).padding.bottom;

  /// 统一 1px 细分割线
  static Divider get divider => Divider(
        height: 1,
        thickness: 1,
        indent: 16,
        endIndent: 16,
        color: Get.isDarkMode
            ? CinemaColors.dark.border
            : CinemaColors.light.border,
      );
}
