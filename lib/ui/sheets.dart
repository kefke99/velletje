import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../imaging/compose.dart';
import '../imaging/raster.dart';
import '../imaging/sources.dart';
import '../model.dart';
import '../printer/engine.dart';
import 'theme.dart';

Future<T?> glassDialog<T>(BuildContext context, Widget Function(BuildContext) child, {double width = 460}) => showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Sluiten',
      barrierColor: Colors.black.withValues(alpha: .28),
      transitionDuration: Duration(milliseconds: calm(context) ? 1 : 340),
      transitionBuilder: (context, a, _, c) {
        final t = CurvedAnimation(parent: a, curve: spring, reverseCurve: Curves.easeInCubic);
        return FadeTransition(
          opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
          child: ScaleTransition(scale: Tween(begin: .92, end: 1.0).animate(t), child: c),
        );
      },
      pageBuilder: (context, _, _) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: width),
              child: Glass(radius: 34, solid: true, child: SingleChildScrollView(padding: const EdgeInsets.all(24), child: child(context))),
            ),
          ),
        ),
      ),
    );

Future<void> pickFiles(AppModel m) async {
  final files = await openFiles(acceptedTypeGroups: [
    const XTypeGroup(
      label: 'PDF, afbeeldingen en tekst',
      extensions: ['pdf', 'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp', 'txt', 'md'],
      mimeTypes: ['application/pdf', 'image/*', 'text/plain'],
    ),
  ]);
  await m.addFiles(files.map((f) => f.path));
}

Future<void> newText(BuildContext context, AppModel m) async {
  final t = await showTextEditor(context, const TextSpec(''));
  if (t != null) m.addText(t);
}

void showAdd(BuildContext context, AppModel m) => glassDialog<void>(context, width: 420, (context) {
      Widget row(IconData i, String t, String s, VoidCallback f) => Press(
            onTap: () {
              Navigator.pop(context);
              f();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: ShapeDecoration(color: Theme.of(context).colorScheme.primaryContainer, shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(16))),
                  child: Icon(i),
                ),
                const SizedBox(width: 14),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(t, style: Theme.of(context).textTheme.titleMedium), Text(s, style: Theme.of(context).textTheme.bodySmall)])),
              ]),
            ),
          );
      final root = Navigator.of(context, rootNavigator: true).context;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Toevoegen', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        row(Icons.folder_open_rounded, 'Bestand', 'PDF, foto of tekstbestand', () => pickFiles(m)),
        row(Icons.notes_rounded, 'Tekst', 'Zelf iets typen', () => newText(root, m)),
        row(Icons.qr_code_2_rounded, 'QR-code', 'Link of wifi-gegevens', () => showQr(root, m)),
        row(Icons.straighten_rounded, 'Proefstrook', 'Liniaal en grijstinten om te controleren', () => m.addSource(TestSource('Proefstrook'), look: const Look(fit: Fit.width))),
      ]);
    });

