import 'package:flutter/material.dart';

import '../core/i18n.dart';

/// Design tokens. Dark, high-contrast, one calm accent: built for low
/// vision users (and their sighted helpers) more than for looks.
class AppColors {
  static const bg = Color(0xFF0B0B0D);
  static const panel = Color(0xFF141417);
  static const field = Color(0xFF1F1F23);
  static const hairline = Color(0xFF1F1F23);
  static const border = Color(0xFF3A3A40);
  static const text = Color(0xFFF4F4F5);
  static const textSoft = Color(0xFFC4C4CA);
  static const muted = Color(0xFFA1A1AA);
  static const dim = Color(0xFF8E8E96);
  static const accent = Color(0xFF6FA8B0);
  static const accentInk = Color(0xFF0E1A26);
  static const accentSoft = Color(0xFF1C2B3D);
  static const accentDeep = Color(0xFF152230);
  static const link = Color(0xFF9CC7CC);
  static const danger = Color(0xFFE5675A);
  static const dangerInk = Color(0xFF240A06);
  static const dangerSoft = Color(0xFF3A1A16);
  static const warn = Color(0xFFE8B04A);
  static const viewfinder = Color(0xFF262626);
}

class AppRadii {
  static const chip = 4.0;
  static const button = 5.0;
  static const card = 6.0;
  static const fab = 8.0;
}

/// Font family for the active language. Urdu uses Nastaliq, the script
/// style Urdu readers expect; Latin text uses Figtree.
String get appFont => L10n.isUrdu ? 'NotoNastaliqUrdu' : 'Figtree';

/// Nastaliq needs much more line height than Latin type.
double get lineHeight => L10n.isUrdu ? 1.85 : 1.25;

TextStyle appText(double size, {FontWeight weight = FontWeight.w500, Color color = AppColors.text, double? height}) =>
    TextStyle(
      fontFamily: appFont,
      fontFamilyFallback: const ['Figtree', 'NotoNastaliqUrdu'],
      fontSize: L10n.isUrdu ? size * 0.92 : size,
      fontWeight: weight,
      color: color,
      height: height ?? lineHeight,
      letterSpacing: L10n.isUrdu || size < 24 ? 0 : -0.4,
    );

ThemeData buildTheme() {
  final base = ThemeData.dark(useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: AppColors.bg,
    colorScheme: base.colorScheme.copyWith(
      primary: AppColors.accent,
      onPrimary: AppColors.accentInk,
      secondary: AppColors.link,
      surface: AppColors.panel,
      onSurface: AppColors.text,
      error: AppColors.danger,
    ),
    textTheme: base.textTheme.apply(fontFamily: 'Figtree', bodyColor: AppColors.text, displayColor: AppColors.text),
    sliderTheme: const SliderThemeData(
      activeTrackColor: AppColors.accent,
      inactiveTrackColor: AppColors.border,
      thumbColor: AppColors.accent,
      overlayColor: Color(0x336FA8B0),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? AppColors.accentInk : AppColors.muted),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? AppColors.accent : AppColors.border),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
  );
}

/// Flat, square-ish button in the app's style.
class AppButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool primary;
  final bool danger;
  final double height;
  final String? semanticsLabel;

  const AppButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.primary = true,
    this.danger = false,
    this.height = 52,
    this.semanticsLabel,
  });

  @override
  Widget build(BuildContext context) {
    final fill = danger ? AppColors.danger : AppColors.accent;
    final ink = danger ? AppColors.dangerInk : AppColors.accentInk;
    final style = primary
        ? TextButton.styleFrom(
            backgroundColor: fill,
            foregroundColor: ink,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.button)),
            padding: const EdgeInsets.symmetric(horizontal: 14),
          )
        : TextButton.styleFrom(
            backgroundColor: Colors.transparent,
            foregroundColor: AppColors.text,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadii.button),
              side: const BorderSide(color: AppColors.border),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14),
          );
    return Semantics(
      button: true,
      label: semanticsLabel ?? label,
      excludeSemantics: true,
      child: SizedBox(
        height: height,
        child: TextButton(
          style: style,
          onPressed: onPressed,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 20, color: primary ? ink : AppColors.text),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: appText(15, weight: FontWeight.w800, color: primary ? ink : AppColors.text, height: 1.15),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The app mark: a teal square with an eye.
class AppMark extends StatelessWidget {
  final double size;
  const AppMark({super.key, this.size = 32});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(size * 0.18)),
          child: Icon(Icons.visibility_outlined, size: size * 0.62, color: AppColors.accentInk),
        ),
      );
}
