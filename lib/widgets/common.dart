import 'package:flutter/material.dart';

import '../app/i18n.dart';
import '../app/theme.dart';

/// شعار النظام: مربع أخضر بحواف مدورة + أيقونة صيدلية.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 72});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: const Color(0xFFFFFFFF),
        borderRadius: BorderRadius.circular(size * 0.24),
        boxShadow: [
          BoxShadow(
            color: PharmColors.primaryOf(context).withValues(alpha: 0.28),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Image.asset(
        'assets/icon/logo_1024.png',
        width: size,
        height: size,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, __, ___) =>
            Icon(Icons.local_pharmacy_rounded, color: Colors.white, size: size * 0.55),
      ),
    );
  }
}

/// خلفية موحدة لشاشات التفعيل والدخول.
class AuthBackground extends StatelessWidget {
  const AuthBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: dark
              ? const [Color(0xFF101B18), Color(0xFF0E1715), Color(0xFF0B1210)]
              : const [PharmColors.mint, PharmColors.bg, Colors.white],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// كارت أبيض بحدود رقيقة — نفس شكل كروت الواجهة الحالية.
class PharmCard extends StatelessWidget {
  const PharmCard({super.key, required this.child, this.padding = const EdgeInsets.all(22), this.onTap});

  final Widget child;
  final EdgeInsetsGeometry padding;

  /// لو موجود، الكارت كله بيتضغط.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final surface = dark ? const Color(0xFF1B2724) : Colors.white;
    final card = Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: dark ? const Color(0xFF2C3B37) : PharmColors.lineOf(context)),
        boxShadow: [
          BoxShadow(
            color: PharmColors.primaryOf(context).withValues(alpha: 0.06),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      // Material شفاف جوه الكارت: من غيره أي ListTile جوه كارت ملون بيطلع
      // assertion «ListTile background color or ink splashes may be invisible»
      // والـink splashes بتختفي فعلًا على الجهاز.
      child: Material(type: MaterialType.transparency, child: child),
    );
    if (onTap == null) return card;
    return InkWell(borderRadius: BorderRadius.circular(20), onTap: onTap, child: card);
  }
}

class FieldLabel extends StatelessWidget {
  const FieldLabel(this.text, {super.key, this.hint});

  final String text;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, top: 4),
      child: Row(
        children: [
          Text(text, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
          if (hint != null) ...[
            SizedBox(width: 8),
            Flexible(
              child: Text(hint!,
                  style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 12.5),
                  overflow: TextOverflow.ellipsis),
            ),
          ],
        ],
      ),
    );
  }
}

/// رسالة خطأ حمراء داخل صندوق فاتح.
class ErrorBanner extends StatelessWidget {
  const ErrorBanner(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFDEDEC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFF5B7B1)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline_rounded, color: PharmColors.dangerOf(context), size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(message,
                style: TextStyle(color: PharmColors.dangerOf(context), height: 1.5, fontSize: 13.5)),
          ),
        ],
      ),
    );
  }
}

/// شريحة معلومات صغيرة (خطة، حالة، دور...).
class InfoPill extends StatelessWidget {
  const InfoPill({
    super.key,
    required this.text,
    this.icon,
    this.color,
    this.filled = false,
  });

  final String text;
  final IconData? icon;
  final Color? color;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    // من غير لون صريح: بناخد لون الثيم اللي المستخدم اختاره.
    final color = this.color ?? PharmColors.primaryOf(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: filled ? color : color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 15, color: filled ? Colors.white : color),
            const SizedBox(width: 6),
          ],
          // النص الطويل كان بيطلع بره الشارة (overflow) على العروض الضيقة —
          // بقى بيلتف جوه الشارة بدل ما يخرج.
          Flexible(
            child: Text(
              text,
              softWrap: true,
              style: TextStyle(
                color: filled ? Colors.white : color,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// زرار أساسي بحالة تحميل.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: busy ? null : onPressed,
      child: busy
          ? const SizedBox(
              height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
          : Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[Icon(icon, size: 20), const SizedBox(width: 8)],
                // النص لازم يكون مرن: من غير Flexible أي ليبل أطول من الزر بيطلع
                // overflow (46px على شاشة 360 في الأرصدة الافتتاحية).
                Flexible(
                  child: Text(label, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
    );
  }
}

/// حالة فاضية موحّدة: أيقونة + رسالة + زر تحديث اختياري.
/// بتُستخدم في كل الشاشات اللي بتعرض قوايم من السيرفر.
class EmptyState extends StatelessWidget {
  const EmptyState(this.message, {super.key, this.icon = Icons.inbox_outlined, this.onRefresh, this.hint});
  final String message;
  final IconData icon;
  final String? hint;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 36, color: PharmColors.mutedOf(context)),
            const SizedBox(height: 10),
            Text(message,
                textAlign: TextAlign.center,
                style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 13)),
            if (hint != null) ...[
              const SizedBox(height: 4),
              Text(hint!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11)),
            ],
            if (onRefresh != null) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: onRefresh,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: Text(tr('تحديث'), style: const TextStyle(fontSize: 12)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
