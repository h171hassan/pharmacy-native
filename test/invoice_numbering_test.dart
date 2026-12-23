import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/pharmacy_code.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// ترقيم الفواتير بيتبع إعدادات التطبيق: البادئة، عدد الخانات، وأول رقم.
void main() {
  sqfliteFfiInit();
  late Database db;

  setUp(() async {
    PharmacyCode.resetForTests();
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
    await db.insert('app_meta', {'key': 'pharmacy_code', 'value': 'TT03'});
  });

  tearDown(() async => db.close());

  test('من غير إعدادات: كود الصيدلية + ٦ خانات', () async {
    expect(await PharmacyCode.nextInvoiceNo(db), 'TT03-000001');
    expect(await PharmacyCode.nextInvoiceNo(db), 'TT03-000002');
  });

  test('البادئة وعدد الخانات وأول رقم من إعدادات الفاتورة', () async {
    await db.insert('app_meta', {
      'key': 'invoice_settings',
      'value': '{"invoice_prefix":"FAC","invoice_number_padding":"4","next_invoice_number":"120"}',
    });
    expect(await PharmacyCode.nextInvoiceNo(db), 'FAC-0120');
    expect(await PharmacyCode.nextInvoiceNo(db), 'FAC-0121');
  });

  test('الإعدادات من كاش الإعدادات الكامل كمان', () async {
    await db.insert('app_meta', {
      'key': 'settings_cache',
      'value': '{"settings":{"invoice_prefix":"INV","invoice_number_padding":"3"}}',
    });
    expect(await PharmacyCode.nextInvoiceNo(db), 'INV-001');
  });

  test('العدّاد المحلي بيكمّل من عنده — الأرقام ما تتكررش', () async {
    await db.insert('app_meta', {
      'key': 'invoice_settings',
      'value': '{"invoice_prefix":"FAC","invoice_number_padding":"4","next_invoice_number":"5"}',
    });
    expect(await PharmacyCode.nextInvoiceNo(db), 'FAC-0005');
    // لو الإعدادات اتغيرت لأول رقم أقل، العدّاد المحلي بيكمّل من آخر رقم.
    await db.update('app_meta',
        {'value': '{"invoice_prefix":"FAC","invoice_number_padding":"4","next_invoice_number":"2"}'},
        where: 'key = ?', whereArgs: ['invoice_settings']);
    expect(await PharmacyCode.nextInvoiceNo(db), 'FAC-0006');
  });
}
