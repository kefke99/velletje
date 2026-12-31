import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../model.dart';
import '../printer/engine.dart';
import 'printer_art.dart';
import 'theme.dart';

/// Schermvullend tijdens het printen: papier komt eruit, jij scheurt, op naar de volgende.
class PrintScreen extends StatefulWidget {
  const PrintScreen(this.m, {super.key});
  final AppModel m;
  @override
  State<PrintScreen> createState() => _PrintScreenState();
}

class _PrintScreenState extends State<PrintScreen> with TickerProviderStateMixin {
  late final _sway = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));
  late final _tear = AnimationController(vsync: this, duration: const Duration(milliseconds: 720));
  ui.Image? _falling;
  JobPhase? _last;
  int _sheet = -1;
  ui.Image? _shown;
  final _keys = FocusNode();

  @override
  void initState() {
    super.initState();
    // Spatie en Enter horen vanaf nu bij dit scherm.
    WidgetsBinding.instance.addPostFrameCallback((_) => _keys.requestFocus());
    widget.m.engine.addListener(_step);
    widget.m.addListener(_step);
    _step();
  }

  void _step() {
    if (!mounted) return;
    final m = widget.m, j = m.engine.job;
    if (j == null) return;
    if (m.jobSheet != _sheet) {
      // Een nieuw vel begint: het vorige laat los.
      if (_shown != null && _sheet >= 0 && m.pause && !calm(context)) {
        _falling = _shown;
        _tear.forward(from: 0).then((_) => mounted ? setState(() => _falling = null) : null);
      }
      _sheet = m.jobSheet;
      _shown = m.jobImage;
    }
    if (j.phase != _last) {
      if (j.phase == JobPhase.waiting) {
        HapticFeedback.mediumImpact();
        SystemSound.play(SystemSoundType.alert);
        if (!calm(context)) _sway.repeat(reverse: true);
      } else {
        if (j.phase == JobPhase.error) HapticFeedback.heavyImpact();
        _sway.animateTo(0, duration: const Duration(milliseconds: 200));
      }
      _last = j.phase;
    }
    setState(() {});
  }

  @override
  void dispose() {
    widget.m.engine.removeListener(_step);
    widget.m.removeListener(_step);
    _keys.dispose();
    _sway.dispose();
    _tear.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.m, e = m.engine, j = e.job;
    if (j == null) return const SizedBox();
    final cs = Theme.of(context).colorScheme;
    final main = _primary(e, j);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): () => main.$3?.call(),
        const SingleActivator(LogicalKeyboardKey.enter): () => main.$3?.call(),
      },
      child: Focus(
        focusNode: _keys,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 30, sigmaY: 30),
          child: Material(
            color: cs.surface.withValues(alpha: .72),
            child: SafeArea(
              child: LayoutBuilder(builder: (context, box) {
                final side = box.maxWidth > 860 && box.maxHeight < box.maxWidth;
                final stage = LayoutBuilder(builder: (context, b) => _stage(b.biggest, j));
                final info = _info(context, e, j, main, side);
                return Padding(
                  padding: const EdgeInsets.fromLTRB(28, 28, 28, 24),
                  child: side
                      ? Row(children: [Expanded(flex: 6, child: stage), const SizedBox(width: 36), SizedBox(width: 380, child: info)])
                      : Column(children: [Expanded(child: stage), const SizedBox(height: 16), SizedBox(width: 460, height: 292, child: info)]),
                );
              }),
            ),
          ),
        ),
      ),
    );
  }

  Widget _stage(Size box, Job j) {
    final img = _shown;
    final ratio = img == null ? 1.41 : img.height / img.width;
    // Papier is 80% van de printer; samen moeten ze in beeld passen.
    var pw = box.width * .8;
    if (ratio < 2.2) pw = min(pw, (box.height - 20) / (ratio + .3));
    pw = min(pw, ratio < 2.2 ? 620 : 300);
    final bw = pw / .8, bh = PrinterArt.heightFor(bw), slot = bh * .85;
    final ph = pw * ratio;
    final out = j.phase == JobPhase.done || j.phase == JobPhase.waiting ? 1.0 : j.progress;
    final led = switch (j.phase) {
      JobPhase.error => const Color(0xFFFF4D4D),
      JobPhase.waiting => const Color(0xFFFFB020),
      _ => const Color(0xFF39D98A),
    };
    Widget sheet(ui.Image i, double h) => SizedBox(
          width: pw,
          height: h,
          child: ClipPath(
            clipper: const TornClipper(top: false),
            child: ColoredBox(
              color: paperWhite,
              child: RawImage(image: i, fit: BoxFit.fill, filterQuality: FilterQuality.medium, color: paperWhite, colorBlendMode: BlendMode.multiply),
            ),
          ),
        );
    return RepaintBoundary(
      child: Center(
        child: SizedBox(
          width: bw,
          height: min(box.height, slot + ph + 14),
          child: Stack(clipBehavior: Clip.none, children: [
            if (img != null)
              Positioned(
                top: slot,
                left: (bw - pw) / 2,
                width: pw,
                height: ph + 40,
                child: ClipRect(
                  clipper: const _Below(),
                  child: AnimatedBuilder(
                    animation: _sway,
                    builder: (context, child) => Transform(
                      alignment: Alignment.topCenter,
                      transform: Matrix4.identity()
                        ..setEntry(3, 2, .0007)
                        ..rotateX(-.09 * Curves.easeInOut.transform(_sway.value)),
                      child: child,
                    ),
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: Transform.translate(
                        offset: Offset(0, ph * (out - 1)),
                        child: DecoratedBox(
                          decoration: const BoxDecoration(boxShadow: [BoxShadow(color: Color(0x33000000), blurRadius: 24, offset: Offset(0, 10))]),
                          child: sheet(img, ph),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (_falling case final f?)
              Positioned(
                top: slot,
                left: (bw - pw) / 2,
                child: AnimatedBuilder(
                  animation: _tear,
                  builder: (context, child) {
                    final t = Curves.easeInCubic.transform(_tear.value);
                    return Opacity(
                      opacity: (1 - Curves.easeIn.transform(_tear.value)).clamp(0, 1),
                      child: Transform.translate(
                        offset: Offset(pw * .28 * t, 26 * Curves.easeOut.transform(_tear.value) + ph * .55 * t),
                        child: Transform.rotate(alignment: Alignment.topLeft, angle: .17 * Curves.easeOut.transform(_tear.value), child: child),
                      ),
                    );
                  },
                  child: sheet(f, pw * f.height / f.width),
                ),
              ),
            Positioned(top: 0, left: 0, child: PrinterArt(width: bw, led: led)),
          ]),
        ),
      ),
    );
  }

  (String, IconData, VoidCallback?) _primary(PrinterEngine e, Job j) => switch (j.phase) {
        JobPhase.waiting => ('Start pagina ${j.page + 2}', Icons.play_arrow_rounded, e.next),
        JobPhase.error => ('Pagina ${j.page + 1} opnieuw', Icons.refresh_rounded, e.ready || j.fault == null ? e.next : null),
        JobPhase.done || JobPhase.stopped => ('Klaar', Icons.check_rounded, e.clearJob),
        _ => ('', Icons.print_rounded, null),
      };

  Widget _info(BuildContext context, PrinterEngine e, Job j, (String, IconData, VoidCallback?) main, bool side) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final n = j.page + 1;
    final (title, text) = switch (j.phase) {
      JobPhase.preparing => ('Pagina $n klaarzetten', 'Het beeld wordt omgezet naar printpunten.'),
      JobPhase.printing => (
          j.stopping ? 'Stoppen' : 'Pagina $n print',
          j.stopping ? 'De rest van dit vel blijft wit.' : '${(j.progress * 100).round()}% verstuurd'
        ),
      JobPhase.finishing => ('Pagina $n print', 'Papier schuift door tot de scheurrand.'),
      JobPhase.waiting => (
          'Scheur pagina $n af',
          j.countdown != null
              ? 'Pagina ${n + 1} start vanzelf over ${j.countdown} s.'
              : 'Trek het papier schuin langs de rand. Start daarna pagina ${n + 1}.'
        ),
      JobPhase.error => (
          j.fault?.title ?? 'Er ging iets mis',
          j.fault?.help ?? j.message ?? 'Probeer de pagina opnieuw.'
        ),
      JobPhase.done => ('Alles is geprint', j.total == 1 ? 'Scheur het vel af.' : 'Scheur het laatste vel af. ${j.total} pagina\'s klaar.'),
      JobPhase.stopped => ('Printen gestopt', 'Pagina $n was de laatste.'),
    };
    return Column(
      mainAxisAlignment: side ? MainAxisAlignment.center : MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (j.total > 1) ...[
          Semantics(
            label: 'Pagina $n van ${j.total}',
            child: Row(children: [
              if (j.total <= 24)
                for (var i = 0; i < j.total; i++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          minHeight: 8,
                          value: i < j.page || j.phase == JobPhase.done ? 1 : i == j.page ? j.progress : 0,
                          backgroundColor: cs.onSurface.withValues(alpha: .12),
                        ),
                      ),
                    ),
                  )
              else
                Expanded(
                  child: LinearProgressIndicator(
                    minHeight: 8,
                    borderRadius: BorderRadius.circular(4),
                    value: (j.page + j.progress) / j.total,
                    backgroundColor: cs.onSurface.withValues(alpha: .12),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 10),
          Text('$n van ${j.total}', style: t.bodySmall),
          const SizedBox(height: 14),
        ],
        AnimatedSwitcher(
          duration: Duration(milliseconds: calm(context) ? 0 : 280),
          layoutBuilder: (c, p) => Stack(alignment: Alignment.centerLeft, children: [...p, ?c]),
          transitionBuilder: (c, a) => FadeTransition(
              opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0, .25), end: Offset.zero).animate(a), child: c)),
          child: Semantics(liveRegion: true, key: ValueKey(title), child: Text(title, style: t.headlineMedium)),
        ),
        const SizedBox(height: 8),
        Text(text, style: t.bodyMedium?.copyWith(fontSize: 16, color: cs.onSurfaceVariant)),
        const SizedBox(height: 26),
        AnimatedSize(
          duration: Duration(milliseconds: calm(context) ? 0 : 340),
          curve: smooth,
          child: main.$1.isEmpty
              ? const SizedBox(width: double.infinity)
              : SizedBox(
                  height: 68,
                  width: double.infinity,
                  child: Stack(fit: StackFit.expand, children: [
                    FilledButton.icon(
                      onPressed: main.$3,
                      icon: Icon(main.$2, size: 28),
                      label: Text(main.$1),
                      style: FilledButton.styleFrom(textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 19, fontWeight: FontWeight.w700)),
                    ),
                  ]),
                ),
        ),
        const SizedBox(height: 10),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (j.phase == JobPhase.waiting) TextButton(onPressed: e.again, child: Text('Pagina $n nog eens')),
          if (j.active) TextButton(onPressed: j.stopping ? null : e.stop, child: const Text('Stoppen')),
        ]),
      ],
    );
  }
}

/// Laat alles onder de sleuf zien, ook opzij.
class _Below extends CustomClipper<Rect> {
  const _Below();
  @override
  Rect getClip(Size s) => Rect.fromLTRB(-60, 0, s.width + 60, s.height + 60);
  @override
  bool shouldReclip(_Below o) => false;
}
