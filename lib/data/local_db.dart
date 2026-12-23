import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' hide Batch;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show databaseFactoryFfi, sqfliteFfiInit;

import 'models.dart';

/// قاعدة البيانات المحلية (SQLite) — بتتفتح أول مرة التطبيق يشتغل.
///
/// المرحلة الأولى بتستخدمها لتسجيل التفعيل والجلسة؛ جداول الأصناف والفواتير
/// بتتضاف في المراحل الجاية على نفس القاعدة.
class LocalDb {
  static Database? _db;
  static bool _tried = false;

  /// بيقفل القاعدة المفتوحة (لازم قبل استعادة نسخة احتياطية).
  static Future<void> close() async {
    final db = _db;
    _db = null;
    _tried = false;
    if (db != null) await db.close();
  }

  static Future<Database?> instance() async {
    if (_db != null) return _db;
    if (_tried) return null;
    _tried = true;
    try {
      final factory = databaseFactoryForPlatform();
      final path = await databasePathForPlatform();
      _db = await factory.openDatabase(
        path,
        options: OpenDatabaseOptions(
        version: 26,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE app_meta (
              key TEXT PRIMARY KEY,
              value TEXT,
              updated_at TEXT
            )
          ''');
          await db.execute('''
            CREATE TABLE license_state (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              client_name TEXT,
              plan TEXT,
              expires_at TEXT,
              effective_status TEXT,
              device_name TEXT,
              tenant_slug TEXT,
              raw_json TEXT,
              saved_at TEXT
            )
          ''');
          await _createProductTables(db);
          await _createSaleTables(db);
          await _createReturnTables(db);
          await _createTransferTables(db);
          await _createPartyTables(db);
          await _createInsuranceTables(db);
          await _createShiftTables(db);
          await _createReportTables(db);
          await _createBranchPriceTables(db);
          await _createOfferTables(db);
          await _createHrTables(db);
          await _createPurchaseOrderTables(db);
          await _createSalaryItemTable(db);
          await db.execute('''
            CREATE TABLE session_log (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              user_email TEXT,
              user_name TEXT,
              role TEXT,
              saved_at TEXT
            )
          ''');
        },
        onUpgrade: (db, from, to) async {
          if (from < 2) await _createProductTables(db);
          if (from < 3) await _createSaleTables(db);
          if (from < 4) await _createReturnTables(db);
          if (from < 5) await _createTransferTables(db);
          if (from < 6) await _createPartyTables(db);
          if (from < 7) await _createInsuranceTables(db);
          if (from < 8) await _createShiftTables(db);
          if (from < 9) await _createReportTables(db);
          if (from < 10) await _createBranchPriceTables(db);
          if (from < 11) await _createOfferTables(db);
          if (from < 12) await _addProductUnitColumns(db);
          if (from < 13) await _addSaleItemUnitFactor(db);
          if (from < 14) await _createHrTables(db);
          if (from < 15) await _createPurchaseOrderTables(db);
          if (from < 16) await _createSalaryItemTable(db);
          if (from < 17) await _addTransferMetaColumns(db);
          if (from < 18) await _addResolvedRoleColumn(db);
          if (from < 19) await _mergeDuplicateSaleItems(db);
          if (from < 20) await _addSalePaymentColumns(db);
          if (from < 21) await _addProductStockColumns(db);
          if (from < 22) await _addReturnRefundMethod(db);
          if (from < 23) await _addProductOnServerColumn(db);
          if (from < 24) await _addPayrollPaidColumns(db);
          if (from < 25) await _addSaleCreditColumns(db);
          if (from < 26) await _addSaleReceiptTotalsColumns(db);
        },
        ),
      );
      return _db;
    } catch (_) {
      // لو القاعدة مش متاحة (مثلًا نسخة الويب) التطبيق يكمل من غيرها.
      _db = null;
      return null;
    }
  }




  /// v21: أرصدة الصنف من السيرفر (فرعي / كل الفروع) بالشريط والعلبة.
  static Future<void> _addProductStockColumns(Database db) async {
    for (final column in const [
      'stock_strips',
      'stock_boxes',
      'stock_all_strips',
      'stock_all_boxes',
    ]) {
      try {
        await db.execute('ALTER TABLE products ADD COLUMN $column REAL DEFAULT 0');
      } catch (_) {
        // العمود موجود.
      }
    }
  }

  /// v20: توزيع المدفوع على طرق الدفع في الفاتورة (كاش/كارت/محفظة/آجل).
  /// لازم للدرج والوردية: الدرج بيتحسب من الجزء الكاش بس.
  static Future<void> _addSalePaymentColumns(Database db) async {
    for (final column in const ['paid_cash', 'paid_card', 'paid_wallet', 'paid_credit']) {
      try {
        await db.execute('ALTER TABLE sales ADD COLUMN $column REAL DEFAULT 0');
      } catch (_) {
        // العمود موجود.
      }
    }
    // الفواتير القديمة: المدفوع كله على طريقة الدفع المسجلة.
    for (final method in const ['cash', 'card', 'wallet', 'credit']) {
      try {
        await db.rawUpdate(
          'UPDATE sales SET paid_$method = total '
          'WHERE payment_method = ? AND COALESCE(paid_$method, 0) = 0',
          [method],
        );
      } catch (_) {
        // بنكمل.
      }
    }
  }

  /// v19: الفواتير القديمة اللي اتقسمت فيها الأصناف على أكتر من تشغيلة —
  /// بنلم السطور المتكرّرة لنفس الصنف في سطر واحد بالكمية والإجمالي الصح.
  static Future<void> _mergeDuplicateSaleItems(Database db) async {
    try {
      final dupes = await db.rawQuery('''
        SELECT sale_id, product_id, MIN(id) AS keep_id,
               SUM(qty_strips) AS strips, SUM(qty) AS qty,
               SUM(discount) AS discount, SUM(total) AS total
        FROM sale_items
        GROUP BY sale_id, product_id
        HAVING COUNT(*) > 1
      ''');
      for (final row in dupes) {
        await db.update(
          'sale_items',
          {
            'qty_strips': row['strips'],
            'qty': row['qty'],
            'discount': row['discount'],
            'total': row['total'],
          },
          where: 'id = ?',
          whereArgs: [row['keep_id']],
        );
        await db.delete('sale_items',
            where: 'sale_id = ? AND product_id = ? AND id <> ?',
            whereArgs: [row['sale_id'], row['product_id'], row['keep_id']]);
      }
    } catch (_) {
      // القاعدة مش متاحة أو الجدول لسه مش موجود — بنكمل.
    }
  }

  /// v18: مين اللي حلّ التحويل (مالك/مدير) + سبب الرفض من السيرفر.
  static Future<void> _addResolvedRoleColumn(Database db) async {
    for (final column in const ['resolved_role', 'reject_reason']) {
      try {
        await db.execute('ALTER TABLE transfers ADD COLUMN $column TEXT');
      } catch (_) {
        // العمود موجود.
      }
    }
  }

  /// v17: بيانات الموافقة والرفض وأسماء الفروع على التحويل.
  static Future<void> _addTransferMetaColumns(Database db) async {
    for (final column in const ['from_name', 'to_name', 'approved_at', 'received_at']) {
      try {
        await db.execute('ALTER TABLE transfers ADD COLUMN $column TEXT');
      } catch (_) {
        // العمود موجود.
      }
    }
    for (final column in const ['approved_by', 'requested_by']) {
      try {
        await db.execute('ALTER TABLE transfers ADD COLUMN $column INTEGER DEFAULT 0');
      } catch (_) {
        // العمود موجود.
      }
    }
  }

  /// v16: بنود المرتب (جزاء/مكافأة/عمولة/سلفة) — المصدر الرسمي للخصم والمكافأة.
  static Future<void> _createSalaryItemTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS salary_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        server_id INTEGER,
        user_id INTEGER,
        user_name TEXT,
        period TEXT,
        kind TEXT,
        label TEXT,
        amount REAL DEFAULT 0,
        note TEXT,
        created_at TEXT,
        sync_status TEXT DEFAULT 'synced'
      )
    ''');
  }

  /// v15: أوامر الشراء محليًا (بتتزامن في الطابور).
  static Future<void> _createPurchaseOrderTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS purchase_orders (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        server_id INTEGER,
        code TEXT,
        supplier_id INTEGER,
        supplier_name TEXT,
        status TEXT DEFAULT 'ordered',
        total REAL DEFAULT 0,
        note TEXT,
        created_at TEXT,
        sync_status TEXT DEFAULT 'synced'
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS purchase_order_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        order_id INTEGER,
        product_id INTEGER,
        product_name TEXT,
        qty_boxes REAL DEFAULT 0,
        bonus_boxes REAL DEFAULT 0,
        cost_box REAL DEFAULT 0,
        batch_no TEXT,
        expiry_date TEXT
      )
    ''');
  }

  /// v14: جداول الشغل أوفلاين — الغياب، المرتبات، فريق المستخدمين، وسجل الحضور.
  static Future<void> _createHrTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS absences (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        server_id INTEGER,
        user_id INTEGER,
        user_name TEXT,
        from_date TEXT,
        to_date TEXT,
        kind TEXT,
        paid INTEGER DEFAULT 0,
        note TEXT,
        days REAL DEFAULT 0,
        status TEXT DEFAULT 'synced',
        updated_at TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS payroll_rows (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        server_id INTEGER,
        user_id INTEGER,
        user_name TEXT,
        period TEXT,
        base REAL DEFAULT 0,
        commission REAL DEFAULT 0,
        bonus REAL DEFAULT 0,
        deduction REAL DEFAULT 0,
        absence_deduction REAL DEFAULT 0,
        absence_days REAL DEFAULT 0,
        net REAL DEFAULT 0,
        paid INTEGER DEFAULT 0,
        paid_at TEXT,
        payment_method TEXT,
        status TEXT DEFAULT 'synced',
        updated_at TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS app_users (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        server_id INTEGER,
        name TEXT,
        email TEXT,
        role TEXT,
        salary REAL DEFAULT 0,
        commission REAL DEFAULT 0,
        branch_id INTEGER,
        active INTEGER DEFAULT 1,
        status TEXT DEFAULT 'synced',
        updated_at TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS attendance_log (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_email TEXT,
        user_name TEXT,
        branch_id INTEGER,
        kind TEXT,
        at TEXT,
        status TEXT DEFAULT 'pending',
        error TEXT
      )
    ''');
  }

