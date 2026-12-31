import 'dart:async';
import 'dart:typed_data';

import 'package:dbus/dbus.dart';

import 'link.dart';

const _bluez = 'org.bluez';
const _adapter = 'org.bluez.Adapter1';
const _device = 'org.bluez.Device1';
const _char = 'org.bluez.GattCharacteristic1';
const _props = 'org.freedesktop.DBus.Properties';

/// Linux: praat rechtstreeks met BlueZ.
///
/// Elke melding wordt uit het signaal zelf gelezen. Een bibliotheek die alleen de laatste
/// waarde bewaart, kan bij snelle meldingen een vrijgave van de printer missen.
class LinuxLink implements Link {
  LinuxLink({DBusClient? bus}) : _bus = bus ?? DBusClient.system();

  final DBusClient _bus;
  final _events = StreamController<LinkEvent>.broadcast(sync: true);
  final _subs = <StreamSubscription>[];
  final _names = <String, String>{};
  Timer? _retry;
  DBusObjectPath? _radio;
  String? _current;
  DBusRemoteObject? _write;
  String? _replyPath, _flowPath;
  bool _powered = false, _scanning = false;
  Completer<void>? _resolved;

  @override
  Stream<LinkEvent> get events => _events.stream;

  DBusRemoteObject _object(DBusObjectPath path) => DBusRemoteObject(_bus, name: _bluez, path: path);

  Future<Map<DBusObjectPath, Map<String, Map<String, DBusValue>>>> _tree() =>
      DBusRemoteObjectManager(_bus, name: _bluez, path: DBusObjectPath('/')).getManagedObjects();

  @override
  Future<void> start() async {
    _subs.add(DBusSignalStream(_bus, sender: _bluez, interface: _props, name: 'PropertiesChanged').listen(_changed));
    _subs.add(DBusSignalStream(_bus,
            sender: _bluez, interface: 'org.freedesktop.DBus.ObjectManager', name: 'InterfacesAdded')
        .listen((s) {
      final path = s.values[0].asObjectPath();
      final faces = s.values[1].asDict().map((k, v) => MapEntry(k.asString(), v.asStringVariantDict()));
      if (faces[_device] case final d?) _heard(path.value, d, true);
      if (faces.containsKey(_adapter)) _findRadio();
    }));
    await _findRadio();
  }

  Future<void> _findRadio() async {
    _retry?.cancel();
    try {
      for (final e in (await _tree()).entries) {
        final a = e.value[_adapter];
        if (a == null) continue;
        _radio = e.key;
        _power(a['Powered']?.asBoolean() ?? false);
        return;
      }
    } catch (_) {
      // Bluetoothdienst draait (nog) niet.
    }
    _radio = null;
    _power(false);
    _retry = Timer(const Duration(seconds: 5), _findRadio);
  }

  void _power(bool on) {
    _powered = on;
    if (!on) _scanning = false;
    _events.add(RadioEvent(on));
  }

  void _heard(String path, Map<String, DBusValue> d, bool near) {
    final name = d['Name'] ?? d['Alias'];
    if (name != null) _names[path] = name.asString();
    final known = _names[path];
    if (near && known != null && isOurs(known)) _events.add(FoundEvent(path, known));
  }

  void _changed(DBusSignal s) {
    final path = s.path.value;
    final face = s.values[0].asString();
    final values = s.values[1].asStringVariantDict();
    if (face == _char) {
      final v = values['Value'];
      if (v == null) return;
      final bytes = v.asByteArray().toList();
      if (path == _flowPath) _events.add(FlowEvent(bytes));
      if (path == _replyPath) _events.add(ReplyEvent(bytes));
    } else if (face == _device) {
      _heard(path, values, values.containsKey('RSSI'));
      if (path != _current) return;
      if (values['ServicesResolved']?.asBoolean() == true && !(_resolved?.isCompleted ?? true)) _resolved!.complete();
      if (values['Connected']?.asBoolean() == false) _drop();
    } else if (face == _adapter && path == _radio?.value) {
      if (values['Powered'] case final p?) {
        if (!p.asBoolean()) _drop();
        _power(p.asBoolean());
      }
    }
  }

