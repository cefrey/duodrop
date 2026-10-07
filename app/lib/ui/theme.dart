import 'package:flutter/material.dart';

/// Neon yeşili ağırlıklı tema. Kendi parçaların hep neon yeşil, rakibinki neon magenta.
class AppColors {
  static const bg = Color(0xFF040806);
  static const surface = Color(0xFF0C1511);
  static const surfaceHi = Color(0xFF14231C);
  static const boardBg = Color(0xFF060C09);
  static const grid = Color(0xFF15281E);
  static const text = Color(0xFFE8FFF0);
  static const textDim = Color(0xFF86AD97);
  static const neon = Color(0xFF39FF14);
  static const diamond = Color(0xFF5BE7FF);
  static const gold = Color(0xFFFFC94A);

  /// Delici tek kare: parlak krom (turuncu rakiple karışmasın)
  static const drill = Color(0xFFE4F1F6);

  /// Sen ve rakip
  static const me = neon;
  static const opponent = Color(0xFFFF7A1A); // neon turuncu

  /// Oyun dışı kullanım için [ben, rakip]
  static const players = [me, opponent];

  /// Bir oyuncunun rengi, bakan oyuncuya ([you]) göre
  static Color player(int owner, int you) => owner == you ? me : opponent;

  /// Tahta hücresinin rengi: büyük harf = oyuncu 0, küçük = oyuncu 1.
  /// Parça türüne göre tonu biraz değişir (aynı oyuncunun parçaları ayırt edilebilsin).
  static Color cell(String mark, int you) {
    final owner = mark == mark.toUpperCase() ? 0 : 1;
    const shade = {'I': 0.0, 'O': 0.08, 'T': -0.08, 'S': 0.04, 'Z': -0.04, 'J': 0.11, 'L': -0.11, 'X': 0.15};
    final base = HSLColor.fromColor(player(owner, you));
    final d = shade[mark.toUpperCase()] ?? 0;
    return base.withLightness((base.lightness + d).clamp(0.3, 0.75)).toColor();
  }
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.neon,
    brightness: Brightness.dark,
    surface: AppColors.surface,
  ).copyWith(primary: AppColors.neon, onPrimary: Colors.black, secondary: AppColors.neon);
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.bg,
    useMaterial3: true,
    fontFamily: 'Roboto',
    cardTheme: CardThemeData(
      color: AppColors.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: AppColors.neon.withValues(alpha: 0.12)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        backgroundColor: AppColors.neon,
        foregroundColor: Colors.black,
        shadowColor: AppColors.neon,
        elevation: 8,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        foregroundColor: AppColors.neon,
        side: const BorderSide(color: AppColors.neon, width: 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: AppColors.surface,
      indicatorColor: AppColors.neon.withValues(alpha: 0.18),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(color: s.contains(WidgetState.selected) ? AppColors.neon : AppColors.textDim),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: s.contains(WidgetState.selected) ? AppColors.neon : AppColors.textDim,
        ),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        selectedBackgroundColor: AppColors.neon.withValues(alpha: 0.18),
        selectedForegroundColor: AppColors.neon,
        side: BorderSide(color: AppColors.neon.withValues(alpha: 0.4)),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.black : null),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? AppColors.neon : null),
    ),
  );
}
