import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'model.dart';
import 'ui/home.dart';
import 'ui/theme.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  final m = AppModel(await SharedPreferences.getInstance());
  runApp(VelletjeApp(m));
  if (Platform.isAndroid) {
    // Bestanden die vanuit een andere app gedeeld worden.
    const files = MethodChannel('velletje/files');
    files.setMethodCallHandler((c) async {
      if (c.method == 'open') await m.addFiles((c.arguments as List).cast<String>());
    });
    await m.addFiles((await files.invokeListMethod<String>('take')) ?? const []);
  } else {
    await m.addFiles(args
        .where((a) => !a.startsWith('-'))
        .map((a) => a.startsWith('file://') ? Uri.parse(a).toFilePath() : a)
        .where((a) => File(a).existsSync()));
  }
}

class VelletjeApp extends StatelessWidget {
  const VelletjeApp(this.m, {super.key});
  final AppModel m;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: m,
        builder: (context, home) {
          final seed = accents[m.accent] ?? accents.values.first;
          return MaterialApp(
            title: 'Velletje',
            debugShowCheckedModeBanner: false,
            themeMode: m.theme,
            theme: buildTheme(seed, Brightness.light),
            darkTheme: buildTheme(seed, Brightness.dark),
            home: home,
          );
        },
        child: Home(m),
      );
}