Future<TextSpec?> showTextEditor(BuildContext context, TextSpec first) {
  final c = TextEditingController(text: first.text);
  var s = first;
  return glassDialog<TextSpec>(
    context,
    width: 640,
    (context) => StatefulBuilder(
      builder: (context, set) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text('Tekst', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 14),
        TextField(
          controller: c,
          autofocus: true,
          minLines: 7,
          maxLines: 13,
          textAlign: s.align,
          style: TextStyle(fontFamily: s.face.family, fontWeight: s.bold ? FontWeight.w700 : FontWeight.w500, fontSize: (s.size * 1.25).clamp(13, 40), height: 1.38),
          decoration: const InputDecoration(hintText: 'Typ of plak hier je tekst'),
        ),
        const SizedBox(height: 14),
        Segments<TextFace>(values: TextFace.values, value: s.face, label: (f) => f.label, onChanged: (f) => set(() => s = s.copyWith(face: f))),
        const SizedBox(height: 12),
        Row(children: [
          RoundIcon(Icons.format_bold_rounded, tip: 'Vet', on: s.bold, onTap: () => set(() => s = s.copyWith(bold: !s.bold))),
          const SizedBox(width: 6),
          for (final (a, i, t) in [
            (TextAlign.left, Icons.format_align_left_rounded, 'Links'),
            (TextAlign.center, Icons.format_align_center_rounded, 'Midden'),
            (TextAlign.right, Icons.format_align_right_rounded, 'Rechts'),
          ])
            Padding(padding: const EdgeInsets.only(right: 6), child: RoundIcon(i, tip: t, on: s.align == a, onTap: () => set(() => s = s.copyWith(align: a)))),
          Expanded(child: Slider(value: s.size, min: 6, max: 96, label: 'Lettergrootte', onChanged: (v) => set(() => s = s.copyWith(size: v.roundToDouble())))),
          SizedBox(width: 48, child: Text('${s.size.round()} pt', textAlign: TextAlign.right)),
        ]),
        const SizedBox(height: 18),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuleren')),
          const SizedBox(width: 8),
          FilledButton(onPressed: () => c.text.trim().isEmpty ? null : Navigator.pop(context, s.copyWith(text: c.text)), child: Text(first.text.isEmpty ? 'Toevoegen' : 'Bewaren')),
        ]),
      ]),
    ),
  );
}

void showQr(BuildContext context, AppModel m) {
  final link = TextEditingController(), name = TextEditingController(), pass = TextEditingController(), cap = TextEditingController();
  var wifi = false;
  glassDialog<void>(
    context,
    (context) => StatefulBuilder(
      builder: (context, set) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text('QR-code', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 14),
        Segments<bool>(values: const [false, true], value: wifi, label: (v) => v ? 'Wifi' : 'Link of tekst', onChanged: (v) => set(() => wifi = v)),
        const SizedBox(height: 12),
        if (!wifi) TextField(controller: link, autofocus: true, decoration: const InputDecoration(labelText: 'Link of tekst')),
        if (wifi) ...[
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Naam van het netwerk')),
          const SizedBox(height: 10),
          TextField(controller: pass, decoration: const InputDecoration(labelText: 'Wachtwoord')),
        ],
        const SizedBox(height: 10),
        TextField(controller: cap, decoration: const InputDecoration(labelText: 'Tekst eronder (mag leeg)')),
        const SizedBox(height: 18),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuleren')),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: () {
              final data = wifi ? (name.text.isEmpty ? '' : QrSource.wifi(name.text, pass.text)) : link.text.trim();
              if (data.isEmpty || data.length > 1500) return;
              Navigator.pop(context);
              m.addSource(QrSource(data, cap.text.trim()), look: const Look(scale: .6, dither: Dither.sharp));
            },
            child: const Text('Toevoegen'),
          ),
        ]),
      ]),
    ),
  );
}

void showPoster(BuildContext context, AppModel m) => glassDialog<void>(
      context,
      width: 400,
      (context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text('Poster maken', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 6),
        Text('Verdeelt het beeld over stroken die je naast elkaar plakt.', style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 16),
        for (final n in [2, 3, 4])
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: FilledButton.tonal(
              onPressed: () {
                Navigator.pop(context);
                m.poster(n);
              },
              child: Text('$n stroken, ${(m.paper.contentW * n / 80).round()} cm breed'),
            ),
          ),
      ]),
    );

void confirmStrengthTest(BuildContext context, AppModel m) => glassDialog<void>(
      context,
      width: 400,
      (context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text('Sterktes vergelijken', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 6),
        Text('Print alle vijf de sterktes onder elkaar, zodat je de mooiste kiest. Kost ongeveer 40 cm papier.', style: Theme.of(context).textTheme.bodyMedium),
        const SizedBox(height: 18),
        FilledButton(
          onPressed: m.engine.ready
              ? () {
                  Navigator.pop(context);
                  m.strengthTest();
                }
              : null,
          child: Text(m.engine.ready ? 'Test printen' : 'Printer niet verbonden'),
        ),
      ]),
    );

