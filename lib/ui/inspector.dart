import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../imaging/compose.dart';
import '../imaging/raster.dart';
import '../imaging/sources.dart';
import '../model.dart';
import 'sheets.dart';
import 'theme.dart';

class Inspector extends StatefulWidget {
  const Inspector(this.m, {super.key, this.initial = 0});
  final AppModel m;
  final int initial;
  @override
  State<Inspector> createState() => _InspectorState();
}

class _InspectorState extends State<Inspector> {
  late int tab = widget.initial;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.m,
        builder: (context, _) => Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
            child: Segments<int>(
              values: const [0, 1, 2],
              value: tab,
              label: (i) => const ['Beeld', 'Papier', 'Printen'][i],
              onChanged: (i) => setState(() => tab = i),
            ),
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: Duration(milliseconds: calm(context) ? 0 : 220),
              child: ListView(
                key: ValueKey(tab),
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
                children: switch (tab) { 0 => _look(context), 1 => _paper(context), _ => _print(context) },
              ),
            ),
          ),
        ]),
      );

  AppModel get m => widget.m;

  List<Widget> _look(BuildContext context) {
    final p = m.current;
    if (p == null) {
      return [Padding(padding: const EdgeInsets.all(20), child: Text('Voeg eerst een pagina toe.', style: Theme.of(context).textTheme.bodySmall))];
    }
    final l = p.look;
    void set(Look Function(Look) f) => m.edit(f);
    final limited = const [Dither.auto, Dither.sharp, Dither.sketch].contains(l.dither);
    return [
      if (p.source case final TextSource s) ...[
        FilledButton.tonalIcon(
          onPressed: () async {
            final spec = await showTextEditor(context, s.spec);
            if (spec != null) m.replaceText(p, spec);
          },
          icon: const Icon(Icons.edit_rounded),
          label: const Text('Tekst bewerken'),
        ),
        const SizedBox(height: 18),
      ],
      const _Head('Grootte'),
      Segments<Fit>(values: Fit.values, value: l.fit, label: (f) => f.label, onChanged: (f) => set((l) => l.copyWith(fit: f, scale: 1, dx: 0, dy: 0))),
      const SizedBox(height: 10),
      _Slider('Schaal', l.scale * 100, 10, 400, '%', reset: 100, onChanged: (v) => set((l) => l.copyWith(scale: v / 100))),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        RoundIcon(Icons.rotate_left_rounded, tip: 'Linksom draaien', onTap: () => set((l) => l.copyWith(turns: (l.turns + 3) % 4))),
        RoundIcon(Icons.rotate_right_rounded, tip: 'Rechtsom draaien', onTap: () => set((l) => l.copyWith(turns: (l.turns + 1) % 4))),
        RoundIcon(Icons.flip_rounded, tip: 'Spiegelen', on: l.mirror, onTap: () => set((l) => l.copyWith(mirror: !l.mirror))),
        RoundIcon(Icons.invert_colors_rounded, tip: 'Zwart en wit omkeren', on: l.invert, onTap: () => set((l) => l.copyWith(invert: !l.invert))),
        RoundIcon(Icons.center_focus_strong_rounded, tip: 'Midden op het vel', onTap: () => set((l) => l.copyWith(dx: 0, dy: 0))),
      ]),
      const _Head('Resolutie'),
      Segments<int>(values: const [203, 150, 100, 72, 40], value: l.dpi, label: (d) => d == 203 ? 'Fijnst' : '$d', onChanged: (d) => set((l) => l.copyWith(dpi: d))),
      _Note(l.dpi == 203 ? '203 punten per inch: alles wat de printkop kan.' : '${l.dpi} punten per inch, met zichtbare blokjes.'),
      const _Head('Stijl'),
      _Styles(value: l.dither, onChanged: (d) => set((l) => l.copyWith(dither: d))),
      _Note(l.dither.help),
      const _Head('Bijstellen'),
      _Slider('Helderheid', l.light, -100, 100, '', reset: 0, onChanged: (v) => set((l) => l.copyWith(light: v))),
      _Slider('Contrast', l.contrast, -100, 100, '', reset: 0, onChanged: (v) => set((l) => l.copyWith(contrast: v))),
      _Slider('Scherpte', l.sharpen, 0, 100, '', reset: 0, onChanged: (v) => set((l) => l.copyWith(sharpen: v))),
      if (limited)
        _Slider(l.dither == Dither.sketch ? 'Lijngevoeligheid' : 'Zwartgrens', (l.dither == Dither.sketch ? 255 - l.threshold : l.threshold).toDouble(), 30, 230, '',
            reset: l.dither == Dither.sketch ? 105 : 150,
            onChanged: (v) => set((l) => l.copyWith(threshold: l.dither == Dither.sketch ? 255 - v.round() : v.round()))),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        if (m.pages.length > 1) _Action(Icons.done_all_rounded, 'Op alle pagina\'s', m.applyToAll),
        _Action(Icons.restart_alt_rounded, 'Herstellen',
            () => set((l) => p.source.isText ? Look(fit: Fit.width, dither: Dither.sharp, crop: l.crop) : Look(crop: l.crop))),
        if (!p.source.isText) _Action(Icons.grid_view_rounded, 'Poster maken', () => showPoster(context, m)),
      ]),
    ];
  }

  List<Widget> _paper(BuildContext context) {
    final p = m.paper;
    return [
      const _Head('Breedte van de rol'),
      Segments<double>(values: const [210, 148, 110, 80, 57], value: p.width, label: (w) => w == 210 ? '210 mm' : '${w.round()}', onChanged: (w) => m.setPaper(p.copyWith(width: w))),
      const _Head('Lengte per pagina'),
      Segments<PaperLength>(values: PaperLength.values, value: p.length, label: (l) => l.label, onChanged: (l) => m.setPaper(p.copyWith(length: l))),
      if (p.length == PaperLength.custom)
        _Slider('Lengte', p.customLength, 30, 900, 'mm', reset: 150, onChanged: (v) => m.setPaper(p.copyWith(customLength: v.roundToDouble()))),
      if (p.length == PaperLength.auto) const _Note('Het vel wordt zo lang als wat erop staat, tot 1 meter.'),
      const SizedBox(height: 10),
      _Slider('Marge', p.margin, 0, 25, 'mm', reset: 4, onChanged: (v) => m.setPaper(p.copyWith(margin: v.roundToDouble()))),
      const _Head('Papier'),
      if (p.length != PaperLength.auto)
        _Switch('Wit onderaan weglaten', 'Stopt na de laatste regel. Scheelt papier.', p.trimBottom, (v) => m.setPaper(p.copyWith(trimBottom: v))),
      _Switch('Kniplijn', 'Stippellijn onder elke pagina.', p.cutLine, (v) => m.setPaper(p.copyWith(cutLine: v))),
    ];
  }

  List<Widget> _print(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return [
      const _Head('Sterkte'),
      Row(children: [
        for (var i = 0; i < 5; i++)
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(right: i < 4 ? 8 : 0),
              child: Press(
                label: 'Sterkte ${i + 1}',
                selected: m.density == i,
                onTap: () => m.set(() => m.density = i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 240),
                  curve: smooth,
                  height: 64,
                  decoration: ShapeDecoration(
                    color: m.density == i ? cs.primary : cs.onSurface.withValues(alpha: .07),
                    shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(18)),
                  ),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text('A', style: TextStyle(fontSize: 22, height: 1.1, fontVariations: [ui.FontVariation('wght', 250.0 + i * 160)], color: m.density == i ? cs.onPrimary : cs.onSurface.withValues(alpha: .45 + i * .137))),
                    Text('${i + 1}', style: TextStyle(fontSize: 12, color: m.density == i ? cs.onPrimary : cs.onSurfaceVariant)),
                  ]),
                ),
              ),
            ),
          ),
      ]),
      _Note(const ['Licht en zuinig', 'Lichter dan normaal', 'Normaal', 'Donker', 'Donkerst: kost meer batterij en warmte'][m.density]),
      Align(alignment: Alignment.centerLeft, child: _Action(Icons.gradient_rounded, 'Sterktes vergelijken', () => confirmStrengthTest(context, m))),
      const _Head('Per pagina'),
      _Switch('Pauze na elke pagina', 'Eerst afscheuren, dan zelf de volgende starten.', m.pause, (v) => m.set(() => m.pause = v)),
      if (m.pause) ...[
        const SizedBox(height: 8),
        Text('Vanzelf doorgaan na', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Segments<int>(values: const [0, 5, 10, 20, 30], value: m.autoContinue, label: (s) => s == 0 ? 'Nooit' : '$s s', onChanged: (s) => m.set(() => m.autoContinue = s)),
        const SizedBox(height: 14),
      ],
      _Slider('Doorschuiven tot scheurrand', m.tearMm, 10, 40, 'mm', reset: 20, onChanged: (v) => m.set(() => m.tearMm = v.roundToDouble())),
      _Switch('Strook als bovenmarge', 'Gebruikt het papier dat al uitsteekt, zodat een A4 ook echt A4 blijft.', m.useLead, (v) => m.set(() => m.useLead = v)),
      const _Head('Volgorde'),
      _Switch('Laatste pagina eerst', null, m.reversed, (v) => m.set(() => m.reversed = v)),
    ];
  }
}

