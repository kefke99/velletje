import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'link.dart';
import 'protocol.dart';

enum LinkState { off, denied, paused, searching, connecting, ready }

class Found {
  Found(this.id, this.name);
  final String id, name;
  String get model => modelOf(name);
  bool get supported => model == '6181' || model == 'DEMO';
}

/// Eén pagina, klaar voor de printkop.
class PrintPage {
  PrintPage(this.bits, {this.density});
  final Uint8List bits;

  /// Eigen sterkte, bijvoorbeeld voor de sterktetest.
  final int? density;
}

class JobOptions {
  const JobOptions({
    this.density = 2,
    this.pause = true,
    this.autoContinue = 0,
    this.tail = tearRows,
    this.useLead = true,
  });
  final int density;

  /// Na elke pagina wachten tot je gescheurd hebt.
  final bool pause;

  /// Seconden tot de volgende pagina vanzelf start. 0 = altijd op jou wachten.
  final int autoContinue;
  final int tail;
  final bool useLead;
}

enum JobPhase { preparing, printing, finishing, waiting, error, done, stopped }

enum _Answer { next, again, stop }

class Job {
  Job(this.total);
  final int total;
  int page = 0;
  double progress = 0;
  JobPhase phase = JobPhase.preparing;
  Fault? fault;
  String? message;
  bool stopping = false;

  /// Resterende seconden bij automatisch doorgaan.
  int? countdown;
  bool get active => phase != JobPhase.done && phase != JobPhase.stopped;
}

/// Bezit de printer: zoeken, verbinden en printen, één opdracht tegelijk.
class PrinterEngine extends ChangeNotifier {
  PrinterEngine(this._link, {this.preferred});

  final Link _link;

  /// Laatst gebruikte printer.
  String? preferred;

  LinkState state = LinkState.searching;
  final found = <String, Found>{};
  Found? current;
  String firmware = '';
  int? battery;
  bool charging = false;
  Fault? fault;
  int? autoOff;
  String? connectError;
  Job? job;
  final log = <String>[];

  StreamSubscription? _sub;
  Timer? _tick;
  final _replies = <List<int>>[];
  Completer<void>? _wake;
  int _credits = 0, _packet = 185, _maxWrite = 185, _epoch = 0;
  bool _landed = false, _radio = false, _wantOff = false, _disposed = false;
  Future<void> _queue = Future.value();
  Completer<_Answer>? _answer;
  DateTime _nextTry = DateTime(0);
  DateTime _lastPoll = DateTime(0);

  bool get ready => state == LinkState.ready;

  Future<void> start() async {
    _sub = _link.events.listen(_on);
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _steer());
    try {
      await _link.start();
    } catch (e) {
      _note('Bluetooth start mislukt: $e');
      state = LinkState.off;
      _changed();
    }
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  void _note(String s) {
    final t = DateTime.now().toIso8601String().substring(11, 23);
    log.add('$t  $s');
    if (log.length > 600) log.removeRange(0, 100);
  }

  static String _hex(List<int> b) =>
      b.take(16).map((v) => v.toRadixString(16).padLeft(2, '0')).join(' ') + (b.length > 16 ? ' … (${b.length})' : '');

  void _signal() {
    final w = _wake;
    _wake = null;
    w?.complete();
  }

  /// Wacht tot er iets binnenkomt, hooguit [d].
  Future<void> _event(Duration d) {
    if (d <= Duration.zero) return Future.value();
    return (_wake ??= Completer<void>()).future.timeout(d, onTimeout: () {});
  }