  /// v25: تجاوز حد الائتمان بموافقة المدير + تحصيل الآجل على مستوى الفاتورة.
  static Future<void> _addSaleCreditColumns(Database db) async {
    Future<void> add(String sql) async {
      try {
        await db.execute(sql);
      } catch (_) {
        // العمود موجود بالفعل.
      }
    }

    await add('ALTER TABLE sales ADD COLUMN credit_override INTEGER DEFAULT 0');
    await add('ALTER TABLE sales ADD COLUMN credit_override_by TEXT');
    await add('ALTER TABLE sales ADD COLUMN credit_collected REAL DEFAULT 0');
    await add('ALTER TABLE sales ADD COLUMN credit_collected_at TEXT');
  }

  /// v26: الضريبة وفرق التقريب على الفاتورة — الإيصال الكامل بيطبعهم، وكانوا
  /// محسوبين وقت البيع وبس (مش متخزنين)، ففاتورة قديمة كانت بتفقد سطرهم.
  static Future<void> _addSaleReceiptTotalsColumns(Database db) async {
    for (final sql in const [
      'ALTER TABLE sales ADD COLUMN tax_amount REAL DEFAULT 0',
      'ALTER TABLE sales ADD COLUMN rounding_amount REAL DEFAULT 0',
    ]) {
      try {
        await db.execute(sql);
      } catch (_) {
        // العمود موجود بالفعل.
      }
    }
  }

