import 'package:material_ui/material_ui.dart';

/// Paleta do Papo: escuro, confortável para os olhos e com destaque violeta/ciano.
class P {
  static const bg0 = Color(0xFF0B0D12); // barra das salas
  static const bg1 = Color(0xFF12151C); // barra lateral
  static const bg2 = Color(0xFF171B23); // conteúdo
  static const bg3 = Color(0xFF1F2430); // campos, cartões
  static const bg4 = Color(0xFF283041); // hover / selecionado
  static const border = Color(0xFF2A3140);
  static const text = Color(0xFFE8ECF3);
  static const textMuted = Color(0xFFA0A9BA);
  static const textFaint = Color(0xFF6B7587);
  static const primary = Color(0xFF8B5CF6);
  static const primaryDark = Color(0xFF6D3FE0);
  static const cyan = Color(0xFF06B6D4);
  static const green = Color(0xFF22C55E);
  static const red = Color(0xFFEF4444);
  static const yellow = Color(0xFFF59E0B);
  static const mention = Color(0x338B5CF6);

  static const brandGradient = LinearGradient(
    colors: [primary, cyan],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  /// Cores dos avatares sem foto.
  static const accents = <Color>[
    Color(0xFF8B5CF6),
    Color(0xFF06B6D4),
    Color(0xFF22C55E),
    Color(0xFFF59E0B),
    Color(0xFFEF4444),
    Color(0xFFEC4899),
    Color(0xFF3B82F6),
    Color(0xFF14B8A6),
  ];

  static Color accent(int i) => accents[i.abs() % accents.length];

  static Color presence(String status) => switch (status) {
        'online' => green,
        'idle' => yellow,
        'dnd' => red,
        _ => textFaint,
      };

  static String presenceLabel(String status) => switch (status) {
        'online' => 'Disponível',
        'idle' => 'Ausente',
        'dnd' => 'Não perturbe',
        'invisible' => 'Invisível',
        _ => 'Offline',
      };
}

ThemeData buildTheme() {
  const scheme = ColorScheme.dark(
    primary: P.primary,
    onPrimary: Colors.white,
    secondary: P.cyan,
    onSecondary: Colors.white,
    secondaryContainer: Color(0xFF3A2C6E),
    onSecondaryContainer: Colors.white,
    surface: P.bg2,
    onSurface: P.text,
    error: P.red,
    onError: Colors.white,
    surfaceContainerLowest: P.bg0,
    surfaceContainerLow: P.bg1,
    surfaceContainer: P.bg2,
    surfaceContainerHigh: P.bg3,
    surfaceContainerHighest: P.bg4,
    outline: P.border,
    outlineVariant: P.border,
  );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: P.bg2,
    canvasColor: P.bg2,
    splashFactory: InkSparkle.constantTurbulenceSeedSplashFactory,
    visualDensity: VisualDensity.standard,
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: P.text, displayColor: P.text),
    dividerTheme: const DividerThemeData(color: P.border, thickness: 1, space: 1),
    appBarTheme: const AppBarTheme(
      backgroundColor: P.bg2,
      foregroundColor: P.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: P.text),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: P.bg3,
      hintStyle: const TextStyle(color: P.textFaint),
      labelStyle: const TextStyle(color: P.textMuted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: P.primary, width: 1.5),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: P.primary,
        foregroundColor: Colors.white,
        minimumSize: const Size(64, 44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: P.text,
        side: const BorderSide(color: P.border),
        minimumSize: const Size(64, 44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: P.primary)),
    dialogTheme: DialogThemeData(
      backgroundColor: P.bg2,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: P.bg2,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: P.bg3,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(6)),
      textStyle: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
      waitDuration: const Duration(milliseconds: 400),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: P.bg4,
      contentTextStyle: const TextStyle(color: P.text),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : P.textMuted),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? P.primary : P.bg4),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStateProperty.all(P.bg4),
      thickness: WidgetStateProperty.all(6),
      radius: const Radius.circular(3),
    ),
  );
}