  void _on(LinkEvent e) {
    switch (e) {
      case RadioEvent(:final on, :final denied):
        _note('Bluetooth ${on ? 'aan' : denied ? 'geweigerd' : 'uit'}');
        _radio = on;
        if (!on) {
          _lost(denied ? LinkState.denied : LinkState.off);
          found.clear();
        } else if (state == LinkState.off || state == LinkState.denied || state == LinkState.searching) {
          state = LinkState.searching;
          _link.scan(true);
        }
      case FoundEvent(:final id, :final name):
        if (!found.containsKey(id)) _note('Gevonden: $name');
        found[id] = Found(id, name);
        _steer();
      case LostEvent():
        if (state == LinkState.ready || state == LinkState.connecting) {
          _note('Verbinding weg');
          _lost(_wantOff ? LinkState.paused : LinkState.searching);
          if (!_wantOff) _link.scan(true);
        }
      case FlowEvent(:final bytes):
        final f = decodeFlow(bytes);
        _credits += f.credits;
        if (f.packet case final p?) {
          _note('Pakketgrootte $p');
          _packet = min(max(p, 20), _maxWrite);
        }
        _signal();
        return;
      case ReplyEvent(:final bytes):
        _note('← ${_hex(bytes)}');
        if (bytes.length == 2 && bytes[0] == 0xFE) {
          _landed = true;
        } else {
          if (faultFrame(bytes) case final f? when _credible(f)) fault = f;
          _replies.add(bytes);
        }
        _signal();
    }
    _changed();
  }

  /// Zwarte vlakken laten de spanning even zakken: alleen de gemeten lading telt.
  bool _credible(Fault f) => f != Fault.battery || (battery ?? 100) <= 15;

  void _lost(LinkState to) {
    _epoch++;
    state = to;
    battery = null;
    fault = null;
    current = null;
    _credits = 0;
    _signal();
  }

  void _steer() {
    if (!_radio || _disposed) return;
    if (state == LinkState.searching && DateTime.now().isAfter(_nextTry)) {
      final usable = found.values.where((f) => f.supported).toList();
      final pick = usable.where((f) => f.id == preferred).firstOrNull ?? (usable.length == 1 ? usable.first : null);
      if (pick != null) {
        connect(pick);
      } else {
        _link.scan(true);
      }
    }
    // Af en toe vragen houdt de batterijstand bij en de printer wakker.
    final idle = job == null || !job!.active || job!.phase == JobPhase.waiting || job!.phase == JobPhase.error;
    if (ready && idle && DateTime.now().difference(_lastPoll).inSeconds >= 20) refresh();
  }

  Future<void> connect(Found f) async {
    if (state == LinkState.connecting) return;
    _wantOff = false;
    state = LinkState.connecting;
    current = f;
    connectError = null;
    _credits = 0;
    _packet = _maxWrite = 185;
    _changed();
    try {
      await _link.scan(false);
      final max = await _link.connect(f.id);
      _maxWrite = max;
      _packet = min(_packet, max);
      _note('Verbonden met ${f.name}, schrijfgrootte $max');
      state = LinkState.ready;
      preferred = f.id;
      _changed();
      await _exclusive(_identify);
    } catch (e) {
      _note('Verbinden mislukt: $e');
      connectError = '$e'.replaceFirst('Bad state: ', '');
      _nextTry = DateTime.now().add(const Duration(seconds: 4));
      try {
        await _link.disconnect();
      } catch (_) {}
      if (_radio) _lost(LinkState.searching);
      found.remove(f.id);
      _changed();
    }
  }

  Future<void> disconnect() async {
    _wantOff = true;
    await _link.disconnect();
    _lost(LinkState.paused);
    _changed();
  }

  void search() {
    _wantOff = false;
    if (state == LinkState.paused) state = LinkState.searching;
    _nextTry = DateTime(0);
    found.clear();
    _link.scan(true);
    _changed();
  }

  // --- Opdrachten -----------------------------------------------------------

  Future<T> _exclusive<T>(Future<T> Function() run) {
    final done = _queue.then((_) => run());
    _queue = done.then((_) {}, onError: (_) {});
    return done;
  }

  void _alive(int epoch) {
    if (epoch != _epoch || !ready) throw const PrinterFault(Fault.lost);
  }

