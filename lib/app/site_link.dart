import '../data/storage.dart';

/// لينك الصيدلية اللي زرار «الانتقال للموقع» بيفتحه.
///
/// نفس الدومين + `?t=<slug>` — السيستم بيفتح الصيدلية بالبارامتر ده، وهو
/// نفسه اللي التطبيق بيبعته مع كل طلب (`ApiClient._uri`). الـslug بييجي من
/// رد السيرفر (`bootstrap.tenant.slug`) وبيتحفظ في [AppSettings.tenantSlug].
///
/// مفيش slug (حساب منصة/مالك عام) → بنرجع العنوان زي ما هو من غير `t`.
String pharmacySiteUrl(AppSettings settings) {
  final raw = settings.serverUrl.trim();
  if (raw.isEmpty) return '';
  final withScheme = raw.startsWith('http://') || raw.startsWith('https://') ? raw : 'https://$raw';
  // سلاشات زيادة في آخر العنوان بتتشال قبل التحليل.
  final trimmed = withScheme.replaceFirst(RegExp(r'/+$'), '');
  final uri = Uri.tryParse(trimmed);
  if (uri == null) return '';
  final slug = settings.tenantSlug.trim();
  // مسار فاضي بيتكتب '/' صريح عشان اللينك يبقى زي الموقع بالظبط.
  final base = uri.path.isEmpty ? uri.replace(path: '/') : uri;
  if (slug.isEmpty) return base.toString();
  return base.replace(queryParameters: {
    ...base.queryParameters,
    't': slug,
  }).toString();
}