  /// v24: تاريخ الصرف وطريقته على سطر المرتب (بتظهر في الكارت بعد الصرف).
  static Future<void> _addPayrollPaidColumns(Database db) async {
    for (final sql in const [
      'ALTER TABLE payroll_rows ADD COLUMN paid_at TEXT',
      'ALTER TABLE payroll_rows ADD COLUMN payment_method TEXT',
    ]) {
      try {
        await db.execute(sql);
      } catch (_) {
        // العمود موجود بالفعل.
      }
    }
  }

  /// v23: الصنف موجود في آخر كتالوج سحب من السيرفر؟ (0 = اتشال من السيرفر)
  /// عشان الأصناف القديمة تختفي من البحث بدل ما تتضاف لفاتورة والسيرفر يرفضها.
  static Future<void> _addProductOnServerColumn(Database db) async {
    try {
      await db.execute('ALTER TABLE products ADD COLUMN on_server INTEGER DEFAULT 1');
    } catch (_) {
      // العمود موجود بالفعل.
    }
  }

  /// v22: طريقة استرداد المرتجع (cash|card|wallet|credit) — بتحدد الدرج والرصيد.
  static Future<void> _addReturnRefundMethod(Database db) async {
    try {
      await db.execute("ALTER TABLE returns ADD COLUMN refund_method TEXT DEFAULT 'cash'");
    } catch (_) {
      // العمود موجود بالفعل.
    }
  }

