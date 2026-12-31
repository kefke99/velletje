import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'imaging/compose.dart';
import 'imaging/raster.dart';
import 'imaging/sources.dart';
import 'printer/engine.dart';
import 'printer/link.dart';
import 'printer/link_android.dart';
import 'printer/link_demo.dart';
import 'printer/link_linux.dart';
import 'printer/protocol.dart';

const accents = <String, Color>{
  'Gloed': Color(0xFFFF5B2E),
  'Blauw': Color(0xFF1677FF),
  'Mint': Color(0xFF00A483),
  'Paars': Color(0xFF8B5CF6),
  'Grafiet': Color(0xFF5B6470),
};

class PageItem {
  PageItem(this.source, {this.look = const Look()}) : id = _next++;
  static int _next = 1;
  final int id;
  Source source;
  Look look;
  bool selected = true;

  /// Telt elke wijziging; zo is te zien of een voorbeeld nog klopt.
  int version = 0;
  ui.Image? thumb;
  int thumbVersion = -1;
  int rows = 0;
}

class AppModel extends ChangeNotifier {
  AppModel(this._prefs) {
    final p = _prefs;
    paper = PaperSetup(
      width: p.getDouble('width') ?? 210,
      length: PaperLength.values.asNameMap()[p.getString('length')] ?? PaperLength.a4,
      customLength: p.getDouble('customLength') ?? 150,
      margin: p.getDouble('margin') ?? 4,
      trimBottom: p.getBool('trim') ?? false,
      cutLine: p.getBool('cutLine') ?? false,
    );
    density = p.getInt('density') ?? 2;
    pause = p.getBool('pause') ?? true;
    autoContinue = p.getInt('auto') ?? 0;
    tearMm = p.getDouble('tear') ?? 20;
    useLead = p.getBool('lead') ?? true;
    theme = ThemeMode.values.asNameMap()[p.getString('theme')] ?? ThemeMode.system;
    accent = p.getString('accent') ?? accents.keys.first;
    demo = p.getBool('demo') ?? false;
    _startEngine();
  }

  final SharedPreferences _prefs;
  late PrinterEngine engine;

  late PaperSetup paper;
  late int density;
  late bool pause, useLead, demo;
  late int autoContinue;
  late double tearMm;
  late ThemeMode theme;
  late String accent;
  int copies = 1;
  bool reversed = false;

  final pages = <PageItem>[];
  int index = 0;
  bool loading = false;
  String? notice;

  /// Voorbeeld van de huidige pagina: precies de punten die gedrukt worden.
  ui.Image? preview;

  /// Zelfde beeld op half formaat, voor weergave op afstand.
  ui.Image? previewHalf;
  int previewId = -1, previewVersion = -1;
  double previewBlack = 0;
  String? previewError;

  /// Bronbeeld van de huidige pagina, voor vloeiend slepen en schalen.
  ui.Image? live;
  int _liveId = -1;
  bool interacting = false;

  final _wanted = <PageItem>[];
  bool _rendering = false;
  Timer? _debounce;
  int _paperVersion = 0;
  int _paperStamp(PageItem p) => p.version * 10000 + _paperVersion;

  PageItem? get current => pages.isEmpty ? null : pages[index.clamp(0, pages.length - 1)];
  bool get previewFresh => current != null && previewId == current!.id && previewVersion == _paperStamp(current!);

  void _startEngine() {
    final Link link = demo || !(Platform.isLinux || Platform.isAndroid)
        ? DemoLink()
        : Platform.isAndroid
            ? AndroidLink()
            : LinuxLink();
    engine = PrinterEngine(link, preferred: _prefs.getString('printer'));
    engine.addListener(_engineChanged);
    engine.start();
  }

  void _engineChanged() {
    final id = engine.preferred;
    if (!demo && id != null && id != _prefs.getString('printer')) _prefs.setString('printer', id);
  }

  void setDemo(bool on) {
    if (engine.job?.active ?? false) return;
    demo = on;
    _prefs.setBool('demo', on);
    engine.removeListener(_engineChanged);
    engine.dispose();
    _startEngine();
    notifyListeners();
  }

  // --- Pagina's -------------------------------------------------------------

  Future<void> addFiles(Iterable<String> paths) async {
    if (paths.isEmpty) return;
    loading = true;
    notifyListeners();
    final failed = <String>[];
    for (final path in paths) {
      try {
        for (final s in await openFile(path)) {
          s is TextSource ? _addText(s.spec) : _add(PageItem(s));
        }
      } catch (_) {
        failed.add(path.split('/').last);
      }
    }
    loading = false;
    if (failed.isNotEmpty) notice = 'Kan ${failed.join(', ')} niet openen. PDF, JPG, PNG, WebP, GIF, BMP en tekst werken wel.';
    _touch();
  }

  int? _firstNew;
  void _add(PageItem p) {
    _firstNew ??= pages.length;
    pages.add(p);
  }