  Future<void> _send(Uint8List data, Duration patience, {void Function(int sent)? onSent}) async {
    final epoch = _epoch;
    var at = 0;
    while (at < data.length) {
      final limit = DateTime.now().add(patience);
      while (_credits <= 0) {
        _alive(epoch);
        final left = limit.difference(DateTime.now());
        if (left <= Duration.zero) throw PrinterFault(fault ?? Fault.silent);
        await _event(left);
      }
      _alive(epoch);
      final end = min(at + _packet, data.length);
      _credits--;
      try {
        await _link.write(Uint8List.sublistView(data, at, end));
      } catch (e) {
        _note('Schrijven mislukt: $e');
        throw const PrinterFault(Fault.lost);
      }
      at = end;
      onSent?.call(at);
    }
  }

  Future<void> _command(List<int> b) {
    _note('→ ${_hex(b)}');
    return _send(Uint8List.fromList(b), const Duration(seconds: 5));
  }

  Future<List<int>?> _reply(Duration wait) async {
    final epoch = _epoch;
    final limit = DateTime.now().add(wait);
    while (true) {
      if (_replies.isNotEmpty) return _replies.removeAt(0);
      _alive(epoch);
      final left = limit.difference(DateTime.now());
      if (left <= Duration.zero) return null;
      await _event(left);
    }
  }

  Future<List<int>?> _ask(List<int> b, int ms) async {
    _replies.clear();
    await _command(b);
    return _reply(Duration(milliseconds: ms));
  }

  Future<void> _identify() async {
    if (await _ask(Cmd.model, 1000) case final r?) {
      firmware = String.fromCharCodes(r.where((c) => c > 31 && c < 127)).trim();
    }
    if (await _ask(Cmd.getAutoOff, 1000) case [final hi, final lo, ...]) autoOff = hi << 8 | lo;
    await _refresh();
  }

  Future<void> _refresh() async {
    _lastPoll = DateTime.now();
    if (await _ask(Cmd.battery, 1000) case [0, final n] when n > 0 && n <= 100) battery = n;
    if (await _ask(Cmd.status, 1000) case [final b]) {
      final s = decodeStatus(b);
      fault = s.fault != null && _credible(s.fault!) ? s.fault : null;
      charging = s.charging;
    }
    _changed();
  }

  Future<void> refresh() async {
    _lastPoll = DateTime.now();
    try {
      await _exclusive(_refresh);
    } on PrinterFault catch (_) {}
  }

  Future<void> setAutoOff(int minutes) => _exclusive(() async {
        final r = await _ask(Cmd.autoOff(minutes), 1500);
        if (r != null && isDone(r)) autoOff = minutes;
        _changed();
      }).catchError((_) {});

  // --- Printen --------------------------------------------------------------

  /// Print [total] pagina's. [page] levert elke pagina pas als die nodig is.
  Future<void> print(int total, Future<PrintPage> Function(int) page, JobOptions o) async {
    if (job?.active ?? false) return;
    final j = job = Job(total);
    _changed();
    // Er steekt al papier uit de printer tot aan de scheurrand.
    var torn = true;
    var i = 0;
    while (i < total) {
      j
        ..page = i
        ..progress = 0
        ..fault = null
        ..message = null
        ..phase = JobPhase.preparing;
      _changed();
      final last = i == total - 1;
      try {
        final data = await page(i);
        if (j.stopping) break;
        final cut = o.pause || last;
        await _exclusive(() => _printPage(j, data, o, tail: cut ? o.tail : 0, lead: torn && o.useLead ? o.tail : 0));
        torn = cut;
      } on PrinterFault catch (e) {
        _note('Fout: ${e.fault.title}');
        if (await _halt(j, e.fault, null) == _Answer.stop) break;
        torn = true;
        continue;
      } catch (e) {
        _note('Fout: $e');
        if (await _halt(j, null, '$e') == _Answer.stop) break;
        continue;
      }
      if (j.stopping) break;
      if (o.pause && !last) {
        final a = await _pause(j, o.autoContinue);
        if (a == _Answer.stop) break;
        if (a == _Answer.again) continue;
      }
      i++;
    }
    j.phase = i >= total ? JobPhase.done : JobPhase.stopped;
    _changed();
    unawaited(refresh());
  }

