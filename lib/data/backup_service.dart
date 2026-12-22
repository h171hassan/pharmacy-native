import 'dart:io';

import 'package:path/path.dart' as p;
import '../app/i18n.dart';

/// نسخ احتياطي محلي لقاعدة البيانات: تصدير، استعادة، احتفاظ بآخر نسخ،
/// ومعلومات آخر نسخة (وقت + حجم).
class BackupInfo {
  const BackupInfo({required this.path, required this.createdAt, required this.bytes});

  final String path;
  final DateTime createdAt;
  final int bytes;

  String get fileName => p.basename(path);

  String get sizeLabel {
    if (bytes >= 1024 * 1024) {
      return trf('{size} م.ب', {'size': (bytes / (1024 * 1024)).toStringAsFixed(1)});
    }
    if (bytes >= 1024) {
      return trf('{size} ك.ب', {'size': (bytes / 1024).toStringAsFixed(0)});
    }
    return trf('{size} بايت', {'size': bytes});
  }
}

class BackupService {
  BackupService({required this.databasePath, required this.backupDir, this.keep = 7});

  /// مسار ملف قاعدة البيانات الحالي.
  final String databasePath;

  /// مجلد النسخ (بيتعمل لو مش موجود).
  final String backupDir;

  /// عدد النسخ اللي بنحتفظ بيها.
  final int keep;

  static const String prefix = 'pharmacy_backup_';

  /// بيتنادى قبل نسخ الملف: بيفرّغ الـWAL في الملف الأساسي، وإلا النسخة
  /// تطلع من غير آخر العمليات.
  static Future<void> Function()? checkpoint;

  String get _stamp {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final ms = now.millisecond.toString().padLeft(3, '0');
    return '${now.year}${two(now.month)}${two(now.day)}_${two(now.hour)}${two(now.minute)}${two(now.second)}_$ms';
  }

  /// بيقرا وقت النسخة من اسم الملف: pharmacy_backup_20261222_143005_123.db
  static DateTime? _parseStamp(String path) {
    final name = p.basenameWithoutExtension(path);
    final raw = name.replaceFirst(prefix, '');
    final parts = raw.split('_');
    if (parts.length < 2) return null;
    final date = parts[0];
    final time = parts[1];
    final ms = parts.length > 2 ? parts[2] : '0';
    if (date.length != 8 || time.length != 6) return null;
    try {
      return DateTime(
        int.parse(date.substring(0, 4)),
        int.parse(date.substring(4, 6)),
        int.parse(date.substring(6, 8)),
        int.parse(time.substring(0, 2)),
        int.parse(time.substring(2, 4)),
        int.parse(time.substring(4, 6)),
        int.parse(ms),
      );
    } catch (_) {
      return null;
    }
  }

  Directory _ensureDir() {
    final dir = Directory(backupDir);
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  /// بيعمل نسخة جديدة ويرجّع معلوماتها.
  Future<BackupInfo> create() async {
    final source = File(databasePath);
    if (!source.existsSync()) throw StateError(tr('ملف قاعدة البيانات مش موجود'));
    // آخر العمليات بتتكتب في -wal — لازم تتفّرغ قبل النسخ.
    try {
      await checkpoint?.call();
    } catch (_) {
      // لو مفيش اتصال مفتوح، الملف غالبًا متفرّغ أصلًا.
    }
    final dir = _ensureDir();
    // لو اتنين نسخ اتعملوا في نفس المللي ثانية، بنزود رقم عشان مايتكتبوش فوق بعض.
    var target = File(p.join(dir.path, '$prefix$_stamp.db'));
    var n = 2;
    while (target.existsSync()) {
      target = File(p.join(dir.path, '$prefix$_stamp-$n.db'));
      n++;
    }
    await source.copy(target.path);
    final stat = await target.stat();
    await _prune();
    return BackupInfo(path: target.path, createdAt: stat.modified, bytes: stat.size);
  }

  /// كل النسخ من الأحدث للأقدم.
  List<BackupInfo> list() {
    final dir = Directory(backupDir);
    if (!dir.existsSync()) return const [];
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) => p.basename(f.path).startsWith(prefix) && f.path.endsWith('.db'))
        .toList();
    final infos = files.map((f) {
      final stat = f.statSync();
      return BackupInfo(path: f.path, createdAt: _parseStamp(f.path) ?? stat.modified, bytes: stat.size);
    }).toList()
      // الترتيب بالاسم (الاسم فيه التاريخ والمللي) أدق من وقت تعديل الملف.
      ..sort((a, b) => p.basename(b.path).compareTo(p.basename(a.path)));
    return infos;
  }

  BackupInfo? get latest => list().isEmpty ? null : list().first;

  /// بيحتفظ بآخر [keep] نسخ ويمسح الباقي.
  Future<int> _prune() async {
    final all = list();
    var removed = 0;
    for (final info in all.skip(keep)) {
      try {
        File(info.path).deleteSync();
        removed++;
      } catch (_) {}
    }
    return removed;
  }

  /// استعادة: بياخد نسخة أمان من الحالة الحالية الأول، بعدين بيستبدل الملف.
  Future<BackupInfo> restore(String backupPath) async {
    final source = File(backupPath);
    if (!source.existsSync()) throw StateError(tr('ملف النسخة مش موجود'));
    final safety = await create();
    final target = File(databasePath);
    // بنقفل أي اتصال مفتوح على القاعدة الأول، وبعدين بنستبدل الملف
    // (مع ملفات -wal/-shm لو موجودة) عشان الاستعادة تبان فورًا.
    await closeDatabase();
    for (final suffix in ['', '-wal', '-shm', '-journal']) {
      final file = File('$databasePath$suffix');
      if (file.existsSync()) {
        try {
          file.deleteSync();
        } catch (_) {}
      }
    }
    await source.copy(target.path);
    return safety;
  }

  /// بيقفل القاعدة المفتوحة في التطبيق (لو فيه) قبل الاستعادة.
  static Future<void> Function()? closeOpenDatabase;

  Future<void> closeDatabase() async {
    final close = closeOpenDatabase;
    if (close != null) await close();
  }

  /// هل النهارده فيه نسخة تلقائية اتعملت؟
  bool get hasBackupToday {
    final now = DateTime.now();
    for (final info in list()) {
      if (info.createdAt.year == now.year &&
          info.createdAt.month == now.month &&
          info.createdAt.day == now.day) {
        return true;
      }
    }
    return false;
  }

  /// نسخة تلقائية يومية — بتعمل نسخة بس لو مفيش نسخة النهارده.
  Future<BackupInfo?> autoDailyIfNeeded() async {
    if (hasBackupToday) return null;
    return create();
  }
}
