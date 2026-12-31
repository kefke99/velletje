import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../model.dart';
import '../printer/engine.dart';
import 'inspector.dart';
import 'preview.dart';
import 'print_screen.dart';
import 'printer_art.dart';
import 'sheets.dart';
import 'theme.dart';

class Home extends StatefulWidget {
  const Home(this.m, {super.key});
  final AppModel m;
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  bool _drag = false;
  AppModel get m => widget.m;

  @override
  void initState() {
    super.initState();
    m.addListener(_notice);
  }

  @override
  void dispose() {
    m.removeListener(_notice);
    super.dispose();
  }

  void _notice() {
    final n = m.notice;
    if (n == null || !mounted) return;
    m.notice = null;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(n)));
  }

  void _remove(PageItem p) {
    final i = m.pages.indexOf(p);
    m.remove(p);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: const Text('Pagina verwijderd'), action: SnackBarAction(label: 'Terugzetten', onPressed: () => m.insert(i, p))));
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyO, control: true): () => pickFiles(m),
          const SingleActivator(LogicalKeyboardKey.keyP, control: true): m.printAll,
          const SingleActivator(LogicalKeyboardKey.delete): () => m.current == null ? null : _remove(m.current!),
          const SingleActivator(LogicalKeyboardKey.pageDown): () => m.select(m.index + 1),
          const SingleActivator(LogicalKeyboardKey.pageUp): () => m.select(m.index - 1),
        },
        child: Focus(
          autofocus: true,
          child: DropTarget(
            onDragEntered: (_) => setState(() => _drag = true),
            onDragExited: (_) => setState(() => _drag = false),
            onDragDone: (d) {
              setState(() => _drag = false);
              m.addFiles(d.files.map((f) => f.path));
            },
            child: Scaffold(
              resizeToAvoidBottomInset: false,
              body: ListenableBuilder(
                listenable: m,
                builder: (context, _) => Stack(fit: StackFit.expand, children: [
                  const Backdrop(),
                  SafeArea(
                    child: LayoutBuilder(builder: (context, box) {
                      if (m.pages.isEmpty) return _Empty(m);
                      return box.maxWidth >= 980 ? _wide() : _narrow();
                    }),
                  ),
                  if (m.loading) const Align(alignment: Alignment.topCenter, child: LinearProgressIndicator(minHeight: 4)),
                  IgnorePointer(
                    child: AnimatedOpacity(
                      opacity: _drag ? 1 : 0,
                      duration: const Duration(milliseconds: 180),
                      child: Container(
                        margin: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.primary.withValues(alpha: .16),
                          borderRadius: BorderRadius.circular(32),
                          border: Border.all(width: 3, color: Theme.of(context).colorScheme.primary),
                        ),
                        alignment: Alignment.center,
                        child: Text('Laat los om toe te voegen', style: Theme.of(context).textTheme.headlineMedium),
                      ),
                    ),
                  ),
                  ListenableBuilder(
                    listenable: m.engine,
                    builder: (context, _) => AnimatedSwitcher(
                      duration: Duration(milliseconds: calm(context) ? 0 : 320),
                      child: m.engine.job == null ? const SizedBox.shrink() : PrintScreen(m, key: const ValueKey('print')),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
      );

  Widget _wide() => Padding(
        padding: const EdgeInsets.all(14),
        child: Column(children: [
          _Top(m),
          const SizedBox(height: 14),
          Expanded(
            child: Row(children: [
              SizedBox(width: 148, child: Glass(child: _Pages(m, onRemove: _remove))),
              Expanded(child: _Center(m)),
              SizedBox(width: 348, child: Glass(child: Inspector(m))),
            ]),
          ),
        ]),
      );

  Widget _narrow() => Padding(
        padding: const EdgeInsets.all(12),
        child: Column(children: [
          _Top(m),
          const SizedBox(height: 10),
          Expanded(
            child: _Center(
              m,
              onTune: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                backgroundColor: Colors.transparent,
                elevation: 0,
                barrierColor: Colors.transparent,
                constraints: const BoxConstraints(maxWidth: 640),
                builder: (context) => FractionallySizedBox(
                  heightFactor: .5,
                  child: Padding(padding: const EdgeInsets.fromLTRB(10, 0, 10, 10), child: Glass(radius: 32, solid: true, child: Inspector(m))),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(height: 132, child: Glass(child: _Pages(m, onRemove: _remove, horizontal: true))),
        ]),
      );
}

class _Top extends StatelessWidget {
  const _Top(this.m);
  final AppModel m;
  @override
  Widget build(BuildContext context) => Row(children: [
        Text('Velletje', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontSize: 22)),
        const Spacer(),
        PrinterPill(m),
        const SizedBox(width: 10),
        Glass(
          radius: 26,
          child: Tooltip(
            message: 'Pagina toevoegen',
            child: Press(
              label: 'Pagina toevoegen',
              onTap: () => showAdd(context, m),
              child: const SizedBox(
                height: 48,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(14, 0, 18, 0),
                  child: Row(children: [Icon(Icons.add_rounded), SizedBox(width: 6), Text('Toevoegen', style: TextStyle(fontWeight: FontWeight.w600))]),
                ),
              ),
            ),
          ),
        ),
      ]);
}

class PrinterPill extends StatelessWidget {
  const PrinterPill(this.m, {super.key});
  final AppModel m;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: m.engine,
        builder: (context, _) {
          final e = m.engine;
          final busy = e.state == LinkState.searching || e.state == LinkState.connecting;
          final color = !e.ready
              ? const Color(0xFF9AA0AA)
              : e.fault != null
                  ? const Color(0xFFFF4D4D)
                  : const Color(0xFF23B26D);
          return Glass(
            radius: 26,
            child: Press(
              onTap: () => showPrinter(context, m),
              child: AnimatedSize(
                duration: const Duration(milliseconds: 280),
                curve: smooth,
                child: SizedBox(
                  height: 48,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      SizedBox.square(
                        dimension: 14,
                        child: busy
                            ? const CircularProgressIndicator(strokeWidth: 2.4)
                            : Center(child: Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle))),
                      ),
                      const SizedBox(width: 10),
                      Text(e.ready ? (e.fault?.title ?? linkText(e).$1) : linkText(e).$1, style: const TextStyle(fontWeight: FontWeight.w600)),
                      if (e.ready && e.battery != null) ...[
                        const SizedBox(width: 10),
                        Icon(e.charging ? Icons.battery_charging_full_rounded : e.battery! > 60 ? Icons.battery_full_rounded : e.battery! > 25 ? Icons.battery_4_bar_rounded : Icons.battery_1_bar_rounded, size: 18),
                        Text('${e.battery}%'),
                      ],
                    ]),
                  ),
                ),
              ),
            ),
          );
        },
      );
}