class _Head extends StatelessWidget {
  const _Head(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 10),
        child: Semantics(header: true, child: Text(text, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontSize: 16, fontWeight: FontWeight.w700))),
      );
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;
  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.fromLTRB(4, 8, 4, 8), child: Text(text, style: Theme.of(context).textTheme.bodySmall));
}

class _Action extends StatelessWidget {
  const _Action(this.icon, this.label, this.onTap);
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Press(
      onTap: onTap,
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(color: cs.onSurface.withValues(alpha: .07), borderRadius: BorderRadius.circular(22)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 19),
          const SizedBox(width: 8),
          Text(label, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }
}

class _Switch extends StatelessWidget {
  const _Switch(this.title, this.help, this.value, this.onChanged);
  final String title;
  final String? help;
  final bool value;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => onChanged(!value),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: Theme.of(context).textTheme.titleMedium),
                  if (help case final h?) Padding(padding: const EdgeInsets.only(top: 2), child: Text(h, style: Theme.of(context).textTheme.bodySmall)),
                ]),
              ),
              const SizedBox(width: 12),
              Switch(value: value, onChanged: onChanged),
            ]),
          ),
        ),
      );
}

class _Slider extends StatelessWidget {
  const _Slider(this.label, this.value, this.min, this.max, this.unit, {required this.onChanged, required this.reset});
  final String label, unit;
  final double value, min, max, reset;
  final ValueChanged<double> onChanged;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final changed = (value - reset).abs() > .5;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(children: [
        Row(children: [
          Expanded(child: Text(label, style: Theme.of(context).textTheme.titleMedium)),
          Tooltip(
            message: changed ? 'Terug naar ${reset.round()}' : label,
            child: Press(
              onTap: changed ? () => onChanged(reset) : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
                child: Text(
                  '${value.round()}${unit.isEmpty ? '' : ' $unit'}',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [ui.FontFeature.tabularFigures()],
                    color: changed ? cs.onSurface : cs.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ]),
        Slider(value: value.clamp(min, max), min: min, max: max, semanticFormatterCallback: (v) => '${v.round()} $unit', onChanged: onChanged),
      ]),
    );
  }
}

/// Elke stijl laat zichzelf zien op hetzelfde bolletje, met de echte rastermethode.
class _Styles extends StatefulWidget {
  const _Styles({required this.value, required this.onChanged});
  final Dither value;
  final ValueChanged<Dither> onChanged;
  @override
  State<_Styles> createState() => _StylesState();
}

class _StylesState extends State<_Styles> {
  static final _swatches = <Dither, ui.Image>{};
  @override
  void initState() {
    super.initState();
    if (_swatches.isEmpty) _make();
  }

