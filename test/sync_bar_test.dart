import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/net_status.dart';
import 'package:pharmacy_native/data/sync_status.dart';
import 'package:pharmacy_native/widgets/sync_bar.dart';

/// المزامنة بقت تلقائية: مفيش رسالة للعمليات المستنية، والشريط بيظهر بس
/// لو فيه مشكلة حقيقية (مفيش نت أو عمليات فشلت).
void main() {
  final status = SyncStatus.instance;

  Future<void> pumpBar(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SyncBar())));
    await tester.pump();
  }

  testWidgets('متصل وفيه عمليات مستنية → مفيش رسالة مزامنة', (tester) async {
    NetStatus.instance.reset();
    await pumpBar(tester);
    status.online = true;
    status.pending = 7;
    status.failed = 0;
    status.notifyListeners();
    await tester.pump();
    expect(find.textContaining('عملية مستنية المزامنة'), findsNothing);
    expect(find.text('زامن دلوقتي'), findsNothing);
    expect(find.byIcon(Icons.cloud_upload_outlined), findsNothing);
  });

  testWidgets('فيه عمليات فشلت → الشريط بيظهر بزرار المراجعة', (tester) async {
    NetStatus.instance.reset();
    await pumpBar(tester);
    status.online = true;
    status.pending = 0;
    status.failed = 2;
    status.notifyListeners();
    await tester.pump();
    expect(find.text('شوف التفاصيل'), findsOneWidget);
    expect(find.text('حاول تاني'), findsOneWidget);
  });

  testWidgets('مفيش نت → بيقول إن الشغل محلي وهيتزامن لما النت يرجع', (tester) async {
    NetStatus.instance.reset();
    await pumpBar(tester);
    status.online = false;
    status.failed = 0;
    status.notifyListeners();
    await tester.pump();
    expect(find.textContaining('مفيش اتصال'), findsOneWidget);
    status.online = true;
    status.notifyListeners();
    NetStatus.instance.reset();
  });
}