  void _addText(TextSpec spec) {
    final rows = paper.rows;
    final parts = rows == null
        ? [spec]
        : spec.paginate(paper.contentW.toDouble(), rows - 2.0 * paper.marginDots);
    for (final t in parts) {
      _add(PageItem(TextSource(t), look: const Look(fit: Fit.width, dither: Dither.sharp)));
    }
  }

  void addText(TextSpec spec) {
    _addText(spec);
    _touch();
  }

  void addSource(Source s, {Look look = const Look()}) {
    _add(PageItem(s, look: look));
    _touch();
  }

  void replaceText(PageItem p, TextSpec spec) {
    p.source = TextSource(spec);
    p.version++;
    _liveId = -1;
    _touch();
  }

  void _touch() {
    if (_firstNew case final n?) index = n;
    _firstNew = null;
    if (pages.isEmpty) {
      index = 0;
    } else {
      index = index.clamp(0, pages.length - 1);
    }
    notifyListeners();
    _pump();
  }

  void select(int i) {
    if (i < 0 || i >= pages.length) return;
    index = i;
    _touch();
  }

  void toggle(PageItem p) {
    p.selected = !p.selected;
    notifyListeners();
  }

  void selectAll(bool on) {
    for (final p in pages) {
      p.selected = on;
    }
    notifyListeners();
  }

  void remove(PageItem p) {
    final i = pages.indexOf(p);
    if (i < 0) return;
    pages.removeAt(i);
    if (i < index) index--;
    _touch();
  }

  void insert(int i, PageItem p) {
    pages.insert(i.clamp(0, pages.length), p);
    index = i;
    _touch();
  }

  void duplicate(PageItem p) => insert(pages.indexOf(p) + 1, PageItem(p.source, look: p.look));

  void clear() {
    pages.clear();
    _touch();
  }

  void move(int from, int to) {
    final keep = current;
    pages.insert(to, pages.removeAt(from));
    index = pages.indexOf(keep!);
    _touch();
  }

  void edit(Look Function(Look) f, {bool settle = true}) {
    final p = current;
    if (p == null) return;
    p.look = f(p.look);
    p.version++;
    notifyListeners();
    _debounce?.cancel();
    _debounce = Timer(Duration(milliseconds: settle ? 60 : 180), _pump);
  }

  void interact(bool on) {
    interacting = on;
    notifyListeners();
  }

  void applyToAll() {
    final l = current?.look;
    if (l == null) return;
    for (final p in pages) {
      if (p == current) continue;
      p.look = l.copyWith(crop: p.look.crop);
      p.version++;
    }
    notice = 'Toegepast op alle pagina\'s';
    _touch();
  }

