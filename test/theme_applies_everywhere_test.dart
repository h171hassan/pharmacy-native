import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/app/app_prefs.dart';
import 'package:pharmacy_native/app/theme.dart';
import 'package:pharmacy_native/widgets/common.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// زر + كارت + شارة بنفس الشكل، عشان نقيس إن اللون جاي من الثيم مش من ثابت.
Widget _probe() => Scaffold(
      body: Column(
        children: [
          PrimaryButton(label: 'حفظ', onPressed: () {}),
          PharmCard(child: const Text('كارت')),
          const InfoPill(text: 'شارة'),
          const Icon(Icons.verified, key: ValueKey('icon')),
        ],
      ),
    );

/// لون الثيم الفعلي اللي بيوصل للعناصر (الأزرار بتاخده من filledButtonTheme).
Color _themePrimary(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(PrimaryButton))).colorScheme.primary;

/// لون الشارة: لازم يكون لون الثيم بشفافية 10% (مش ثابت).
Color _pillColor(WidgetTester tester) {
  final container = tester.widget<Container>(
    find.descendant(of: find.byType(InfoPill), matching: find.byType(Container)).first,
  );
  final decoration = container.decoration! as BoxDecoration;
  return decoration.color!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('لون الثيم بيغيّر الأزرار والكروت والشارات مش الهيدر بس', (tester) async {
    SharedPreferences.setMockInitialValues({'app_palette': 'green'});
    final prefs = await AppPrefs.load();
    expect(prefs.palette.id, 'green');

    Future<Color> colorFor(PharmPalette palette) async {
      await tester.pumpWidget(MaterialApp(
        theme: buildPharmacyTheme(palette: palette),
        home: _probe(),
      ));
      await tester.pumpAndSettle();
      return _themePrimary(tester);
    }

    final greenPal = PharmPalette.all.firstWhere((p) => p.id == 'green');
    final bluePal = PharmPalette.all.firstWhere((p) => p.id == 'blue');

    final green = await colorFor(greenPal);
    final blue = await colorFor(bluePal);

    expect(green, greenPal.primary);
    expect(blue, bluePal.primary);
    expect(green, isNot(equals(blue)));

    // الشارة كمان بتاخد من الثيم
    final pill = tester.widget<InfoPill>(find.byType(InfoPill));
    expect(pill.color, isNull); // من غير لون صريح = بياخد لون الثيم
    expect(_pillColor(tester), bluePal.primary.withValues(alpha: 0.10));
  });

  testWidgets('تغيير اللون من الإعدادات بيبني التطبيق من جديد باللون الجديد', (tester) async {
    SharedPreferences.setMockInitialValues({'app_palette': 'green'});
    final prefs = await AppPrefs.load();
    Color? lastThemePrimary;

    Widget app() => AnimatedBuilder(
          animation: prefs,
          builder: (context, _) {
            final theme = buildPharmacyTheme(palette: prefs.palette);
            lastThemePrimary = theme.colorScheme.primary;
            return MaterialApp(theme: theme, home: _probe());
          },
        );

    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    final before = _themePrimary(tester);

    await prefs.setPalette('blue');
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    expect(prefs.palette.id, 'blue');
    expect(lastThemePrimary, isNot(equals(null)));
    final after = _themePrimary(tester);
    expect(after, isNot(equals(before)));
    expect(after, prefs.palette.primary);
  });
}