  void _drop() {
    final had = _current != null;
    _current = null;
    _write = null;
    _replyPath = _flowPath = null;
    if (!(_resolved?.isCompleted ?? true)) _resolved!.completeError(StateError('Verbinding verbroken'));
    if (had) _events.add(LostEvent());
  }

  @override
  Future<void> scan(bool on) async {
    final radio = _radio;
    if (radio == null || !_powered || on == _scanning) return;
    final a = _object(radio);
    _scanning = on;
    try {
      if (on) {
        // Alleen Bluetooth LE: anders kiest BlueZ soms de klassieke kant van de printer.
        await a.callMethod(
            _adapter, 'SetDiscoveryFilter', [DBusDict.stringVariant({'Transport': const DBusString('le')})]);
        await a.callMethod(_adapter, 'StartDiscovery', []);
        for (final e in (await _tree()).entries) {
          final d = e.value[_device];
          if (d != null) _heard(e.key.value, d, d.containsKey('RSSI') || d['Connected']?.asBoolean() == true);
        }
      } else {
        await a.callMethod(_adapter, 'StopDiscovery', []);
      }
    } on DBusMethodResponseException {
      // Zoeken liep al, of was al gestopt.
    }
  }

  @override
  Future<int> connect(String id) async {
    _current = id;
    final resolved = _resolved = Completer<void>();
    unawaited(resolved.future.catchError((_) {}));
    final device = _object(DBusObjectPath(id));
    await device.callMethod(_device, 'Connect', []).timeout(const Duration(seconds: 25));
    if ((await device.getProperty(_device, 'ServicesResolved')).asBoolean() && !resolved.isCompleted) {
      resolved.complete();
    }
    await resolved.future.timeout(const Duration(seconds: 15));

    DBusObjectPath? write, reply, flow;
    int? mtu;
    for (final e in (await _tree()).entries) {
      final c = e.value[_char];
      if (c == null || !e.key.value.startsWith('$id/')) continue;
      switch (c['UUID']?.asString().toLowerCase()) {
        case writeUuid:
          write = e.key;
          mtu = c['MTU']?.asUint16();
        case replyUuid:
          reply = e.key;
        case flowUuid:
          flow = e.key;
      }
    }
    if (write == null || reply == null || flow == null) {
      throw StateError('Dit is geen ondersteunde Fichero A4-printer');
    }
    // Eerst luisteren: de printer geeft de eerste pakketten meteen vrij.
    _replyPath = reply.value;
    _flowPath = flow.value;
    await _object(reply).callMethod(_char, 'StartNotify', []);
    await _object(flow).callMethod(_char, 'StartNotify', []);
    if (_current != id) throw StateError('Verbinding verbroken');
    _write = _object(write);
    return ((mtu ?? 188) - 3).clamp(20, 512);
  }

  @override
  Future<void> write(Uint8List bytes) async {
    final w = _write;
    if (w == null) throw StateError('Niet verbonden');
    await w.callMethod(
      _char,
      'WriteValue',
      [DBusArray.byte(bytes), DBusDict.stringVariant({'type': const DBusString('command')})],
      replySignature: DBusSignature(''),
    );
  }

  @override
  Future<void> disconnect() async {
    final id = _current;
    _drop();
    if (id == null) return;
    try {
      await _object(DBusObjectPath(id)).callMethod(_device, 'Disconnect', []);
    } catch (_) {}
  }

  @override
  Future<void> dispose() async {
    _retry?.cancel();
    await scan(false);
    await disconnect();
    for (final s in _subs) {
      await s.cancel();
    }
    await _bus.close();
  }
}
