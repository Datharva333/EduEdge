import 'package:flutter/material.dart';

import '../../services/local_storage_service.dart';

/// The handful of colors every screen draws with. Each theme is just one
/// of these; [AppTheme.build] turns it into a full Flutter theme.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  final Brightness brightness;
  final Color background;
  final Color surface;
  final Color border;
  final Color borderSubtle;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color primary;
  final Color onPrimary;

  const AppColors({
    required this.brightness,
    required this.background,
    required this.surface,
    required this.border,
    required this.borderSubtle,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.primary,
    required this.onPrimary,
  });

  /// The active theme's colors. Use inside build() methods.
  static AppColors of(BuildContext context) =>
      Theme.of(context).extension<AppColors>()!;

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(AppColors? other, double t) => t < 0.5 ? this : other ?? this;
}

/// A theme the student can pick: its saved key, its name in the picker,
/// and its colors.
class AppThemeOption {
  final String key;
  final String name;
  final AppColors colors;

  const AppThemeOption(this.key, this.name, this.colors);
}

class AppTheme {
  static const light = AppColors(
    brightness: Brightness.light,
    background: Color(0xFFF9F9F7),
    surface: Color(0xFFFFFFFF),
    border: Color(0xFFE5E5E0),
    borderSubtle: Color(0xFFF2F2EF),
    textPrimary: Color(0xFF1A1A1A),
    textSecondary: Color(0xFF636366),
    textMuted: Color(0xFF8E8E93),
    primary: Color(0xFF1A1A1A),
    onPrimary: Color(0xFFFFFFFF),
  );

  static const dark = AppColors(
    brightness: Brightness.dark,
    background: Color(0xFF121212),
    surface: Color(0xFF1E1E1E),
    border: Color(0xFF333333),
    borderSubtle: Color(0xFF2A2A2A),
    textPrimary: Color(0xFFEDEDED),
    textSecondary: Color(0xFFB4B4B8),
    textMuted: Color(0xFF8A8A8F),
    primary: Color(0xFFEDEDED),
    onPrimary: Color(0xFF121212),
  );

  // Solarized by Ethan Schoonover (MIT licence).
  static const solarizedLight = AppColors(
    brightness: Brightness.light,
    background: Color(0xFFFDF6E3), // base3
    surface: Color(0xFFEEE8D5), // base2
    border: Color(0xFFD9D2BC),
    borderSubtle: Color(0xFFE6DFC8),
    textPrimary: Color(0xFF073642), // base02
    textSecondary: Color(0xFF586E75), // base01
    textMuted: Color(0xFF839496), // base0
    primary: Color(0xFF268BD2), // blue
    onPrimary: Color(0xFFFDF6E3),
  );

  static const solarizedDark = AppColors(
    brightness: Brightness.dark,
    background: Color(0xFF002B36), // base03
    surface: Color(0xFF073642), // base02
    border: Color(0xFF0F4A59),
    borderSubtle: Color(0xFF0A3F4C),
    textPrimary: Color(0xFFEEE8D5), // base2
    textSecondary: Color(0xFF93A1A1), // base1
    textMuted: Color(0xFF839496), // base0
    primary: Color(0xFF268BD2), // blue
    onPrimary: Color(0xFFFDF6E3),
  );

  // Catppuccin (MIT licence).
  static const catppuccinLatte = AppColors(
    brightness: Brightness.light,
    background: Color(0xFFEFF1F5), // base
    surface: Color(0xFFE6E9EF), // mantle
    border: Color(0xFFCCD0DA), // surface0
    borderSubtle: Color(0xFFDCE0E8), // crust
    textPrimary: Color(0xFF4C4F69), // text
    textSecondary: Color(0xFF5C5F77), // subtext1
    textMuted: Color(0xFF8C8FA1), // overlay1
    primary: Color(0xFF8839EF), // mauve
    onPrimary: Color(0xFFEFF1F5),
  );

  static const catppuccinMocha = AppColors(
    brightness: Brightness.dark,
    background: Color(0xFF181825), // mantle
    surface: Color(0xFF1E1E2E), // base
    border: Color(0xFF45475A), // surface1
    borderSubtle: Color(0xFF313244), // surface0
    textPrimary: Color(0xFFCDD6F4), // text
    textSecondary: Color(0xFFBAC2DE), // subtext1
    textMuted: Color(0xFF7F849C), // overlay1
    primary: Color(0xFFCBA6F7), // mauve
    onPrimary: Color(0xFF1E1E2E),
  );

