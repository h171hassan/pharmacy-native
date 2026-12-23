import 'api_client.dart';

/// بند في القيد المقترح (`proposed`) — السيرفر هو اللي بيحسبه.
class OpeningLine {
  const OpeningLine({
    required this.code,
    required this.name,
    this.debit = 0,
    this.credit = 0,
  });

  final String code;
  final String name;
  final double debit;
  final double credit;

  factory OpeningLine.fromJson(Map<String, dynamic> j) {
    return OpeningLine(
      code: (j['account_code'] ?? j['code'] ?? '').toString(),
      name: (j['name'] ?? j['account_name'] ?? '').toString(),
      debit: _num(j['debit']) ?? 0,
      credit: _num(j['credit']) ?? 0,
    );
  }
}

/// سطر في `detail`: المعدود، رصيد الدفاتر، والفرق اللي هيتقيد.
class OpeningDetail {
  const OpeningDetail({required this.key, this.counted, this.ledger, this.opening});

  /// inventory / receivables / payables / cash / bank
  final String key;
  final double? counted;
  final double? ledger;
  final double? opening;

  factory OpeningDetail.fromJson(String key, Map<String, dynamic> j) => OpeningDetail(
        key: key,
        counted: _num(j['counted']),
        ledger: _num(j['ledger']),
        opening: _num(j['opening']),
      );
}

/// صنف عليه كمية مخزون بتكلفة صفر — محتاج تكلفة قبل ما افتتاحي المخزون يبقى صح.
class NoCostItem {
  const NoCostItem({required this.id, required this.name, this.qty = 0, this.value = 0});

  final int id;
  final String name;
  final double qty;
  final double value;

  factory NoCostItem.fromJson(Map<String, dynamic> j) => NoCostItem(
        id: (j['id'] as num?)?.toInt() ?? 0,
        name: (j['name'] ?? '').toString(),
        qty: _num(j['qty']) ?? 0,
        value: _num(j['value']) ?? 0,
      );
}

/// قيد الافتتاح اليدوي المسجَّل بالفعل (لو موجود).
class PostedOpening {
  const PostedOpening({this.id = 0, this.code = '', this.entryDate = ''});

  final int id;
  final String code;
  final String entryDate;

  factory PostedOpening.fromJson(Map<String, dynamic> j) => PostedOpening(
        id: (j['id'] as num?)?.toInt() ?? 0,
        code: (j['code'] ?? '').toString(),
        entryDate: (j['entry_date'] ?? '').toString(),
      );
}

double? _num(Object? v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  final text = v.toString().trim();
  if (text.isEmpty) return null;
  return double.tryParse(text.replaceAll(',', ''));
}

/// رد `GET /api/accounting/opening`.
class OpeningBalances {
  const OpeningBalances({
    required this.asOf,
    this.posted,
    this.proposed = const [],
    this.noCostItems = const [],
    this.details = const [],
    this.equity,
    this.totalDebit,
    this.totalCredit,
  });

  final String asOf;

  /// القيد اليدوي المسجَّل (null لو مفيش).
  final PostedOpening? posted;

  /// البنود اللي السيرفر بيقترحها.
  final List<OpeningLine> proposed;
  final List<NoCostItem> noCostItems;
  final List<OpeningDetail> details;
  final double? equity;
  final double? totalDebit;
  final double? totalCredit;

  bool get hasPosted => posted != null;

  factory OpeningBalances.fromJson(Map<String, dynamic> j) {
    final proposed = <OpeningLine>[];
    for (final raw in (j['proposed'] as List?) ?? const []) {
      if (raw is Map) proposed.add(OpeningLine.fromJson(Map<String, dynamic>.from(raw)));
    }
    final noCost = <NoCostItem>[];
    for (final raw in (j['no_cost_items'] as List?) ?? const []) {
      if (raw is Map) noCost.add(NoCostItem.fromJson(Map<String, dynamic>.from(raw)));
    }
    final details = <OpeningDetail>[];
    final rawDetail = j['detail'];
    if (rawDetail is Map) {
      for (final entry in rawDetail.entries) {
        if (entry.value is Map) {
          details.add(OpeningDetail.fromJson(
              entry.key.toString(), Map<String, dynamic>.from(entry.value as Map)));
        }
      }
    }
    final postedRaw = j['posted'];
    final totals = j['totals'];
    return OpeningBalances(
      asOf: (j['as_of'] ?? '').toString(),
      posted: postedRaw is Map ? PostedOpening.fromJson(Map<String, dynamic>.from(postedRaw)) : null,
      proposed: proposed,
      noCostItems: noCost,
      details: details,
      equity: _num(j['equity']),
      totalDebit: totals is Map ? _num(totals['debit']) : null,
      totalCredit: totals is Map ? _num(totals['credit']) : null,
    );
  }
}

/// نتيجة ترحيل قيد الافتاح.
class OpeningPostResult {
  const OpeningPostResult({
    required this.ok,
    this.message = '',
    this.exists = false,
    this.forbidden = false,
    this.entryCode = '',
  });

  final bool ok;
  final String message;

  /// السيرفر رفض لأن فيه قيد افتتاحي بالفعل (409 opening_exists).
  final bool exists;

  /// الدور أقل من manager (403).
  final bool forbidden;
  final String entryCode;
}

/// مستودع الأرصدة الافتتاحية — كل الحساب على السيرفر.
///
/// التطبيق بيبعت `cash` و`bank` بس في POST، والسيرفر بيحسب المخزون والعملاء
/// والموردين والفرق على 3010 لوحده. مفيش أي حساب محلي.
class OpeningRepository {
  OpeningRepository({this.api});

  ApiClient? api;

  Future<ApiClient> _client() async {
    final client = api ?? await ApiClient.fromSettings();
    api = client;
    return client;
  }

  /// GET: بيرجّع المقترح والتفاصيل. `cash`/`bank` اختياريين — من غيرهم
  /// السيرفر بيستخدم أرصدة الدفاتر (يعني الفرق صفر).
  Future<OpeningBalances> fetch({required String asOf, double? cash, double? bank}) async {
    final client = await _client();
    final query = <String>[
      'as_of=$asOf',
      if (cash != null) 'cash=${cash.toStringAsFixed(2)}',
      if (bank != null) 'bank=${bank.toStringAsFixed(2)}',
    ].join('&');
    final res = await client.raw('GET', '/api/accounting/opening?$query');
    return OpeningBalances.fromJson(res);
  }

  /// POST: `cash` و`bank` بس. `replace` بيمسح القيد اليدوي القديم ويكتب الجديد.
  Future<OpeningPostResult> post({
    required String asOf,
    required double cash,
    required double bank,
    bool replace = false,
  }) async {
    final client = await _client();
    final body = <String, dynamic>{
      'as_of': asOf,
      'cash': double.parse(cash.toStringAsFixed(2)),
      'bank': double.parse(bank.toStringAsFixed(2)),
      if (replace) 'replace': true,
    };
    try {
      final res = await client.raw('POST', '/api/accounting/opening', body: body);
      final code = (res['entry_code'] ?? res['code'] ?? '').toString();
      return OpeningPostResult(ok: true, entryCode: code);
    } on ApiException catch (e) {
      return OpeningPostResult(
        ok: false,
        message: e.message,
        exists: e.status == 409 || e.code == 'opening_exists',
        forbidden: e.status == 403,
        entryCode: (e.data['entry_code'] ?? e.data['code'] ?? '').toString(),
      );
    }
  }
}
