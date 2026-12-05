import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Paleta corporativa do Jornada 5x2: azul-marinho profundo, azul royal vivo,
/// verde-água para folgas e um toque de dourado para detalhes de destaque.
class AppColors {
  AppColors._();

  static const navy900 = Color(0xFF081426);
  static const navy800 = Color(0xFF0E2447);
  static const navy700 = Color(0xFF16346A);

  static const blue600 = Color(0xFF2358E6);
  static const blue500 = Color(0xFF3C73F2);
  static const blue100 = Color(0xFFD9E5FF);
  static const blue50 = Color(0xFFEDF3FF);

  static const teal600 = Color(0xFF0C9A88);
  static const teal100 = Color(0xFFCDEFE9);
  static const teal50 = Color(0xFFE6F7F4);

  static const gold600 = Color(0xFF9A6A0F);
  static const gold500 = Color(0xFFD6A13A);
  static const gold100 = Color(0xFFF6E7C3);
  static const gold50 = Color(0xFFFCF5E4);

  static const rose600 = Color(0xFFC93C3C);
  static const rose100 = Color(0xFFF6CFCF);
  static const rose50 = Color(0xFFFDEDED);

  static const ink = Color(0xFF0B1B34);
  static const body = Color(0xFF3A4A66);
  static const muted = Color(0xFF6F7E97);
  static const faint = Color(0xFFA3AEC2);

  static const line = Color(0xFFE3E9F3);
  static const lineStrong = Color(0xFFD5DDEC);
  static const field = Color(0xFFF7F9FD);
  static const canvas = Color(0xFFF2F5FB);
  static const surface = Colors.white;
}

/// Sombras leves, em camadas, para dar profundidade sem peso visual.
class AppShadows {
  AppShadows._();

  static const List<BoxShadow> soft = [
    BoxShadow(color: Color(0x0D081426), blurRadius: 3, offset: Offset(0, 1)),
    BoxShadow(color: Color(0x14081426), blurRadius: 28, offset: Offset(0, 12)),
  ];

  static const List<BoxShadow> lifted = [
    BoxShadow(color: Color(0x1F081426), blurRadius: 4, offset: Offset(0, 2)),
    BoxShadow(color: Color(0x3D16346A), blurRadius: 30, offset: Offset(0, 16)),
  ];

  static const List<BoxShadow> nav = [
    BoxShadow(color: Color(0x14081426), blurRadius: 24, offset: Offset(0, -6)),
  ];
}

class AppTheme {
  AppTheme._();

  static OutlineInputBorder _outline(Color color, {double width = 1}) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: color, width: width),
      );

  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(seedColor: AppColors.blue600).copyWith(
      primary: AppColors.blue600,
      onPrimary: Colors.white,
      secondary: AppColors.teal600,
      tertiary: AppColors.gold500,
      surface: AppColors.surface,
      onSurface: AppColors.ink,
      error: AppColors.rose600,
      outline: AppColors.line,
    );
    final base = ThemeData(useMaterial3: true, colorScheme: scheme);
    final text = base.textTheme.apply(
      bodyColor: AppColors.body,
      displayColor: AppColors.ink,
    );

    return base.copyWith(
      scaffoldBackgroundColor: AppColors.canvas,
      textTheme: text,
      dividerTheme: const DividerThemeData(
        color: AppColors.line,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.canvas,
        foregroundColor: AppColors.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.dark,
          statusBarBrightness: Brightness.light,
        ),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        margin: const EdgeInsets.only(bottom: 14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: AppColors.line),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.white,
        modalBackgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: Color(0xFFC9D2E1),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.navy800,
        elevation: 6,
        insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        contentTextStyle: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w600,
          fontSize: 13.5,
          height: 1.35,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.field,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        labelStyle: const TextStyle(
          color: AppColors.muted,
          fontWeight: FontWeight.w500,
        ),
        floatingLabelStyle: const TextStyle(
          color: AppColors.blue600,
          fontWeight: FontWeight.w700,
        ),
        hintStyle: const TextStyle(color: AppColors.faint),
        border: _outline(AppColors.line),
        enabledBorder: _outline(AppColors.line),
        focusedBorder: _outline(AppColors.blue600, width: 1.6),
        errorBorder: _outline(AppColors.rose600),
        focusedErrorBorder: _outline(AppColors.rose600, width: 1.6),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.blue600,
          foregroundColor: Colors.white,
          disabledBackgroundColor: const Color(0xFFE3E8F2),
          disabledForegroundColor: AppColors.faint,
          minimumSize: const Size(0, 50),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 14,
            letterSpacing: 0.2,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.navy800,
          backgroundColor: Colors.white,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          side: const BorderSide(color: AppColors.lineStrong),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 13.5,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.blue600,
          textStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 13,
          ),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        indicatorColor: AppColors.blue50,
        elevation: 0,
        height: 72,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontSize: 12,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w800
                : FontWeight.w500,
            color: states.contains(WidgetState.selected)
                ? AppColors.blue600
                : AppColors.muted,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: 24,
            color: states.contains(WidgetState.selected)
                ? AppColors.blue600
                : AppColors.muted,
          ),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.line),
        ),
        textStyle: const TextStyle(
          color: AppColors.ink,
          fontWeight: FontWeight.w600,
          fontSize: 14,
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? Colors.white
              : AppColors.faint,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AppColors.blue600
              : const Color(0xFFE3E8F2),
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? AppColors.navy800
                : Colors.white,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? Colors.white
                : AppColors.body,
          ),
          side: const WidgetStatePropertyAll(
            BorderSide(color: AppColors.lineStrong),
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          textStyle: const WidgetStatePropertyAll(
            TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: Colors.white,
        selectedColor: AppColors.blue50,
        checkmarkColor: AppColors.blue600,
        side: const BorderSide(color: AppColors.lineStrong),
        labelStyle: const TextStyle(
          color: AppColors.body,
          fontWeight: FontWeight.w600,
          fontSize: 13,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}