  /// Everything shown in the picker. 'system' uses [light] or [dark]
  /// depending on the phone's own dark-mode setting.
  static const options = [
    AppThemeOption('system', 'Follow phone', light),
    AppThemeOption('light', 'Light', light),
    AppThemeOption('dark', 'Dark', dark),
    AppThemeOption('solarized_light', 'Solarized Light', solarizedLight),
    AppThemeOption('solarized_dark', 'Solarized Dark', solarizedDark),
    AppThemeOption('latte', 'Catppuccin Latte', catppuccinLatte),
    AppThemeOption('mocha', 'Catppuccin Mocha', catppuccinMocha),
  ];

  static ThemeData build(AppColors c) {
    final scheme =
        ColorScheme(
          brightness: c.brightness,
          primary: c.primary,
          onPrimary: c.onPrimary,
          secondary: c.textSecondary,
          onSecondary: c.surface,
          error: const Color(0xFFD32F2F),
          onError: Colors.white,
          surface: c.surface,
          onSurface: c.textPrimary,
        ).copyWith(
          outline: c.border,
          outlineVariant: c.borderSubtle,
          primaryContainer: Color.alphaBlend(
            c.primary.withValues(alpha: 0.14),
            c.surface,
          ),
          onPrimaryContainer: c.textPrimary,
          surfaceContainerHighest: c.borderSubtle,
          surfaceContainerHigh: c.borderSubtle,
          surfaceContainer: c.surface,
          surfaceContainerLow: c.surface,
          onSurfaceVariant: c.textSecondary,
        );

    return ThemeData(
      useMaterial3: true,
      brightness: c.brightness,
      scaffoldBackgroundColor: c.background,
      colorScheme: scheme,
      extensions: [c],
      textTheme: TextTheme(
        displaySmall: TextStyle(
          fontSize: 28,
          fontWeight: FontWeight.w400,
          color: c.textPrimary,
          letterSpacing: -0.5,
        ),
        headlineMedium: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w400,
          color: c.textPrimary,
          letterSpacing: -0.3,
        ),
        headlineSmall: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w500,
          color: c.textPrimary,
        ),
        titleLarge: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w500,
          color: c.textPrimary,
        ),
        titleMedium: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: c.textPrimary,
        ),
        titleSmall: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: c.textSecondary,
        ),
        bodyLarge: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w400,
          color: c.textPrimary,
          height: 1.6,
        ),
        bodyMedium: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w400,
          color: c.textPrimary,
          height: 1.5,
        ),
        bodySmall: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w400,
          color: c.textMuted,
        ),
        labelLarge: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: c.textPrimary,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: c.border),
        ),
      ),
      appBarTheme: AppBarTheme(
        elevation: 0,
        backgroundColor: c.surface,
        foregroundColor: c.textPrimary,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w500,
          color: c.textPrimary,
        ),
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        shape: Border(bottom: BorderSide(color: c.border)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: c.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: c.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: c.primary, width: 1.5),
        ),
        hintStyle: TextStyle(fontSize: 13, color: c.textMuted),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: c.primary,
          foregroundColor: c.onPrimary,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          textStyle: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.textPrimary,
          side: BorderSide(color: c.border),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          textStyle: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      dividerTheme: DividerThemeData(color: c.border, thickness: 1, space: 0),
    );
  }
}

/// Holds the student's theme choice and saves it on the phone.
class ThemeController extends ChangeNotifier {
  String _key = 'system';

  String get key => _key;

  Future<void> load() async {
    final saved = await LocalStorageService.getThemeKey();

    if (saved != null && AppTheme.options.any((o) => o.key == saved)) {
      _key = saved;
      notifyListeners();
    }
  }

  Future<void> select(String key) async {
    _key = key;
    notifyListeners();
    await LocalStorageService.setThemeKey(key);
  }

  ThemeMode get mode => _key == 'system' ? ThemeMode.system : ThemeMode.light;

  /// With [mode] light, MaterialApp always uses this one.
  ThemeData get theme => AppTheme.build(
    AppTheme.options.firstWhere((o) => o.key == _key).colors,
  );

  ThemeData get darkTheme => AppTheme.build(AppTheme.dark);
}
