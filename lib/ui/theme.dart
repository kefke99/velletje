import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../imaging/compose.dart';

ThemeData buildTheme(Color seed, Brightness b) {
  final dark = b == Brightness.dark;
  final base = ColorScheme.fromSeed(seedColor: seed, brightness: b, dynamicSchemeVariant: DynamicSchemeVariant.neutral);
  final onSeed = seed.computeLuminance() > 0.42 ? const Color(0xFF17120F) : Colors.white;
  final cs = base.copyWith(
    primary: seed,
    onPrimary: onSeed,
    primaryContainer: Color.alphaBlend(seed.withValues(alpha: dark ? .28 : .16), dark ? const Color(0xFF1A1B1E) : Colors.white),
    onPrimaryContainer: dark ? Colors.white : const Color(0xFF17181B),
    surface: dark ? const Color(0xFF101114) : const Color(0xFFE9EBEF),
    onSurface: dark ? const Color(0xFFF3F4F6) : const Color(0xFF15161A),
    onSurfaceVariant: dark ? const Color(0xFFA5A9B2) : const Color(0xFF585D68),
    outlineVariant: dark ? const Color(0x24FFFFFF) : const Color(0x1A101216),
  );
  final t = ThemeData(colorScheme: cs, useMaterial3: true, fontFamily: 'Inter');
  RoundedSuperellipseBorder shape(double r) => RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(r));
  return t.copyWith(
    scaffoldBackgroundColor: cs.surface,
    textTheme: t.textTheme.apply(bodyColor: cs.onSurface, displayColor: cs.onSurface).copyWith(
          headlineMedium: TextStyle(fontFamily: 'Inter', fontSize: 30, fontWeight: FontWeight.w700, letterSpacing: -.5, height: 1.12, color: cs.onSurface),
          titleLarge: TextStyle(fontFamily: 'Inter', fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -.4, color: cs.onSurface),
          titleMedium: TextStyle(fontFamily: 'Inter', fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: -.1, color: cs.onSurface),
          bodyMedium: TextStyle(fontFamily: 'Inter', letterSpacing: 0, fontSize: 14, height: 1.4, color: cs.onSurface),
          bodySmall: TextStyle(fontFamily: 'Inter', letterSpacing: 0, fontSize: 12.5, height: 1.35, color: cs.onSurfaceVariant),
        ),
    sliderTheme: SliderThemeData(
      year2023: false,
      trackHeight: 12,
      thumbSize: const WidgetStatePropertyAll(Size(4, 28)),
      inactiveTrackColor: cs.onSurface.withValues(alpha: .10),
      activeTrackColor: seed,
      thumbColor: seed,
      padding: const EdgeInsets.symmetric(vertical: 8),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: cs.onSurface,
        minimumSize: const Size(44, 44),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.w600),
      ),
    ),
    dialogTheme: DialogThemeData(shape: shape(32), backgroundColor: dark ? const Color(0xFF1C1D21) : const Color(0xFFF7F8FA)),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: shape(18),
      width: 420,
      backgroundColor: dark ? const Color(0xFFF3F4F6) : const Color(0xFF1C1D21),
      contentTextStyle: TextStyle(fontFamily: 'Inter', fontSize: 14, color: dark ? const Color(0xFF15161A) : Colors.white),
      actionTextColor: seed,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: cs.onSurface.withValues(alpha: .06),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
      contentPadding: const EdgeInsets.all(16),
    ),
    tooltipTheme: const TooltipThemeData(waitDuration: Duration(milliseconds: 500)),
  );
}

/// Veer: kort, met een klein beetje doorschieten.
const spring = Cubic(.2, 1.25, .35, 1);
const smooth = Curves.easeOutCubic;

bool calm(BuildContext c) => MediaQuery.disableAnimationsOf(c);

/// Zwevend glaspaneel.
class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.radius = 28, this.padding = EdgeInsets.zero, this.solid = false});
  final Widget child;
  final double radius;
  final EdgeInsets padding;

  /// Minder doorzichtig, voor panelen boven drukke inhoud.
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final r = BorderRadius.circular(radius);
    final a = solid ? .92 : .66;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: dark ? .38 : .10), blurRadius: 34, offset: const Offset(0, 12)),
        ],
      ),
      child: ClipRSuperellipse(
        borderRadius: r,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: (dark ? const Color(0xFF24262B) : const Color(0xFFFAFBFC)).withValues(alpha: a),
              shape: RoundedSuperellipseBorder(
                borderRadius: r,
                side: BorderSide(color: Colors.white.withValues(alpha: dark ? .13 : .8)),
              ),
            ),
            child: Material(type: MaterialType.transparency, child: Padding(padding: padding, child: child)),
          ),
        ),
      ),
    );
  }
}

/// Veert in bij aanraken.
class Press extends StatefulWidget {
  const Press({super.key, required this.child, this.onTap, this.onLongPress, this.label, this.selected, this.scale = .96});
  final Widget child;
  final VoidCallback? onTap, onLongPress;
  final String? label;
  final bool? selected;
  final double scale;
  @override
  State<Press> createState() => _PressState();
}