  Future<_Answer> _halt(Job j, Fault? f, String? message) {
    if (j.stopping) return Future.value(_Answer.stop);
    j
      ..phase = JobPhase.error
      ..fault = f
      ..message = message;
    final a = _answer = Completer<_Answer>();
    _changed();
    return a.future;
  }

  Future<_Answer> _pause(Job j, int seconds) async {
    j.phase = JobPhase.waiting;
    final a = _answer = Completer<_Answer>();
    Timer? t;
    if (seconds > 0) {
      j.countdown = seconds;
      t = Timer.periodic(const Duration(seconds: 1), (_) {
        j.countdown = j.countdown! - 1;
        if (j.countdown! <= 0 && !a.isCompleted) a.complete(_Answer.next);
        _changed();
      });
    }
    _changed();
    final r = await a.future;
    t?.cancel();
    j.countdown = null;
    return r;
  }

  void _give(_Answer a) {
    final c = _answer;
    if (c != null && !c.isCompleted) c.complete(a);
  }

  /// Volgende pagina, of na een fout: dezelfde pagina opnieuw.
  void next() => _give(_Answer.next);
  void again() => _give(_Answer.again);

  void stop() {
    final j = job;
    if (j == null || !j.active) return;
    j.stopping = true;
    _give(_Answer.stop);
    _changed();
  }

  void clearJob() {
    if (job?.active ?? false) return;
    job = null;
    _changed();
  }

  Future<void> _printPage(Job j, PrintPage page, JobOptions o, {required int tail, required int lead}) async {
    if (!ready) throw const PrinterFault(Fault.lost);
    await _refresh();
    if (fault case final f? when f != Fault.battery) throw PrinterFault(f);
    await _ask(Cmd.density(page.density ?? o.density), 1500);
    await _ask(Cmd.enable, 600);
    await _command(Cmd.wake);
    await _ask(Cmd.paperRoll, 600);

    final data = rasterBlock(page.bits, tail: tail, lead: lead);
    _replies.clear();
    _landed = false;
    j.phase = JobPhase.printing;
    _note('→ beeld ${data.length} bytes');
    var shown = 0.0;
    await _send(data, const Duration(seconds: 60), onSent: (n) {
      // De printer verwacht alle aangekondigde regels: een gestopte pagina eindigt wit.
      if (j.stopping && n < data.length) data.fillRange(max(n, 8), data.length, 0);
      j.progress = n / data.length;
      if (j.progress - shown > 0.004) {
        shown = j.progress;
        _changed();
      }
    });
    j
      ..progress = 1
      ..phase = JobPhase.finishing;
    _changed();
    _replies.clear();
    await _command(Cmd.stop);
    await _settle();
  }

  /// Wacht tot het papier stilstaat.
  Future<void> _settle() async {
    final limit = DateTime.now().add(const Duration(seconds: 120));
    var idle = 0;
    while (DateTime.now().isBefore(limit)) {
      final turn = DateTime.now().add(const Duration(milliseconds: 500));
      while (true) {
        final r = await _reply(turn.difference(DateTime.now()));
        if (r == null) break;
        if (isDone(r)) return;
        final f = faultFrame(r) ?? (r.length == 1 ? decodeStatus(r[0]).fault : null);
        if (f != null && _credible(f)) throw PrinterFault(f);
        if (r.length == 1) decodeStatus(r[0]).busy ? idle = 0 : idle++;
      }
      if (_landed || idle >= 2) return;
      await _command(Cmd.status);
    }
    throw const PrinterFault(Fault.silent);
  }

  @override
  void dispose() {
    _disposed = true;
    _tick?.cancel();
    _sub?.cancel();
    _link.dispose();
    super.dispose();
  }
}
