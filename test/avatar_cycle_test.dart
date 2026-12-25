import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:pharmacy_native/data/account_repository.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/models.dart';
import 'package:pharmacy_native/features/settings/my_account_screen.dart';
import 'package:pharmacy_native/widgets/user_avatar.dart';
import 'package:shared_preferences/shared_preferences.dart';

Uint8List _pngBytes({int size = 96}) {
  final image = img.Image(width: size, height: size);
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      image.setPixelRgb(x, y, x * 2 % 255, 120, y * 2 % 255);
    }
  }
  return Uint8List.fromList(img.encodePng(image));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('الصورة بتتحول data URI صغير وصالح للـPATCH', () {
    final uri = ProfileAvatarProcessor.toDataUri(_pngBytes());
    expect(uri.startsWith('data:image/jpeg;base64,'), isTrue);
    expect(uri.length, lessThanOrEqualTo(ProfileAvatarProcessor.maxDataUriCharacters));
    // فك الترميز يرجّع صورة صالحة ٢٥٦×٢٥٦
    final decoded = img.decodeImage(base64Decode(uri.substring(uri.indexOf(',') + 1)))!;
    expect(decoded.width, 256);
    expect(decoded.height, 256);
  });

  test('صورة أكبر من ٨ ميجا بترفض برسالة واضحة', () {
    expect(
      () => ProfileAvatarProcessor.toDataUri(Uint8List(9 * 1024 * 1024)),
      throwsA(isA<FormatException>()),
    );
  });

  testWidgets('الدورة كاملة: اختيار → حفظ → السيرفر بيرد من غير الصورة → بنحتفظ بيها',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    Map<String, dynamic>? patchBody;
    AccountProfile? pushed;
    final api = ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'dev',
      tenantSlug: 't',
      httpClient: MockClient((r) async {
        if (r.method == 'GET' && r.url.path.endsWith('/api/me')) {
          return http.Response(
              jsonEncode({
                'ok': true,
                'user': {
                  'id': 7,
                  'name': 'هدى',
                  'email': 'h@example.com',
                  'phone': '01012345678',
                  'role': 'cashier',
                },
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }
        patchBody = jsonDecode(r.body) as Map<String, dynamic>;
        // السيرفر بيرد من غير حقل avatar — أسوأ حالة واقعية.
        return http.Response(
            jsonEncode({
              'ok': true,
              'user': {
                'id': 7,
                'name': 'هدى',
                'email': 'h@example.com',
                'phone': '01012345678',
                'role': 'cashier',
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }),
    );

    await tester.pumpWidget(MaterialApp(
      home: MyAccountScreen(
        repository: AccountRepository(api),
        pickImageBytes: () async => _pngBytes(),
        onProfileUpdated: (profile) => pushed = profile,
      ),
    ));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 80));
      await tester.pump();
    });

    await tester.runAsync(() async {
      await tester.tap(find.text('تغيير الصورة'));
      await Future<void>.delayed(const Duration(milliseconds: 120));
      await tester.pump();
    });
    await tester.runAsync(() async {
      await tester.tap(find.text('حفظ البيانات'));
      await Future<void>.delayed(const Duration(milliseconds: 150));
      await tester.pump();
    });

    expect(patchBody, isNotNull);
    expect(patchBody!['avatar'], isA<String>());
    expect((patchBody!['avatar'] as String).startsWith('data:image/jpeg;base64,'), isTrue);
    // الصورة محفوظة محليًا حتى لو السيرفر مارجعهاش
    expect(pushed, isNotNull);
    expect(pushed!.avatar.startsWith('data:image/jpeg;base64,'), isTrue);
  });

  testWidgets('الصورة بتظهر في الهيدر/السايدبار (UserAvatar) وبترجع بعد إعادة التشغيل', (tester) async {
    final avatar = ProfileAvatarProcessor.toDataUri(_pngBytes());
    final user = SessionUser.fromBootstrap({
      'user': {
        'id': 7,
        'name': 'هدى',
        'email': 'h@example.com',
        'role': 'cashier',
        'avatar': avatar,
      },
    });
    expect(user.raw['avatar'], avatar);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Center(child: UserAvatar(user: user, size: 48))),
    ));
    await tester.pump();
    final circle = tester.widget<CircleAvatar>(find.byType(CircleAvatar));
    expect(circle.backgroundImage, isA<MemoryImage>());

    // إعادة تشغيل: الجلسة المحفوظة بتحمل الصورة
    final restored = SessionUser.fromBootstrap({'user': user.raw});
    expect(restored.raw['avatar'], avatar);
  });
}
