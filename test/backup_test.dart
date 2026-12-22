import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pharmacy_native/data/backup_service.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

void main() {
  late Directory root;
  late String dbPath;
  late BackupService service;

  setUp(() async {
    sqfliteFfiInit();
    root = await Directory.systemTemp.createTemp('pharm_backup');
    dbPath = p.join(root.path, 'pharmacy_native.db');
    // قاعدة حقيقية فيها بيانات
    final factory = LocalDb.databaseFactoryForPlatform();
    final db = await factory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(version: 11, onCreate: (db, v) => LocalDb.createSchema(db)),
    );
    await db.insert('products', {'name': 'بانادول', 'price_strip': 45});
    await db.insert('customers', {'name': 'عميل اختبار', 'phone': '0100'});
    await db.insert('sales', {'invoice_no': 'INV-1', 'status': 'completed', 'total': 45.0, 'payment_method': 'cash'});
    await db.insert('outbox', {
      'entity': 'product',
      'op': 'create',
      'local_id': 1,
      'payload': '{}',
      'status': 'pending',
      'attempts': 0,
      'created_at': DateTime.now().toIso8601String(),
    });
    await db.close();
    service = BackupService(databasePath: dbPath, backupDir: p.join(root.path, 'backups'), keep: 7);
  });

  tearDown(() async {
    if (root.existsSync()) await root.delete(recursive: true);
  });

  test('نسخة جديدة باسم فيه التاريخ وبتظهر في القائمة', () async {
    final info = await service.create();
    expect(File(info.path).existsSync(), isTrue);
    expect(p.basename(info.path), startsWith(BackupService.prefix));
    expect(p.basename(info.path), endsWith('.db'));
    expect(info.bytes, greaterThan(0));
    expect(service.list().length, 1);
    expect(service.latest!.path, info.path);
    expect(info.sizeLabel, isNotEmpty);
  });

  test('الاحتفاظ بآخر ٧ نسخ بس', () async {
    for (var i = 0; i < 10; i++) {
      await service.create();
    }
    expect(service.list().length, 7);
  });

  test('الاستعادة بترجّع البيانات كلها (أصناف/عملاء/فواتير/طابور)', () async {
    final backup = await service.create();
    // نخرب البيانات بعد النسخة
    final factory = LocalDb.databaseFactoryForPlatform();
    var db = await factory.openDatabase(dbPath, options: OpenDatabaseOptions(version: 11));
    await db.delete('products');
    await db.delete('customers');
    await db.delete('sales');
    await db.delete('outbox');
    await db.close();

    await service.restore(backup.path);

    db = await factory.openDatabase(dbPath, options: OpenDatabaseOptions(version: 11));
    expect((await db.query('products')).length, 1);
    expect((await db.query('customers')).length, 1);
    expect((await db.query('sales')).length, 1);
    expect((await db.query('outbox')).length, 1);
    await db.close();
  });

  test('الاستعادة بتعمل نسخة أمان من الحالة الحالية الأول', () async {
    final backup = await service.create();
    final before = service.list().length;
    final safety = await service.restore(backup.path);
    expect(File(safety.path).existsSync(), isTrue);
    expect(service.list().length, before + 1);
  });

  test('النسخة اليومية بتتعمل مرة واحدة بس في اليوم', () async {
    expect(service.hasBackupToday, isFalse);
    final first = await service.autoDailyIfNeeded();
    expect(first, isNotNull);
    expect(service.hasBackupToday, isTrue);
    final second = await service.autoDailyIfNeeded();
    expect(second, isNull);
  });
}
