import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/pricing_math.dart';
import 'package:pharmacy_native/data/pricing_repository.dart';

/// الضريبة زي السيرفر: السعر شامل ١٤٪، والضريبة = الإجمالي × 14/114.
///
/// الأرقام من فواتير حقيقية على السيرفر (TT03-000098 وTT03-000114).
void main() {
  group('إعدادات الضريبة', () {
    test('غياب tax_included = شاملة (زي السيرفر)، و0 صريح = مضافة', () {
      expect(PricingSettings.fromMap({'tax_rate': 14}).taxIncluded, isTrue);
      expect(PricingSettings.fromMap({'tax_rate': 14, 'tax_included': ''}).taxIncluded, isTrue);
      expect(PricingSettings.fromMap({'tax_rate': 14, 'tax_included': '1'}).taxIncluded, isTrue);
      expect(PricingSettings.fromMap({'tax_rate': 14, 'tax_included': '0'}).taxIncluded, isFalse);
    });
  });

  group('حساب الضريبة شامل السعر', () {
    test('TT03-000098: 120.75 → ضريبة 14.83 والإجمالي 120.75', () {
      final t = computeTotals(
        const [
          PricingLine(productId: 1, category: '', unitPrice: 15.9167, qty: 3),
          PricingLine(productId: 2, category: '', unitPrice: 41, qty: 1),
          PricingLine(productId: 3, category: '', unitPrice: 32, qty: 1),
        ],
        taxRate: 14,
        taxIncluded: true,
      );
      expect(t.subtotal, 120.75);
      expect(t.taxAmount, 14.83);
      expect(t.total, 120.75, reason: 'الإجمالي = الصافي، الضريبة جوّه السعر');
    });

    test('TT03-000114: 96.00 → ضريبة 11.79 والإجمالي 96.00', () {
      final t = computeTotals(
        const [PricingLine(productId: 3, category: '', unitPrice: 32, qty: 3)],
        taxRate: 14,
        taxIncluded: true,
      );
      expect(t.subtotal, 96);
      expect(t.taxAmount, 11.79);
      expect(t.total, 96);
    });

    test('لو اتحسبت مضافة بيبقى الفرق واضح: 120.75 + 14% = 137.66', () {
      final t = computeTotals(
        const [PricingLine(productId: 1, category: '', unitPrice: 120.75, qty: 1)],
        taxRate: 14,
        taxIncluded: false,
      );
      expect(t.total, 137.66, reason: 'ده اللي كان هيحصل لو الضريبة اتجمعت فوق السعر');
    });
  });

  group('الإجمالي = الصافي − الخصم + التقريب (بدون شحن)', () {
    test('خصم يدوي: 189 − 10 = 179 زي DREMAN-000009', () {
      final t = computeTotals(
        const [PricingLine(productId: 1, category: '', unitPrice: 189, qty: 1)],
        manualDiscount: 10,
        taxRate: 14,
        taxIncluded: true,
      );
      expect(t.total, 179);
    });

    test('التقريب بيتطبق على الإجمالي النهائي', () {
      final t = computeTotals(
        const [PricingLine(productId: 1, category: '', unitPrice: 96.30, qty: 1)],
        taxRate: 14,
        taxIncluded: true,
        roundingStep: 0.5,
      );
      expect(t.total, 96.5);
      expect(t.roundingAmount, 0.2);
    });
  });
}