  void setPaper(PaperSetup p) {
    if (p == paper) return;
    paper = p;
    _paperVersion++;
    _prefs
      ..setDouble('width', p.width)
      ..setString('length', p.length.name)
      ..setDouble('customLength', p.customLength)
      ..setDouble('margin', p.margin)
      ..setBool('trim', p.trimBottom)
      ..setBool('cutLine', p.cutLine);
    notifyListeners();
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 80), _pump);
  }

  void set(VoidCallback change) {
    change();
    _prefs
      ..setInt('density', density)
      ..setBool('pause', pause)
      ..setInt('auto', autoContinue)
      ..setDouble('tear', tearMm)
      ..setBool('lead', useLead)
      ..setString('theme', theme.name)
      ..setString('accent', accent);
    notifyListeners();
  }

  /// Knipt het huidige beeld in stroken die je naast elkaar plakt.
  Future<void> poster(int strips) async {
    final p = current;
    if (p == null) return;
    final img = await p.source.image(paper.contentW);
    final w = p.look.turns.isOdd ? img.height : img.width, h = p.look.turns.isOdd ? img.width : img.height;
    final rowsPer = paper.rows == null ? maxPageRows : paper.rows! - 2 * paper.marginDots;
    // Hoogte van het hele beeld bij deze breedte, verdeeld over vellen.
    final total = paper.contentW * strips * h / w;
    final down = (total / rowsPer).ceil().clamp(1, 20);
    final part = (rowsPer / total).clamp(0.0, 1.0);
    final i = pages.indexOf(p);
    final made = <PageItem>[];
    for (var y = 0; y < down; y++) {
      for (var x = 0; x < strips; x++) {
        final top = y * part, height = (1 - top).clamp(0.0, part);
        if (height * total < 16) continue;
        // De uitsnede geldt voor de ongedraaide bron.
        final r = Rect.fromLTWH(x / strips, top, 1 / strips, height);
        final crop = switch (p.look.turns % 4) {
          1 => Rect.fromLTWH(r.top, 1 - r.right, r.height, r.width),
          2 => Rect.fromLTWH(1 - r.right, 1 - r.bottom, r.width, r.height),
          3 => Rect.fromLTWH(1 - r.bottom, r.left, r.height, r.width),
          _ => r,
        };
        // Een laatste, korter deel hoort bovenaan te beginnen.
        final slack = paper.rows == null ? 0.0 : (rowsPer - height * total) / 2 / dotsPerMm;
        made.add(PageItem(p.source, look: p.look.copyWith(fit: Fit.width, scale: 1, dx: 0, dy: -slack, crop: crop)));
      }
    }
    pages.replaceRange(i, i + 1, made);
    index = i;
    notice = 'Poster van ${made.length} delen gemaakt';
    _touch();
  }

  // --- Voorbeeld ------------------------------------------------------------

  /// Kleine weergave is in beeld gekomen.
  void wantThumb(PageItem p) {
    if (p.thumbVersion == _paperStamp(p) || _wanted.contains(p)) return;
    _wanted.add(p);
    if (_wanted.length > 30) _wanted.removeAt(0);
    scheduleMicrotask(_pump);
  }

  Future<void> _pump() async {
    if (_rendering) return;
    _rendering = true;
    try {
      while (true) {
        final c = current;
        PageItem? todo;
        if (c != null && (_liveId != c.id || !previewFresh)) {
          todo = c;
        } else {
          _wanted.removeWhere((p) => !pages.contains(p) || p.thumbVersion == _paperStamp(p));
          if (_wanted.isEmpty) break;
          todo = _wanted.removeAt(0);
        }
        await _render(todo, todo == c);
        notifyListeners();
      }
    } finally {
      _rendering = false;
    }
  }

  Future<void> _render(PageItem p, bool full) async {
    final stamp = _paperStamp(p);
    try {
      if (full && (_liveId != p.id || p.source.isText)) {
        live = await p.source.image(paper.contentW);
        _liveId = p.id;
      }
      final r = await renderPage(p.source, p.look, paper);
      p
        ..thumb = await imageFrom(r.thumb, r.thumbW, r.thumbH)
        ..thumbVersion = stamp
        ..rows = r.rows;
      if (full) {
        preview = await imageFrom(r.preview, r.previewW, r.rows);
        previewHalf = await imageFrom(r.half, r.previewW ~/ 2, r.rows ~/ 2);
        previewBlack = r.black;
        previewError = null;
      }
    } catch (e) {
      p.thumbVersion = stamp;
      if (full) {
        preview = null;
        previewError = 'Deze pagina kan niet worden getoond.';
        _liveId = p.id;
      }
      debugPrint('$e');
    }
    if (full) {
      previewId = p.id;
      previewVersion = stamp;
    }
  }

  // --- Printen --------------------------------------------------------------

  /// Beeld van de pagina die nu uit de printer komt.
  ui.Image? jobImage;
  int jobSheet = 0;

  List<PageItem> get queue {
    final one = pages.where((p) => p.selected).toList();
    final all = [for (var i = 0; i < copies; i++) ...one];
    return reversed ? all.reversed.toList() : all;
  }

  /// Geschat papierverbruik in meter.
  double get metres {
    final fixed = paper.rows ?? 1600;
    var rows = 0.0;
    for (final p in queue) {
      rows += p.rows > 0 && p.thumbVersion == _paperStamp(p) ? p.rows : fixed;
      if (pause && !useLead) rows += tearMm * dotsPerMm;
    }
    return rows / dotsPerMm / 1000;
  }

  JobOptions get _options => JobOptions(
        density: density,
        pause: pause,
        autoContinue: autoContinue,
        tail: (tearMm * dotsPerMm).round(),
        useLead: useLead,
      );

  Future<void> _run(List<PageItem> q, PaperSetup setup, JobOptions o, {List<int>? densities}) {
    Future<(int, RasterResult)>? ahead;
    Future<(int, RasterResult)> make(int i) async => (i, await renderPage(q[i].source, q[i].look, setup));
    return engine.print(q.length, (i) async {
      final ready = ahead == null ? null : await ahead!.catchError((_) => make(i));
      final r = ready?.$1 == i ? ready!.$2 : (await make(i)).$2;
      ahead = i + 1 < q.length ? make(i + 1) : null;
      ahead?.ignore();
      jobImage = await imageFrom(r.half, r.previewW ~/ 2, r.rows ~/ 2);
      jobSheet++;
      notifyListeners();
      return PrintPage(r.bits, density: densities?[i]);
    }, o);
  }

  void printAll() {
    final q = queue;
    if (q.isEmpty || !engine.ready || (engine.job?.active ?? false)) return;
    jobImage = null;
    _run(q, paper, _options);
  }

  /// Eén strook met alle vijf de sterktes onder elkaar.
  void strengthTest() {
    if (!engine.ready || (engine.job?.active ?? false)) return;
    jobImage = null;
    final q = [
      for (var i = 0; i < 5; i++)
        PageItem(TestSource('Sterkte ${i + 1}'), look: const Look(fit: Fit.width)),
    ];
    _run(
      q,
      paper.copyWith(length: PaperLength.auto, cutLine: false),
      JobOptions(pause: false, tail: (tearMm * dotsPerMm).round()),
      densities: const [0, 1, 2, 3, 4],
    );
  }

  @override
  void dispose() {
    _debounce?.cancel();
    engine.dispose();
    super.dispose();
  }
}