  /// v13: معامل الوحدة على سطر البيع (علبة = عدد الشرايط، قرص = ١÷أقراص الشريط).
  static Future<void> _addSaleItemUnitFactor(Database db) async {
    try {
      await db.execute('ALTER TABLE sale_items ADD COLUMN unit_factor REAL DEFAULT 1');
    } catch (_) {
      // العمود موجود بالفعل.
    }
  }

  /// v12: وحدات العد — نوع الوحدة وسعرها وعدد الوحدات في الشريط.
  static Future<void> _addProductUnitColumns(Database db) async {
    Future<void> add(String sql) async {
      try {
        await db.execute(sql);
      } catch (_) {
        // العمود موجود بالفعل — بنكمل.
      }
    }

    await add("ALTER TABLE products ADD COLUMN unit_kind TEXT DEFAULT ''");
    await add('ALTER TABLE products ADD COLUMN price_unit REAL DEFAULT 0');
    await add('ALTER TABLE products ADD COLUMN tablets_per_strip INTEGER DEFAULT 0');
  }

  /// المصنع المناسب لكل منصة: أندرويد/iOS بيستخدموا sqflite،
  /// وويندوز/لينكس/ماك بيستخدموا SQLite عبر FFI (نفس ملف القاعدة والجداول).
  static DatabaseFactory databaseFactoryForPlatform() {
    if (kIsWeb) return databaseFactoryFfi;
    if (Platform.isAndroid || Platform.isIOS) return databaseFactory;
    sqfliteFfiInit();
    return databaseFactoryFfi;
  }

