import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/sync_engine.dart';

void main() {
  group('Outbox → طلب السيرفر', () {
    test('صنف جديد → POST /api/products', () {
      final r = SyncEngine.buildRequest('product', 'create', {'name': 'أوجمنتين'});
      expect(r.method, 'POST');
      expect(r.path, '/api/products');
    });

    test('تعديل صنف → PUT /api/products/{id}', () {
      final r = SyncEngine.buildRequest('product', 'update', {'id': 7, 'name': 'أوجمنتين'});
      expect(r.method, 'PUT');
      expect(r.path, '/api/products/7');
    });

    test('تشغيلة جديدة → POST /api/batches', () {
      final r = SyncEngine.buildRequest('batch', 'create', {'product_id': 3});
      expect(r.method, 'POST');
      expect(r.path, '/api/batches');
    });

    test('حذف تشغيلة → DELETE /api/batches/{id}', () {
      final r = SyncEngine.buildRequest('batch', 'delete', {'id': 12});
      expect(r.method, 'DELETE');
      expect(r.path, '/api/batches/12');
    });

    test('بديل → POST على مسار البدائل', () {
      final r = SyncEngine.buildRequest('substitute', 'create', {'product_id': 5, 'substitute_id': 6});
      expect(r.path, '/api/products/5/substitutes');
    });

    test('تعديل سطر مش متزامن قبل كده بيرمي خطأ واضح', () {
      expect(
        () => SyncEngine.buildRequest('product', 'update', {'name': 'x'}),
        throwsA(isA<ApiException>()),
      );
    });

    test('فاتورة كاشير → POST /api/checkout (عقد النظام الحالي)', () {
      final r = SyncEngine.buildRequest('sale', 'create', {'client_uuid': 'u-1', 'items': []});
      expect(r.method, 'POST');
      expect(r.path, '/api/checkout');
    });

    test('مرتجع → POST /api/return', () {
      final r = SyncEngine.buildRequest('return', 'create', {'sale_id': 3, 'items': []});
      expect(r.path, '/api/return');
    });

    test('إلغاء فاتورة → POST /api/sales/{id}/cancel', () {
      final r = SyncEngine.buildRequest('sale_cancel', 'create', {'sale_id': 8, 'reason': 'خطأ'});
      expect(r.path, '/api/sales/8/cancel');
    });

    test('نوع غير معروف بيرمي خطأ', () {
      expect(
        () => SyncEngine.buildRequest('warehouse', 'create', {}),
        throwsA(isA<ApiException>()),
      );
    });
  });
}