  Future<void> _make() async {
    const w = 96, h = 64;
    final g = Uint8List(w * h)..fillRange(0, w * h, 255);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final dx = (x - 38) / 25, dy = (y - 32) / 25;
        final r = dx * dx + dy * dy;
        if (r < 1) {
          final lx = dx + .4, ly = dy + .45;
          g[y * w + x] = (235 - 165 * (lx * lx + ly * ly)).round().clamp(10, 245);
        } else if (x > 70 && x < 88 && (y ~/ 5).isEven && y > 9 && y < 55) {
          g[y * w + x] = 20;
        }
      }
    }
    for (final d in Dither.values) {
      final b = dither(g, w, h, d, 150);
      final px = Uint32List(w * h);
      for (var i = 0; i < b.length; i++) {
        px[i] = b[i] == 1 ? 0xFF1B1A19 : 0xFFFBFDFD;
      }
      _swatches[d] = await imageFrom(px.buffer.asUint8List(), w, h);
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return LayoutBuilder(builder: (context, box) {
      const gap = 10.0;
      final n = box.maxWidth > 420 ? 4 : 3;
      final w = (box.maxWidth - gap * (n - 1)) / n;
      return Wrap(spacing: gap, runSpacing: 10, children: [
        for (final d in Dither.values)
          Press(
            label: d.label,
            selected: widget.value == d,
            onTap: () => widget.onChanged(d),
            child: SizedBox(
              width: w,
              child: Column(children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  padding: const EdgeInsets.all(3),
                  decoration: ShapeDecoration(
                    shape: RoundedSuperellipseBorder(
                      borderRadius: BorderRadius.circular(18),
                      side: BorderSide(width: 2.5, color: widget.value == d ? cs.primary : Colors.transparent),
                    ),
                  ),
                  child: ClipRSuperellipse(
                    borderRadius: BorderRadius.circular(14),
                    child: AspectRatio(aspectRatio: 1.5, child: ColoredBox(color: const Color(0xFFFDFDFB), child: RawImage(image: _swatches[d], fit: BoxFit.cover, filterQuality: FilterQuality.none))),
                  ),
                ),
                const SizedBox(height: 4),
                Text(d.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: widget.value == d ? FontWeight.w700 : FontWeight.w500)),
              ]),
            ),
          ),
      ]);
    });
  }
}
