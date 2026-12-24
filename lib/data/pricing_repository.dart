import 'dart:convert';

import 'package:sqflite/sqflite.dart' hide Batch;

import 'local_db.dart';
import 'pricing_math.dart';

/// إعدادات التسعير اللي بتيجي من السيرفر وبتأثر على الإجمالي.
class PricingSettings {
  const PricingSettings({this.taxRate = 0, this.taxIncluded = false, this.roundingStep = 0});

  final double taxRate;
  final bool taxIncluded;
  final double roundingStep;

  factory PricingSettings.fromMap(Map<String, dynamic> m) => PricingSettings(
        taxRate: _num(m['tax_rate']),
        // غياب المفتاح = شاملة (زي السيرفر)، و'0' صريح = مضافة.
        taxIncluded: m['tax_included'] == null || '${m['tax_included']}'.trim().isEmpty
            ? true
            : '${m['tax_included']}' == '1',
        roundingStep: _num(m['price_rounding']),
      );

  Map<String, dynamic> toMap() => {
        'tax_rate': taxRate,
        'tax_included': taxIncluded ? '1' : '0',
        'price_rounding': roundingStep,
      };
}

double _num(Object? v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString().trim()) ?? 0;
}

/// العروض وإعدادات التسعير المحفوظة محليًا (بتتسحب مع بيانات النظام).
class PricingRepository {
  PricingRepository({this.db});

  Database? db;

  Future<Database?> get _db async => db ?? await LocalDb.instance();

  Future<List<Offer>> offers() async {
    final database = await _db;
    if (database == null) return const [];
    final rows = await database.query('offers', where: 'active = 1');
    return rows.map(Offer.fromDb).toList();
  }

  Future<PricingSettings> settings() async {
    final database = await _db;
    if (database == null) return const PricingSettings();
    final rows = await database.query('app_meta', where: 'key = ?', whereArgs: ['pricing_settings'], limit: 1);
    if (rows.isEmpty) return const PricingSettings();
    try {
      final map = jsonDecode(rows.first['value'] as String) as Map<String, dynamic>;
      return PricingSettings.fromMap(map);
    } catch (_) {
      return const PricingSettings();
    }
  }
}
