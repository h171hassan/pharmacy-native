// لقطات للتحقق إن لون الثيم بيغيّر شاشة كاملة + الأزرار، مش الهيدر بس.
@Tags(['golden'])
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/app/app_prefs.dart';
import 'package:pharmacy_native/app/theme.dart';
import 'package:pharmacy_native/features/dashboard/dashboard_screen.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/dashboard_repository.dart';
import 'package:pharmacy_native/widgets/common.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'dart:convert';

Future<void> _loadFonts() async {
  final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? '';
  final icons = '$home/sdk/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  for (final entry in {
    'Tajawal': ['assets/fonts/Tajawal-Regular.ttf', 'assets/fonts/Tajawal-Bold.ttf'],
    if (File(icons).existsSync()) 'MaterialIcons': [icons],
  }.entries) {
    final loader = FontLoader(entry.key);
    for (final path in entry.value) {
      final bytes = File(path).readAsBytesSync();
      loader.addFont(Future.value(ByteData.view(bytes.buffer)));
    }
    await loader.load();
  }
}

Widget _wrap(Widget child, {required PharmPalette palette}) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildPharmacyTheme(palette: palette),
      builder: (context, widget) => Directionality(
        textDirection: TextDirection.rtl,
        child: MediaQuery(
          data: const MediaQueryData(size: Size(360, 640)),
          child: widget ?? const SizedBox.shrink(),
        ),
      ),
      home: child,
    );

Map<String, dynamic> _dashboard() => {
      'ok': true,
      'dashboard': {
        'today': {'total': 1234.5, 'n': 7, 'cash': 900.0, 'card': 300.0, 'wallet': 34.5},
        'profit': 210.25,
        'stock': {'value': 55555.0, 'batches': 42},
        'alerts': {'expiry': 3, 'low': 5, 'chronic': 2, 'claims': 1},
        'week': [
          {'d': '2026-12-25', 'n': 7, 'total': 1234.5},
        ],
      },
    };

ApiClient _api() => ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'dev',
      tenantSlug: 't',
      httpClient: MockClient((r) async => http.Response(jsonEncode(_dashboard()), 200,
          headers: {'content-type': 'application/json; charset=utf-8'})),
    );

void main() {
  setUpAll(() async {
    await _loadFonts();
  });

  for (final paletteId in ['green', 'blue']) {
    testWidgets('لوحة المؤشرات بلون $paletteId', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final palette = PharmPalette.all.firstWhere((p) => p.id == paletteId);
      await tester.pumpWidget(_wrap(
        DashboardScreen(repository: DashboardRepository(api: _api())),
        palette: palette,
      ));
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 60));
        await tester.pump();
      });
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/theme_dashboard_$paletteId.png'),
      );
    });

    testWidgets('أزرار وشارات بلون $paletteId', (tester) async {
      tester.view.physicalSize = const Size(360, 400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final palette = PharmPalette.all.firstWhere((p) => p.id == paletteId);
      await tester.pumpWidget(_wrap(
        Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                PrimaryButton(label: 'حفظ', icon: Icons.save_outlined, onPressed: () {}),
                const SizedBox(height: 12),
                PharmCard(child: Text('كارت بلون الثيم')),
                const SizedBox(height: 12),
                const Wrap(spacing: 8, children: [
                  InfoPill(text: 'شارة', icon: Icons.check),
                  InfoPill(text: 'أخرى', filled: true),
                ]),
              ],
            ),
          ),
        ),
        palette: palette,
      ));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/theme_buttons_$paletteId.png'),
      );
    });
  }
}
