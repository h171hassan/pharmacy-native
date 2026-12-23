import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pharmacy_native/data/backup_service.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

/// البحث عن نسخ محفوظة: كل صف بياخد اسم الصيدلية من جوه الملف نفسه، مع وقت
/// النسخة وحجمها — والاستعادة بتستبدل القاعدة الحالية بعد نسخة أمان.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('pharm_backup_test_');
  });
  tearDown(() async {
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
  });

  /// بتعمل ملف نسخة صالح باسم صيدلية معيّن.
  Future<String> makeBackup({
    required String dir,
    required String stamp,
    required String pharmacyName,
    String tenant = 'test-pharmacy',
    String fileName = '',
  }) async {
    final path = p.join(dir, fileName.isEmpty ? 'pharmacy_backup_$stamp.db' : fileName);
    final db = await LocalDb.databaseFactoryForPlatform().openDatabase(
      path,
      options: OpenDatabaseOptions(version: 1, onCreate: (db, _) async {}),
    );
    await LocalDb.createSchema(db);
    await db.insert('license_state', {
      'client_name': pharmacyName,
      'plan': 'pharmacy',
      'tenant_slug': tenant,
      'device_name': 'test-desk-1',
    });
    await db.close();
    return path;
  }

  test('اسم الصيدلية ووقت النسخة والحجم من جوه الملف', () async {
    final dir = p.join(tmp.path, 'Download');
    Directory(dir).createSync(recursive: true);
    final path = await makeBackup(
        dir: dir, stamp: '20261222_143005_123', pharmacyName: 'صيدلية النور');

    final found = await BackupService.describe(path);
    expect(found, isNotNull);
    expect(found!.pharmacyName, 'صيدلية النور');
    expect(found.tenantSlug, 'test-pharmacy');
    expect(found.createdAt, DateTime(2026, 12, 22, 14, 30, 5, 123));
    expect(found.info.bytes, greaterThan(4096));
    expect(found.pharmacyLabel, 'صيدلية النور');
  });

  test('ملف مش قاعدة بيانات أو قاعدة مش بتاعتنا مايظهرش في القايمة', () async {
    final dir = p.join(tmp.path, 'Download');
    Directory(dir).createSync(recursive: true);
    final notDb = File(p.join(dir, 'pharmacy_backup_20261222_143005_123.db'));
    await notDb.writeAsString('ده ملف نص مش قاعدة بيانات خالص' * 200);
    expect(await BackupService.describe(notDb.path), isNull);

    // SQLite سليم بس مش نظام صيدلية.
    final other = p.join(dir, 'other.db');
    final db = await LocalDb.databaseFactoryForPlatform()
        .openDatabase(other, options: OpenDatabaseOptions(version: 1, onCreate: (db, _) async {}));
    await db.execute('CREATE TABLE notes (id INTEGER PRIMARY KEY, text TEXT)');
    await db.close();
    expect(await BackupService.describe(other), isNull);
  });

  test('البحث بيلاقي كل النسخ (حتى في مجلد فرعي) ويرتبها الأحدث الأول', () async {
    final root = p.join(tmp.path, 'Download');
    final nested = p.join(root, 'backups', 'old');
    Directory(nested).createSync(recursive: true);
    await makeBackup(dir: root, stamp: '20261220_090000_000', pharmacyName: 'صيدلية النور');
    await makeBackup(dir: nested, stamp: '20261222_180000_500', pharmacyName: 'صيدلية الشفاء');
    // ملف مكرر في مكانين: بيظهر مرة واحدة.
    await makeBackup(
        dir: root,
        stamp: '20261221_120000_000',
        pharmacyName: 'صيدلية النور',
        fileName: 'pharmacy_backup_20261221_120000_000.db');

    final service = BackupService(
      databasePath: p.join(tmp.path, 'live', 'pharmacy_native.db'),
      backupDir: p.join(tmp.path, 'live', 'backups'),
    );
    final found = await service.search(extraDirs: [root]);

    expect(found.length, 3);
    expect(found.first.pharmacyName, 'صيدلية الشفاء', reason: 'الأحدث الأول');
    expect(found.last.pharmacyName, 'صيدلية النور');
    expect(found.first.path, contains('pharmacy_backup_20261222_180000_500.db'));
    // كل صف فيه وقت وحجم ومكان.
    for (final item in found) {
      expect(item.createdAt.year, 2026);
      expect(item.info.bytes, greaterThan(4096));
      expect(item.location, isNotEmpty);
    }
  });

  test('الاستعادة بتستبدل القاعدة الحالية وبتحتفظ بنسخة أمان من القديمة', () async {
    final dir = p.join(tmp.path, 'Download');
    Directory(dir).createSync(recursive: true);
    final backupPath =
        await makeBackup(dir: dir, stamp: '20261222_143005_123', pharmacyName: 'صيدلية النور');

    // قاعدة حالية لصيدلية تانية.
    final liveDir = p.join(tmp.path, 'live');
    Directory(liveDir).createSync(recursive: true);
    final livePath = p.join(liveDir, 'pharmacy_native.db');
    final live = await LocalDb.databaseFactoryForPlatform().openDatabase(
      livePath,
      options: OpenDatabaseOptions(version: 1, onCreate: (db, _) async {}),
    );
    await LocalDb.createSchema(live);
    await live.insert('license_state', {'client_name': 'صيدلية تانية', 'tenant_slug': 'other'});
    await live.close();

    final service = BackupService(
      databasePath: livePath,
      backupDir: p.join(liveDir, 'backups'),
    );
    await service.restore(backupPath);

    final check = await LocalDb.databaseFactoryForPlatform().openDatabase(
      livePath,
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
    );
    final rows = await check.query('license_state', columns: ['client_name']);
    await check.close();
    expect(rows.first['client_name'], 'صيدلية النور');

    // نسخة أمان من الوضع القديم موجودة في مجلد النسخ.
    final safety = service.list();
    expect(safety, isNotEmpty, reason: 'لازم تتاخد نسخة أمان قبل الاستبدال');
    final described = await BackupService.describe(safety.first.path);
    expect(described?.pharmacyName, 'صيدلية تانية');
  });
}
