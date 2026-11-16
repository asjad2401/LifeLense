// Renders the main screens with the real fonts and saves screenshots to
// test/goldens/ (run with --update-goldens to refresh them). Used to check
// the layout in English and Urdu without a device.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vision_assist/core/i18n.dart';
import 'package:vision_assist/shell/app_controller.dart';
import 'package:vision_assist/shell/home_screen.dart';
import 'package:vision_assist/shell/settings_screen.dart';
import 'package:vision_assist/shell/theme.dart';

/// Controller that skips platform start-up (camera, database, speech).
class _FakeController extends AppController {
  _FakeController(AppPhase p) {
    phase = p;
  }
  @override
  Future<void> start() async {}
}

Future<void> _loadFonts() async {
  Future<void> load(String family, String asset) async {
    final l = FontLoader(family)..addFont(rootBundle.load(asset));
    await l.load();
  }

  await load('Figtree', 'assets/fonts/Figtree.ttf');
  await load('NotoNastaliqUrdu', 'assets/fonts/NotoNastaliqUrdu.ttf');
  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  final icons = File('$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (icons.existsSync()) {
    final bytes = icons.readAsBytesSync();
    final l = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.view(bytes.buffer)));
    await l.load();
  }
}

Widget _app(Widget home) => MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(), home: home);

void main() {
  setUpAll(_loadFonts);
  tearDown(() => L10n.lang = AppLang.en);

  Future<void> shoot(WidgetTester t, Widget w, String name) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app(w));
    await t.pump(const Duration(milliseconds: 400));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
  }

  for (final lang in AppLang.values) {
    final tag = lang == AppLang.ur ? 'ur' : 'en';

    testWidgets('home ($tag)', (t) async {
      L10n.lang = lang;
      final c = _FakeController(AppPhase.ready);
      c.index = 1; // obstacle alerts
      c.active.status = lang == AppLang.ur ? 'کرسی سامنے، تقریباً ایک میٹر دور' : 'Chair ahead, about 1 meter away';
      c.caption = lang == AppLang.ur ? 'رکیں۔ کرسی سامنے، تقریباً ایک میٹر دور' : 'Stop. Chair ahead, about 1 meter away';
      await shoot(t, HomeScreen(controller: c), 'home_$tag');
    });

    testWidgets('home, emergency ($tag)', (t) async {
      L10n.lang = lang;
      final c = _FakeController(AppPhase.ready);
      c.index = 9;
      await shoot(t, HomeScreen(controller: c), 'emergency_$tag');
    });

    testWidgets('permissions ($tag)', (t) async {
      L10n.lang = lang;
      await shoot(t, HomeScreen(controller: _FakeController(AppPhase.permissions)), 'permissions_$tag');
    });

    testWidgets('settings ($tag)', (t) async {
      L10n.lang = lang;
      await shoot(t, SettingsScreen(controller: _FakeController(AppPhase.ready)), 'settings_$tag');
    });
  }

  testWidgets('language choice', (t) async {
    await shoot(t, HomeScreen(controller: _FakeController(AppPhase.language)), 'language');
  });
}
