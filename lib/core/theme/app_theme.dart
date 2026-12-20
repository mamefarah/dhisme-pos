import 'package:flutter/material.dart';

class AppTheme {
  static const navy = Color(0xFF0B1F3A);
  static const orange = Color(0xFFF58220);
  static const bg = Color(0xFFF5F6FA);

  static ThemeData light() {
    final colorScheme = ColorScheme.fromSeed(seedColor: navy, primary: navy, secondary: orange);
    return ThemeData(
      colorScheme: colorScheme,
      scaffoldBackgroundColor: bg,
      useMaterial3: true,
      extensions: const [AppColors.light],
      appBarTheme: const AppBarTheme(centerTitle: false, backgroundColor: navy, foregroundColor: Colors.white),
      cardTheme: CardThemeData(
        elevation: 0,
        color: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
      ),
    );
  }
}

@immutable
class TonePalette {
  const TonePalette({
    required this.main,
    required this.onMain,
    required this.container,
    required this.onContainer,
  });

  final Color main;
  final Color onMain;
  final Color container;
  final Color onContainer;

  static TonePalette lerp(TonePalette a, TonePalette b, double t) => TonePalette(
        main: Color.lerp(a.main, b.main, t)!,
        onMain: Color.lerp(a.onMain, b.onMain, t)!,
        container: Color.lerp(a.container, b.container, t)!,
        onContainer: Color.lerp(a.onContainer, b.onContainer, t)!,
      );
}

/// Warm amber highlight plus status tones. Amber is a fill/accent colour used
/// on navy (and with navy text on top); the four status `main` colours are at
/// least 4.5:1 against white and [AppTheme.bg]. Every `onMain` against its
/// `main` and every `onContainer` against its `container` is also 4.5:1
/// (checked in tests), so status text stays readable outdoors.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.amber,
    required this.success,
    required this.warning,
    required this.danger,
    required this.info,
  });

  final TonePalette amber;
  final TonePalette success;
  final TonePalette warning;
  final TonePalette danger;
  final TonePalette info;

  static const light = AppColors(
    amber: TonePalette(
      main: Color(0xFFFFB020),
      onMain: AppTheme.navy,
      container: Color(0xFFFFF1CF),
      onContainer: Color(0xFF5C3B00),
    ),
    success: TonePalette(
      main: Color(0xFF1B7A3E),
      onMain: Colors.white,
      container: Color(0xFFE4F5EA),
      onContainer: Color(0xFF0F5132),
    ),
    warning: TonePalette(
      main: Color(0xFF8A5A00),
      onMain: Colors.white,
      container: Color(0xFFFFF0D0),
      onContainer: Color(0xFF5E3C00),
    ),
    danger: TonePalette(
      main: Color(0xFFB3261E),
      onMain: Colors.white,
      container: Color(0xFFFBE3E0),
      onContainer: Color(0xFF7F1D18),
    ),
    info: TonePalette(
      main: Color(0xFF0B5CAD),
      onMain: Colors.white,
      container: Color(0xFFE2EEFA),
      onContainer: Color(0xFF0A3F77),
    ),
  );

  @override
  AppColors copyWith({
    TonePalette? amber,
    TonePalette? success,
    TonePalette? warning,
    TonePalette? danger,
    TonePalette? info,
  }) =>
      AppColors(
        amber: amber ?? this.amber,
        success: success ?? this.success,
        warning: warning ?? this.warning,
        danger: danger ?? this.danger,
        info: info ?? this.info,
      );

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    return AppColors(
      amber: TonePalette.lerp(amber, other.amber, t),
      success: TonePalette.lerp(success, other.success, t),
      warning: TonePalette.lerp(warning, other.warning, t),
      danger: TonePalette.lerp(danger, other.danger, t),
      info: TonePalette.lerp(info, other.info, t),
    );
  }
}

extension AppColorsX on BuildContext {
  AppColors get appColors => Theme.of(this).extension<AppColors>() ?? AppColors.light;
}