class _PressState extends State<Press> {
  bool _down = false, _focus = false, _hover = false;
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        enabled: widget.onTap != null,
        selected: widget.selected,
        label: widget.label,
        child: FocusableActionDetector(
          enabled: widget.onTap != null,
          mouseCursor: widget.onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
          onShowFocusHighlight: (v) => setState(() => _focus = v),
          onShowHoverHighlight: (v) => setState(() => _hover = v),
          actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onTap?.call())},
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: widget.onTap == null ? null : (_) => setState(() => _down = true),
            onTapUp: (_) => setState(() => _down = false),
            onTapCancel: () => setState(() => _down = false),
            onTap: widget.onTap,
            onLongPress: widget.onLongPress,
            child: AnimatedScale(
              scale: _down ? widget.scale : (_hover ? 1.015 : 1),
              duration: Duration(milliseconds: _down ? 90 : 320),
              curve: _down ? smooth : spring,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  border: _focus ? Border.all(color: Theme.of(context).colorScheme.primary, width: 2) : null,
                ),
                child: widget.child,
              ),
            ),
          ),
        ),
      );
}

/// Keuzebalk met een glijdend blokje.
class Segments<T> extends StatelessWidget {
  const Segments({super.key, required this.values, required this.value, required this.label, required this.onChanged});
  final List<T> values;
  final T value;
  final String Function(T) label;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = cs.brightness == Brightness.dark;
    final i = values.indexOf(value);
    return Container(
      height: 44,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: cs.onSurface.withValues(alpha: .07), borderRadius: BorderRadius.circular(22)),
      child: Stack(children: [
        if (i >= 0)
          AnimatedAlign(
            alignment: Alignment(values.length < 2 ? 0 : -1 + 2 * i / (values.length - 1), 0),
            duration: calm(context) ? Duration.zero : const Duration(milliseconds: 380),
            curve: spring,
            child: FractionallySizedBox(
              widthFactor: 1 / values.length,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: dark ? const Color(0xFF4A4D55) : Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .12), blurRadius: 8, offset: const Offset(0, 2))],
                ),
              ),
            ),
          ),
        Row(children: [
          for (final v in values)
            Expanded(
              child: Semantics(
                button: true,
                selected: v == value,
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => onChanged(v),
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 200),
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 13,
                            fontWeight: v == value ? FontWeight.w700 : FontWeight.w500,
                            color: v == value ? cs.onSurface : cs.onSurfaceVariant,
                          ),
                          child: Text(label(v), maxLines: 1),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      ]),
    );
  }
}

class RoundIcon extends StatelessWidget {
  const RoundIcon(this.icon, {super.key, required this.tip, this.onTap, this.on = false, this.size = 44});
  final IconData icon;
  final String tip;
  final VoidCallback? onTap;
  final bool on;
  final double size;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Tooltip(
      message: tip,
      child: Press(
        label: tip,
        selected: on ? true : null,
        onTap: onTap,
        scale: .88,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: on ? cs.primary : cs.onSurface.withValues(alpha: .07),
          ),
          child: Icon(icon,
              size: size * .48, color: (on ? cs.onPrimary : cs.onSurface).withValues(alpha: onTap == null ? .35 : 1)),
        ),
      ),
    );
  }
}

/// Zachte kleurgloed in twee hoeken. Eén keer berekend, zodat het geen rekenkracht kost.
class Backdrop extends StatefulWidget {
  const Backdrop({super.key});
  @override
  State<Backdrop> createState() => _BackdropState();
}

class _BackdropState extends State<Backdrop> {
  ui.Image? _img;
  Color? _seed;
  Brightness? _b;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final cs = Theme.of(context).colorScheme;
    if (cs.primary == _seed && cs.brightness == _b) return;
    _seed = cs.primary;
    _b = cs.brightness;
    _make(cs);
  }

  Future<void> _make(ColorScheme cs) async {
    final dark = cs.brightness == Brightness.dark;
    const w = 96, h = 64;
    final px = Uint8List(w * h * 4);
    final cold = dark ? const Color(0xFF3D5A80) : const Color(0xFFB4C6DE);
    double fall(double dx, double dy, double r) {
      final t = (1 - math.sqrt(dx * dx + dy * dy) / r).clamp(0.0, 1.0);
      return t * t * (3 - 2 * t);
    }

    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final u = x / (w - 1) * 1.5, v = y / (h - 1);
        final a = Color.lerp(cs.surface, cs.primary, fall(u - 1.55, v + .1, 1.15) * (dark ? .34 : .42))!;
        final c = Color.lerp(a, cold, fall(u + .1, v - 1.1, 1.2) * (dark ? .4 : .85))!;
        final i = (y * w + x) * 4;
        px[i] = (c.r * 255).round();
        px[i + 1] = (c.g * 255).round();
        px[i + 2] = (c.b * 255).round();
        px[i + 3] = 255;
      }
    }
    final img = await imageFrom(px, w, h);
    if (mounted) setState(() => _img = img);
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: Theme.of(context).colorScheme.surface,
        child: RawImage(image: _img, fit: BoxFit.fill, filterQuality: FilterQuality.high),
      );
}
