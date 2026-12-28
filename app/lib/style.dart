import 'package:material_ui/material_ui.dart';

const applicationsColor = Color(0xffff4d8d), grantsColor = Color(0xff4c8fe8);

/// The app's colours, picked separately for light and dark.
class Look {
  const Look._({required this.page, required this.ink, required this.soft, required this.rule, required this.bar, required this.point, required this.band});
  final Color page, ink, soft, rule, bar, point, band;

  static const light = Look._(
    page: Color(0xffffffff),
    ink: Color(0xff0b1f4b),
    soft: Color(0xff4d5b7c),
    rule: Color(0xffd5dcec),
    bar: Color(0xff2a62c9),
    point: Color(0xffe0115f),
    band: Color(0xff0b1f4b),
  );
  static const dark = Look._(
    page: Color(0xff070f26),
    ink: Color(0xffeef2fc),
    soft: Color(0xffa9b6d6),
    rule: Color(0xff24335c),
    bar: Color(0xff4c8fe8),
    point: Color(0xffff4d8d),
    band: Color(0xff0a1733),
  );
  static Look of(BuildContext context) => Theme.brightnessOf(context) == Brightness.dark ? dark : light;

  ChartInk get onPage => ChartInk(text: ink, soft: soft, rule: rule, surface: page);
  ChartInk get onBand => ChartInk(text: Colors.white, soft: const Color(0xffb4c3e6), rule: const Color(0xff2a3f75), surface: band);
}

class ChartInk {
  const ChartInk({required this.text, required this.soft, required this.rule, required this.surface});
  final Color text, soft, rule, surface;
}

ThemeData theme(Brightness brightness) {
  final look = brightness == Brightness.dark ? Look.dark : Look.light;
  final base = ThemeData(
    brightness: brightness,
    fontFamily: 'RedHatText',
    colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff2a62c9), brightness: brightness, surface: look.page, onSurface: look.ink, primary: look.bar),
    scaffoldBackgroundColor: look.page,
    dividerColor: look.rule,
  );
  TextStyle display(double size) => TextStyle(fontFamily: 'RedHatDisplay', fontWeight: FontWeight.w700, fontSize: size, height: 1.12, color: look.ink);
  TextStyle text(double size, [FontWeight weight = FontWeight.w400]) =>
      TextStyle(fontFamily: 'RedHatText', fontSize: size, height: 1.4, fontWeight: weight, color: look.ink);
  return base.copyWith(
    textTheme: base.textTheme.copyWith(
      headlineLarge: display(30),
      headlineSmall: display(23),
      titleMedium: display(18),
      bodyLarge: text(16),
      bodyMedium: text(16),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: look.band,
      foregroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: display(20).copyWith(color: Colors.white),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: look.page,
      surfaceTintColor: Colors.transparent,
      indicatorColor: look.bar.withValues(alpha: 0.18),
      labelTextStyle: WidgetStatePropertyAll(text(13, FontWeight.w600)),
      iconTheme: WidgetStatePropertyAll(IconThemeData(color: look.ink)),
    ),
    dividerTheme: DividerThemeData(color: look.rule, space: 1, thickness: 1),
    inputDecorationTheme: InputDecorationThemeData(
      hintStyle: text(16).copyWith(color: look.soft),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: look.soft),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: look.soft),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    ),
  );
}
