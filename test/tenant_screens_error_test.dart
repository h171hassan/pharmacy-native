import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/platform_owner_repository.dart';
import 'package:pharmacy_native/features/platform/platform_owner_management_screens.dart';

/// نفس رد السيرفر الحقيقي للصيدلية الرئيسية:
/// GET /api/tenants/1/users → 400 {"ok":false,"error":"حسابات الصيدلية الرئيسية تُدار من شاشة الفريق"}
ApiClient _api(int status, Object body) => ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'dev',
      tenantSlug: '',
      httpClient: MockClient((r) async => http.Response(jsonEncode(body), status,
          headers: {'content-type': 'application/json; charset=utf-8'})),
    );

const _tenant = PlatformTenantSummary(
  id: 1,
  name: 'الصيدلية الرئيسية',
  slug: 'main',
  plan: 'pro',
  expiresAt: '',
  effectiveStatus: 'active',
  usersCount: 0,
  devicesCount: 0,
);

void main() {
  testWidgets('400 «تُدار من شاشة الفريق» بتظهر زي ما هي + زرار شاشة الفريق', (tester) async {
    final api = _api(400, {
      'ok': false,
      'error': 'حسابات الصيدلية الرئيسية تُدار من شاشة الفريق',
    });
    await tester.pumpWidget(MaterialApp(
      home: TenantUsersScreen(repository: PlatformOwnerRepository(api), tenant: _tenant),
    ));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 80));
      await tester.pump();
    });

    expect(find.textContaining('تُدار من شاشة الفريق'), findsOneWidget);
    expect(find.text('افتح شاشة الفريق'), findsOneWidget);
    // ومفيش رسالة «لسه مش منشور»
    expect(find.textContaining('بعد نشر واجهة الخادم'), findsNothing);
  });

  testWidgets('أجهزة فاضية = «مفيش أجهزة مسجلة على الصيدلية دي»', (tester) async {
    final api = _api(200, {'ok': true, 'rows': []});
    await tester.pumpWidget(MaterialApp(
      home: TenantDevicesScreen(repository: PlatformOwnerRepository(api), tenant: _tenant),
    ));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 80));
      await tester.pump();
    });

    expect(find.text('مفيش أجهزة مسجلة على الصيدلية دي'), findsOneWidget);
    expect(find.textContaining('بعد نشر واجهة الخادم'), findsNothing);
  });
}