class _Center extends StatelessWidget {
  const _Center(this.m, {this.onTune});
  final AppModel m;
  final VoidCallback? onTune;
  @override
  Widget build(BuildContext context) => Column(children: [
        Expanded(child: Padding(padding: const EdgeInsets.fromLTRB(26, 4, 26, 8), child: PagePreview(m))),
        const SizedBox(height: 8),
        _Dock(m, onTune: onTune),
      ]);
}

class _Dock extends StatelessWidget {
  const _Dock(this.m, {this.onTune});
  final AppModel m;
  final VoidCallback? onTune;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final n = m.queue.length;
    final metres = m.metres;
    final use = metres < 1 ? '${(metres * 100).round()} cm papier' : '${metres.toStringAsFixed(1).replaceAll('.', ',')} m papier';
    return ListenableBuilder(
      listenable: m.engine,
      builder: (context, _) => LayoutBuilder(
        builder: (context, box) => Glass(
          radius: 38,
          padding: const EdgeInsets.all(10),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (onTune != null) RoundIcon(Icons.tune_rounded, tip: 'Beeld en papier instellen', onTap: onTune, size: 52),
            RoundIconGap(m, show: box.maxWidth > 560),
            if (box.maxWidth > 470) ...[
              const SizedBox(width: 10),
              Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(n == 1 ? '1 vel' : '$n vellen', style: t.titleMedium),
                Text(use, style: t.bodySmall),
              ]),
            ],
            const SizedBox(width: 12),
            RoundIcon(Icons.remove_rounded, tip: 'Minder exemplaren', size: 40, onTap: m.copies > 1 ? () => m.set(() => m.copies--) : null),
            SizedBox(width: 40, child: Text('${m.copies}×', textAlign: TextAlign.center, style: t.titleMedium)),
            RoundIcon(Icons.add_rounded, tip: 'Meer exemplaren', size: 40, onTap: m.copies < 99 ? () => m.set(() => m.copies++) : null),
            const SizedBox(width: 14),
            SizedBox(
              height: 56,
              child: FilledButton.icon(
                onPressed: n == 0 || m.engine.state == LinkState.connecting ? null : () => m.engine.ready ? m.printAll() : showPrinter(context, m),
                icon: Icon(m.engine.ready ? Icons.print_rounded : Icons.bluetooth_searching_rounded),
                label: Text(m.engine.ready ? 'Print' : 'Verbind'),
                style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 26), textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 17, fontWeight: FontWeight.w700)),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class RoundIconGap extends StatelessWidget {
  const RoundIconGap(this.m, {super.key, required this.show});
  final AppModel m;
  final bool show;
  @override
  Widget build(BuildContext context) => show
      ? Padding(padding: const EdgeInsets.only(left: 6), child: RoundIcon(Icons.zoom_in_rounded, tip: 'Printpunten van dichtbij', size: 52, onTap: m.preview == null ? null : () => showDots(context, m)))
      : const SizedBox();
}

class _Pages extends StatelessWidget {
  const _Pages(this.m, {required this.onRemove, this.horizontal = false});
  final AppModel m;
  final void Function(PageItem) onRemove;
  final bool horizontal;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final count = m.pages.where((p) => p.selected).length;
    final list = ReorderableListView.builder(
      scrollDirection: horizontal ? Axis.horizontal : Axis.vertical,
      padding: const EdgeInsets.all(10),
      buildDefaultDragHandles: false,
      itemCount: m.pages.length,
      onReorderItem: m.move,
      proxyDecorator: (c, _, a) => ScaleTransition(scale: Tween(begin: 1.0, end: 1.06).animate(a), child: Material(type: MaterialType.transparency, child: c)),
      itemBuilder: (context, i) {
        final p = m.pages[i];
        m.wantThumb(p);
        final on = i == m.index;
        return ReorderableDelayedDragStartListener(
          key: ValueKey(p.id),
          index: i,
          child: Padding(
            padding: horizontal ? const EdgeInsets.only(right: 10) : const EdgeInsets.only(bottom: 10),
            child: Press(
              label: 'Pagina ${i + 1}, ${p.source.label}',
              selected: on,
              onTap: () => m.select(i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 240),
                curve: smooth,
                width: horizontal ? 84 : null,
                height: horizontal ? null : 158,
                padding: const EdgeInsets.all(6),
                decoration: ShapeDecoration(
                  color: on ? cs.primary.withValues(alpha: .18) : Colors.transparent,
                  shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(width: 2, color: on ? cs.primary : Colors.transparent)),
                ),
                child: Stack(children: [
                  Positioned.fill(
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 200),
                      opacity: p.selected ? 1 : .35,
                      child: Center(
                        child: p.thumb == null
                            ? AspectRatio(aspectRatio: .7, child: ColoredBox(color: cs.onSurface.withValues(alpha: .08)))
                            : DecoratedBox(
                                decoration: const BoxDecoration(boxShadow: [BoxShadow(color: Color(0x2E000000), blurRadius: 8, offset: Offset(0, 2))]),
                                child: RawImage(image: p.thumb, fit: BoxFit.contain),
                              ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(color: const Color(0xD9202126), borderRadius: BorderRadius.circular(10)),
                      child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                    ),
                  ),
                  Positioned(
                    right: -6,
                    top: -6,
                    child: Tooltip(
                      message: p.selected ? 'Niet printen' : 'Wel printen',
                      child: Press(
                        label: p.selected ? 'Pagina ${i + 1} niet printen' : 'Pagina ${i + 1} wel printen',
                        onTap: () => m.toggle(p),
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: p.selected ? cs.primary : const Color(0xB3FFFFFF),
                              border: Border.all(color: p.selected ? cs.primary : const Color(0xFF8A8F99), width: 2),
                            ),
                            child: p.selected ? Icon(Icons.check_rounded, size: 16, color: cs.onPrimary) : null,
                          ),
                        ),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        );
      },
    );
    final all = count == m.pages.length;
    final tools = [
      RoundIcon(all ? Icons.deselect_rounded : Icons.select_all_rounded, tip: all ? 'Niets kiezen' : 'Alles kiezen', size: 38, onTap: () => m.selectAll(!all)),
      RoundIcon(Icons.copy_all_rounded, tip: 'Pagina dupliceren', size: 38, onTap: () => m.duplicate(m.current!)),
      RoundIcon(Icons.delete_outline_rounded, tip: 'Pagina verwijderen', size: 38, onTap: () => onRemove(m.current!)),
    ];
    return horizontal
        ? Row(children: [
            Expanded(child: list),
            Padding(padding: const EdgeInsets.all(6), child: Column(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: tools)),
          ])
        : Column(children: [
            Expanded(child: list),
            Padding(padding: const EdgeInsets.fromLTRB(8, 6, 8, 12), child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: tools)),
          ]);
  }
}

/// Beginscherm: de printer wacht, met een leeg vel eruit.
class _Empty extends StatelessWidget {
  const _Empty(this.m);
  final AppModel m;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    Widget choice(IconData i, String label, VoidCallback f) => Press(
          onTap: f,
          child: Glass(
            radius: 24,
            child: SizedBox(
              width: 132,
              height: 104,
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(i, size: 30, color: cs.onSurface),
                const SizedBox(height: 8),
                Text(label, style: t.titleMedium),
              ]),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(children: [
        Row(children: [Text('Velletje', style: t.titleLarge?.copyWith(fontSize: 22)), const Spacer(), PrinterPill(m)]),
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              child: Column(children: [
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: Duration(milliseconds: calm(context) ? 0 : 1300),
                  curve: Curves.easeOutQuart,
                  builder: (context, v, _) {
                    const w = 380.0;
                    final slot = PrinterArt.heightFor(w) * .85;
                    return SizedBox(
                      width: w,
                      height: slot + 196,
                      child: Stack(children: [
                        Positioned(
                          top: slot,
                          left: w * .1,
                          width: w * .8,
                          height: 196,
                          child: ClipRect(
                            child: Transform.translate(
                              offset: Offset(0, 180 * (v - 1)),
                              child: Align(
                                alignment: Alignment.topCenter,
                                child: ClipPath(
                                  clipper: const TornClipper(top: false),
                                  child: Container(
                                    height: 180,
                                    color: paperWhite,
                                    alignment: Alignment.center,
                                    padding: const EdgeInsets.symmetric(horizontal: 20),
                                    child: const Text('Wat wil je\nprinten?', textAlign: TextAlign.center, style: TextStyle(fontSize: 36, height: 1.08, letterSpacing: -1.2, fontWeight: FontWeight.w800, color: Color(0xFF1B1A19))),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const PrinterArt(width: w),
                      ]),
                    );
                  },
                ),
                const SizedBox(height: 22),
                Wrap(spacing: 12, runSpacing: 12, alignment: WrapAlignment.center, children: [
                  choice(Icons.folder_open_rounded, 'Bestand', () => pickFiles(m)),
                  choice(Icons.notes_rounded, 'Tekst', () => newText(context, m)),
                  choice(Icons.qr_code_2_rounded, 'QR-code', () => showQr(context, m)),
                ]),
                const SizedBox(height: 20),
                Text(Theme.of(context).platform == TargetPlatform.linux ? 'Of sleep een PDF of foto naar dit venster.' : 'Of deel een PDF of foto vanuit een andere app.', style: t.bodySmall),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}