void showPrinter(BuildContext context, AppModel m) => glassDialog<void>(
      context,
      width: 460,
      (context) => ListenableBuilder(
        listenable: m,
        builder: (context, _) => ListenableBuilder(
          listenable: m.engine,
          builder: (context, _) {
            final e = m.engine;
            final t = Theme.of(context).textTheme;
            final cs = Theme.of(context).colorScheme;
            Widget fact(String k, String v) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(children: [Expanded(child: Text(k, style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant))), Text(v, style: t.titleMedium)]));
            final (title, help) = linkText(e);
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Text(title, style: t.titleLarge),
              const SizedBox(height: 4),
              Text(help, style: t.bodySmall),
              const SizedBox(height: 14),
              if (e.ready) ...[
                if (e.battery case final b?) fact('Batterij', '$b%${e.charging ? ', laadt op' : ''}'),
                fact('Status', e.fault?.title ?? 'Klaar om te printen'),
                if (e.firmware.isNotEmpty) fact('Firmware', e.firmware),
                const SizedBox(height: 8),
                Text('Zet zichzelf uit na', style: t.titleMedium),
                const SizedBox(height: 8),
                Segments<int>(values: const [10, 20, 30, 60, 120], value: e.autoOff ?? -1, label: (v) => '$v min', onChanged: e.setAutoOff),
                const SizedBox(height: 14),
                FilledButton.tonal(onPressed: e.disconnect, child: const Text('Verbinding verbreken')),
              ] else ...[
                for (final f in e.found.values)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: FilledButton.tonalIcon(
                      onPressed: f.supported && e.state != LinkState.connecting ? () => e.connect(f) : null,
                      icon: const Icon(Icons.print_rounded),
                      label: Text(f.supported ? 'Fichero ${f.model}' : 'Fichero ${f.model}: ander model'),
                    ),
                  ),
                FilledButton.icon(onPressed: e.search, icon: const Icon(Icons.search_rounded), label: const Text('Opnieuw zoeken')),
              ],
              const Divider(height: 34),
              Text('Uiterlijk', style: t.titleMedium),
              const SizedBox(height: 10),
              Segments<ThemeMode>(
                  values: ThemeMode.values,
                  value: m.theme,
                  label: (v) => const {ThemeMode.system: 'Systeem', ThemeMode.light: 'Licht', ThemeMode.dark: 'Donker'}[v]!,
                  onChanged: (v) => m.set(() => m.theme = v)),
              const SizedBox(height: 14),
              Row(children: [
                for (final a in accents.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Tooltip(
                      message: a.key,
                      child: Press(
                        label: 'Kleur ${a.key}',
                        selected: m.accent == a.key,
                        scale: .85,
                        onTap: () => m.set(() => m.accent = a.key),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 240),
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(color: a.value, shape: BoxShape.circle),
                          child: m.accent == a.key ? const Icon(Icons.check_rounded, color: Colors.white) : null,
                        ),
                      ),
                    ),
                  ),
              ]),
              const Divider(height: 34),
              MergeSemantics(
                child: Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Oefenen zonder printer', style: t.titleMedium), Text('Doet alsof er een printer verbonden is.', style: t.bodySmall)])),
                  Switch(value: m.demo, onChanged: m.setDemo),
                ]),
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: e.log.join('\n')));
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Logboek gekopieerd')));
                },
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: const Text('Logboek kopiëren'),
              ),
            ]);
          },
        ),
      ),
    );

(String, String) linkText(PrinterEngine e) => switch (e.state) {
      LinkState.off => ('Bluetooth staat uit', 'Zet bluetooth aan op dit apparaat.'),
      LinkState.denied => ('Geen toegang tot bluetooth', 'Geef Velletje toestemming voor apparaten in de buurt.'),
      LinkState.paused => ('Niet verbonden', 'Zoek opnieuw om te verbinden.'),
      LinkState.searching => ('Printer zoeken', e.connectError != null ? 'Verbinden lukte niet: ${e.connectError}' : 'Zet de printer aan en sluit de Fichero-app op je telefoon of tablet.'),
      LinkState.connecting => ('Verbinden', 'Een paar seconden geduld.'),
      LinkState.ready => ('Fichero ${e.current?.model ?? ''}', 'Verbonden via bluetooth.'),
    };