  /// مسار ملف القاعدة: على الموبايل زي sqflite، وعلى ويندوز في مجلد بيانات
  /// التطبيق (AppData) عشان الملف يفضل بعد التحديثات.
  static Future<String> databasePathForPlatform({Future<Directory> Function()? supportDir}) async {
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      return '${await getDatabasesPath()}/pharmacy_native.db';
    }
    final dir = supportDir != null ? await supportDir() : await getApplicationSupportDirectory();
    return desktopDatabasePath(dir.path);
  }

  /// مسار القاعدة داخل مجلد بيانات التطبيق (ويندوز: AppData) — دالة خالصة للاختبار.
  static String desktopDatabasePath(String supportDirPath) {
    final sep = Platform.pathSeparator;
    final folder = Directory('$supportDirPath${sep}pharmacy_native');
    if (!folder.existsSync()) folder.createSync(recursive: true);
    return '${folder.path}${sep}pharmacy_native.db';
  }

  /// بتبني كل الجداول على قاعدة معطاة (للاختبارات).
  static Future<void> createSchema(Database db) async {
    await _createHrTables(db);
    await _createPurchaseOrderTables(db);
    await _createSalaryItemTable(db);
    await db.execute('''
      CREATE TABLE IF NOT EXISTS app_meta (key TEXT PRIMARY KEY, value TEXT, updated_at TEXT)
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS license_state (
        id INTEGER PRIMARY KEY AUTOINCREMENT, client_name TEXT, plan TEXT, expires_at TEXT,
        effective_status TEXT, device_name TEXT, tenant_slug TEXT, raw_json TEXT, saved_at TEXT)
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS session_log (
        id INTEGER PRIMARY KEY AUTOINCREMENT, user_email TEXT, user_name TEXT, role TEXT, saved_at TEXT)
    ''');
    await _createProductTables(db);
    await _createSaleTables(db);
    await _createReturnTables(db);
    await _createTransferTables(db);
    await _createPartyTables(db);
    await _createInsuranceTables(db);
    await _createShiftTables(db);
    await _createReportTables(db);
    await _createBranchPriceTables(db);
    await _createOfferTables(db);
  }

  /// جداول المرحلة ٢: الأصناف والتشغيلات والبدائل وطابور المزامنة.
  static Future<void> _createProductTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS products (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        server_id INTEGER,
        name TEXT NOT NULL,
        barcode TEXT,
        active_ingredient TEXT,
        category TEXT,
        company TEXT,
        form TEXT,
        requires_rx INTEGER DEFAULT 0,
        price_box REAL DEFAULT 0,
        price_strip REAL DEFAULT 0,
        units_per_box INTEGER DEFAULT 1,
        unit_kind TEXT DEFAULT '',
        price_unit REAL DEFAULT 0,
        tablets_per_strip INTEGER DEFAULT 0,
        min_strips INTEGER DEFAULT 0,
        stock_strips REAL DEFAULT 0,
        stock_boxes REAL DEFAULT 0,
        stock_all_strips REAL DEFAULT 0,
        stock_all_boxes REAL DEFAULT 0,
        on_server INTEGER DEFAULT 1,
        is_active INTEGER DEFAULT 1,
        updated_at TEXT
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_products_name ON products(name)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_products_barcode ON products(barcode)');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS batches (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        server_id INTEGER,
        product_id INTEGER NOT NULL,
        batch_no TEXT,
        expiry_date TEXT,
        qty_strips INTEGER DEFAULT 0,
        cost_strip REAL DEFAULT 0,
        bonus_qty INTEGER DEFAULT 0,
        branch_id INTEGER,
        supplier_id INTEGER,
        updated_at TEXT
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_batches_product ON batches(product_id)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_batches_expiry ON batches(expiry_date)');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS substitutes (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        product_id INTEGER NOT NULL,
        substitute_id INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS outbox (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        entity TEXT NOT NULL,
        op TEXT NOT NULL,
        local_id INTEGER,
        payload TEXT,
        status TEXT DEFAULT 'pending',
        attempts INTEGER DEFAULT 0,
        last_error TEXT,
        created_at TEXT
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_outbox_status ON outbox(status)');
  }

  /// جداول المرحلة ٣: الفواتير وسطورها (والفواتير المعلّقة).
  static Future<void> _createSaleTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sales (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        server_id INTEGER,
        invoice_no TEXT,
        client_uuid TEXT,
        status TEXT DEFAULT 'completed',
        payment_method TEXT,
        subtotal REAL DEFAULT 0,
        discount REAL DEFAULT 0,
        total REAL DEFAULT 0,
        paid REAL DEFAULT 0,
        change_due REAL DEFAULT 0,
        paid_cash REAL DEFAULT 0,
        paid_card REAL DEFAULT 0,
        paid_wallet REAL DEFAULT 0,
        paid_credit REAL DEFAULT 0,
        customer_id INTEGER,
        user_name TEXT,
        branch_id INTEGER,
        cart_json TEXT,
        created_at TEXT,
        credit_override INTEGER DEFAULT 0,
        credit_override_by TEXT,
        credit_collected REAL DEFAULT 0,
        credit_collected_at TEXT,
        tax_amount REAL DEFAULT 0,
        rounding_amount REAL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sale_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sale_id INTEGER NOT NULL,
        server_id INTEGER,
        product_id INTEGER NOT NULL,
        product_name TEXT,
        batch_id INTEGER,
        qty_strips REAL DEFAULT 0,
        unit TEXT,
        unit_factor REAL DEFAULT 1,
        qty INTEGER DEFAULT 0,
        price REAL DEFAULT 0,
        discount REAL DEFAULT 0,
        total REAL DEFAULT 0
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_sale_items_sale ON sale_items(sale_id)');
  }

  /// جداول المرحلة ٨: الورديات والخزنة والمصروفات.
  static Future<void> _createShiftTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS shifts (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        server_id INTEGER,
        client_uuid TEXT,
        branch_id INTEGER,
        user_name TEXT,
        opening_cash REAL DEFAULT 0,
        counted_cash REAL,
        expected_cash REAL,
        difference REAL,
        status TEXT DEFAULT 'open',
        opened_at TEXT,
        closed_at TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS expenses (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        server_id INTEGER,
        category TEXT,
        amount REAL DEFAULT 0,
        method TEXT DEFAULT 'cash',
        note TEXT,
        shift_id INTEGER,
        user_name TEXT,
        created_at TEXT
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_expenses_created ON expenses(created_at)');
  }

  /// جداول المرحلة ٧: التأمين والمطالبات + المزمنة + المراقبة.
  /// المرحلة ٩: كاش آخر تقرير + مسودات الجرد.
  static Future<void> _createReportTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS report_cache (
        key TEXT PRIMARY KEY,
        payload TEXT,
        fetched_at TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS stocktake_drafts (
        session_id INTEGER NOT NULL,
        line_id INTEGER NOT NULL,
        product_name TEXT,
        batch_no TEXT,
        system_qty REAL,
        counted_qty REAL,
        saved_at TEXT,
        PRIMARY KEY (session_id, line_id)
      )
    ''');
  }

  /// العروض (خصم نسبة على صنف أو فئة) — بتتسحب من السيرفر وبتدخل في الإجمالي.
  static Future<void> _createOfferTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS offers (
        server_id INTEGER PRIMARY KEY,
        title TEXT,
        discount_percent REAL DEFAULT 0,
        category TEXT,
        product_id INTEGER,
        active INTEGER DEFAULT 1,
        updated_at TEXT
      )
    ''');
  }

  /// أسعار الفروع: لكل صنف سعر مختلف في كل فرع (بترجع من bootstrap).
  static Future<void> _createBranchPriceTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS branch_prices (
        branch_id INTEGER NOT NULL,
        product_id INTEGER NOT NULL,
        price_box REAL DEFAULT 0,
        price_strip REAL DEFAULT 0,
        updated_at TEXT,
        PRIMARY KEY (branch_id, product_id)
      )
    ''');
  }

  static Future<void> _createInsuranceTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS insurance_companies (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        server_id INTEGER,
        name TEXT,
        phone TEXT,
        coverage_percent REAL DEFAULT 0,
        active INTEGER DEFAULT 1
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS claims (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        server_id INTEGER,
        sale_id INTEGER,
        sale_code TEXT,
        company_id INTEGER,
        company_name TEXT,
        amount REAL DEFAULT 0,
        status TEXT DEFAULT 'pending',
        created_at TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS chronic_meds (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        server_id INTEGER,
        customer_id INTEGER,
        customer_name TEXT,
        product_id INTEGER,
        product_name TEXT,
        dose TEXT,
        refill_days INTEGER DEFAULT 30,
        next_refill TEXT,
        active INTEGER DEFAULT 1
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS controlled_log (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        server_id INTEGER,
        product_id INTEGER,
        product_name TEXT,
        type TEXT,
        qty_strips INTEGER DEFAULT 0,
        balance_after INTEGER DEFAULT 0,
        note TEXT,
        created_at TEXT
      )
    ''');
  }

  /// جداول المرحلة ٦: الموردون والعملاء.
  static Future<void> _createPartyTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS customers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        server_id INTEGER,
        name TEXT NOT NULL,
        phone TEXT,
        address TEXT,
        credit_limit REAL DEFAULT 0,
        balance REAL DEFAULT 0,
        notes TEXT,
        loyalty_points INTEGER DEFAULT 0,
        active INTEGER DEFAULT 1,
        updated_at TEXT
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_customers_name ON customers(name)');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS suppliers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        server_id INTEGER,
        name TEXT NOT NULL,
        phone TEXT,
        email TEXT,
        address TEXT,
        balance REAL DEFAULT 0,
        bonus_terms TEXT,
        active INTEGER DEFAULT 1,
        updated_at TEXT
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_suppliers_name ON suppliers(name)');
  }

  /// جداول المرحلة ٥: التحويلات بين الفروع.
  static Future<void> _createTransferTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS transfers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        server_id INTEGER,
        code TEXT,
        from_branch_id INTEGER,
        to_branch_id INTEGER,
        status TEXT DEFAULT 'pending',
        note TEXT,
        user_name TEXT,
        created_at TEXT,
        from_name TEXT,
        to_name TEXT,
        approved_by INTEGER DEFAULT 0,
        approved_at TEXT,
        received_at TEXT,
        requested_by INTEGER DEFAULT 0,
        resolved_role TEXT,
        reject_reason TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS transfer_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        transfer_id INTEGER NOT NULL,
        product_id INTEGER NOT NULL,
        product_name TEXT,
        qty_strips INTEGER DEFAULT 0
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_transfer_items ON transfer_items(transfer_id)');
  }

  /// جداول المرحلة ٤: المرتجعات وسطورها.
  static Future<void> _createReturnTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS returns (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        server_id INTEGER,
        sale_id INTEGER NOT NULL,
        invoice_no TEXT,
        total REAL DEFAULT 0,
        reason TEXT,
        user_name TEXT,
        refund_method TEXT DEFAULT 'cash',
        created_at TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS return_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        return_id INTEGER NOT NULL,
        product_id INTEGER NOT NULL,
        product_name TEXT,
        batch_id INTEGER,
        qty_strips INTEGER DEFAULT 0,
        price REAL DEFAULT 0,
        total REAL DEFAULT 0
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_return_items_return ON return_items(return_id)');
  }

  static Future<void> saveLicense(
    LicenseStatus status, {
    String deviceName = '',
    String tenantSlug = '',
  }) async {
    final db = await instance();
    if (db == null) return;
    try {
      await db.insert('license_state', {
        'client_name': status.clientName,
        'plan': status.plan,
        'expires_at': status.expiresAt,
        'effective_status': status.effectiveStatus,
        'device_name': deviceName,
        'tenant_slug': tenantSlug,
        'raw_json': status.raw.toString(),
        'saved_at': DateTime.now().toIso8601String(),
      });
      // كود الصيدلية القصير — بيبدأ بيه رقم الفاتورة والباركود.
      final code = status.code.trim().toUpperCase();
      if (code.isNotEmpty) await _put(db, 'pharmacy_code', code);
      final prefix = status.barcodePrefix.trim();
      if (prefix.isNotEmpty) await _put(db, 'barcode_prefix', prefix);
      await _put(db, 'last_license_check', DateTime.now().toIso8601String());
    } catch (_) {}
  }

  static Future<void> logSession(SessionUser user) async {
    final db = await instance();
    if (db == null) return;
    try {
      await db.insert('session_log', {
        'user_email': user.email,
        'user_name': user.name,
        'role': user.role,
        'saved_at': DateTime.now().toIso8601String(),
      });
    } catch (_) {}
  }

  static Future<String?> get(String key) async {
    final db = await instance();
    if (db == null) return null;
    try {
      final rows = await db.query('app_meta', where: 'key = ?', whereArgs: [key], limit: 1);
      return rows.isEmpty ? null : rows.first['value'] as String?;
    } catch (_) {
      return null;
    }
  }

  static Future<void> set(String key, String value) async {
    final db = await instance();
    if (db == null) return;
    await _put(db, key, value);
  }

  /// مسح حالة الترخيص المحفوظة في القاعدة (مع إعادة التفعيل).
  static Future<void> clearLicenseState() async {
    final db = await instance();
    if (db == null) return;
    await clearLicenseStateOn(db);
  }

  /// نفس المسح على قاعدة معطاة (للاختبارات وللاستخدام الداخلي).
  static Future<void> clearLicenseStateOn(Database db) async {
    try {
      await db.delete('license_state');
    } catch (_) {
      // الجدول مش موجود — مفيش حاجة تتشال.
    }
  }

  /// إعادة تهيئة البيانات المحلية (للمالك): بتمسح الحركات والفواتير والطابور
  /// وتخلي الأصناف والعملاء زي ما هم — بعدها بيعمل pull كامل من السيرفر.
  static Future<void> resetLocalData() async {
    final db = await instance();
    if (db == null) return;
    const tables = [
      'sale_items',
      'sales',
      'return_items',
      'returns',
      'outbox',
      'shifts',
      'expenses',
      'stocktake_lines',
      'stocktake_sessions',
      'transfers',
      'transfer_items',
      'attendance_log',
      // الكتالوج القديم كمان — بيتسحب من السيرفر من جديد بعد المسح.
      'batches',
      'products',
      'branch_prices',
      'offers',
    ];
    for (final table in tables) {
      try {
        await db.delete(table);
      } catch (_) {
        // الجدول مش موجود في النسخة دي — بنكمل.
      }
    }
    try {
      await _put(db, 'last_sync_error', '');
    } catch (_) {}
  }

  /// حذف عملية واحدة من الطابور (المستخدم قرر يسيبها).
  static Future<void> deleteOutbox(int id) async {
    final db = await instance();
    if (db == null) return;
    try {
      await db.delete('outbox', where: 'id = ?', whereArgs: [id]);
    } catch (_) {
      // مش موجودة أصلًا — تمام.
    }
  }

  /// عدد العمليات اللي فشلت نهائيًا (محتاجة تدخل من المستخدم).
  static Future<int> failedOutboxCount() async {
    final db = await instance();
    if (db == null) return 0;
    try {
      final rows = await db.rawQuery("SELECT COUNT(*) AS c FROM outbox WHERE status = 'failed'");
      return (rows.first['c'] as num?)?.toInt() ?? 0;
    } catch (_) {
      return 0;
    }
  }

  /// أسباب فشل العمليات — للعرض في «شوف التفاصيل».
  static Future<List<({int id, String entity, String error})>> outboxFailures() async {
    final db = await instance();
    if (db == null) return const [];
    try {
      final rows = await db.query('outbox',
          columns: ['id', 'entity', 'last_error'],
          where: "status = 'failed'",
          orderBy: 'id DESC',
          limit: 20);
      return [
        for (final r in rows)
          (
            id: (r['id'] as num).toInt(),
            entity: (r['entity'] ?? '').toString(),
            error: (r['last_error'] ?? '').toString(),
          ),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// إرجاع العمليات الفاشلة للطابور لمحاولة تانية.
  static Future<int> requeueFailed() async {
    final db = await instance();
    if (db == null) return 0;
    try {
      return await db.update('outbox', {'status': 'pending', 'attempts': 0},
          where: "status = 'failed'");
    } catch (_) {
      return 0;
    }
  }

  /// عدد العمليات المستنية المزامنة في الطابور المحلي.
  static Future<int> pendingOutboxCount() async {
    final db = await instance();
    if (db == null) return 0;
    try {
      final rows = await db.rawQuery("SELECT COUNT(*) AS c FROM outbox WHERE status = 'pending'");
      return (rows.first['c'] as num?)?.toInt() ?? 0;
    } catch (_) {
      return 0;
    }
  }

  static Future<void> _put(Database db, String key, String value) async {
    await db.insert('app_meta', {
      'key': key,
      'value': value,
      'updated_at': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }
}
