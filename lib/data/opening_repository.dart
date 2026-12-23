import 'api_client.dart';

/// سطر في شاشة الأرصدة الافتتاحية: القيمة الفعلية (فيزيائي)، رصيد الدفاتر،
/// والفرق بينهم اللي بيتحول لقيد افتتاحي.
class OpeningLine {
  const OpeningLine({
    required this.code,
    required this.name,
    this.kind = '',
    this.physical,
    this.ledger,
    this.opening,
    this.note = '',
  });

  final String code;
  final String name;

  /// inventory / receivable / payable / cash / bank / equity
  final String kind;
  final double? physical;
  final double? ledger;

  /// الفرق اللي هيتقيد (فيزيائي − دفاتر) — جاي من السيرفر.
  final double? opening;
  final String note;

  bool get isCashOrBank => kind == 'cash' || kind == 'bank';
  bool get isEquity => kind == 'equity' || code == '3010';

  factory OpeningLine.fromJson(Map<String, dynamic> j) {
    double? num_(Object? v) {
      if (v == null) return null;
      if (v is num) return v.toDouble();
      final text = v.toString().trim();
      if (text.isEmpty) return null;
      return double.tryParse(text.replaceAll(',', ''));
    }

    return OpeningLine(
      code: (j['account_code'] ?? j['code'] ?? '').toString(),
      name: (j['name'] ?? j['account_name'] ?? '').toString(),
      kind: (j['kind'] ?? j['type'] ?? '').toString(),
      physical: num_(j['physical'] ?? j['physical_value'] ?? j['counted']),
      ledger: num_(j['ledger'] ?? j['ledger_value']),
      opening: num_(j['opening'] ?? j['opening_amount'] ?? j['difference']),
      note: (j['note'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'account_code': code,
        'name': name,
        'kind': kind,
        'physical': physical,
        'ledger': ledger,
        'opening': opening,
        'note': note,
      };
}

/// رد `GET /api/accounting/opening`.
class OpeningBalances {
  const OpeningBalances({
    required this.asOf,
    required this.lines,
    this.equity,
    this.exists = false,
    this.entryCode = '',
    this.cash,
    this.bank,
  });

  final String asOf;
  final List<OpeningLine> lines;

  /// سطر موازنة حقوق الملكية (3010) لو جاي منفصل.
  final OpeningLine? equity;

  /// فيه قيد افتتاحي بالفعل؟
  final bool exists;
  final String entryCode;
  final double? cash;
  final double? bank;

  List<OpeningLine> get allLines => [
        ...lines,
        if (equity != null) equity!,
      ];

  factory OpeningBalances.fromJson(Map<String, dynamic> j) {
    final rawLines = j['lines'];
    final lines = <OpeningLine>[];
    OpeningLine? equity;
    if (rawLines is List) {
      for (final raw in rawLines.whereType<Map>()) {
        final line = OpeningLine.fromJson(Map<String, dynamic>.from(raw));
        if (line.isEquity) {
          equity = line;
        } else {
          lines.add(line);
        }
      }
    }
    final eq = j['equity'] ?? j['equity_line'];
    if (eq is Map) {
      equity = OpeningLine.fromJson({...Map<String, dynamic>.from(eq), 'kind': 'equity'});
    }
    double? num_(Object? v) {
      if (v == null) return null;
      if (v is num) return v.toDouble();
      final text = v.toString().trim();
      return text.isEmpty ? null : double.tryParse(text.replaceAll(',', ''));
    }

    return OpeningBalances(
      asOf: (j['as_of'] ?? '').toString(),
      lines: lines,
      equity: equity,
      exists: j['exists'] == true || j['opening_exists'] == true,
      entryCode: (j['entry_code'] ?? j['code'] ?? '').toString(),
      cash: num_(j['cash']),
      bank: num_(j['bank']),
    );
  }
}

/// نتيجة ترحيل قيد الافتتاح.
class OpeningPostResult {
  const OpeningPostResult({required this.ok, this.message = '', this.exists = false, this.entryCode = ''});

  final bool ok;
  final String message;

  /// السيرفر رفض لأن فيه قيد افتتاحي بالفعل (409 opening_exists).
  final bool exists;
  final String entryCode;
}

/// مستودع الأرصدة الافتتاحية — كل الحساب على السيرفر، والتطبيق بيبعت الأرقام
/// المعدّلة بس (مفيش أي حساب افتتاحي محلي).
class OpeningRepository {
  OpeningRepository({this.api});

  ApiClient? api;

  Future<ApiClient> _client() async {
    final client = api ?? await ApiClient.fromSettings();
    api = client;
    return client;
  }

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

  /// ترحيل قيد الافتتاح. `replace` بيسمح بالكتابة فوق قيد موجود.
  Future<OpeningPostResult> post({
    required String asOf,
    required List<OpeningLine> lines,
    bool replace = false,
  }) async {
    final client = await _client();
    final body = {
      'as_of': asOf,
      'lines': [
        for (final line in lines)
          if (line.code.trim().isNotEmpty && (line.opening ?? 0) != 0)
            {
              'account_code': line.code.trim(),
              // الرصيد الموجب مدين، والسالب دائن — والسيرفر هو اللي بيتحقق.
              'debit': (line.opening ?? 0) > 0 ? (line.opening ?? 0).abs() : 0,
              'credit': (line.opening ?? 0) < 0 ? (line.opening ?? 0).abs() : 0,
              if (line.note.trim().isNotEmpty) 'note': line.note.trim(),
            },
      ],
      if (replace) 'replace': true,
    };
    try {
      final res = await client.raw('POST', '/api/accounting/opening', body: body);
      final code = (res['entry_code'] ?? res['code'] ?? '').toString();
      return OpeningPostResult(ok: true, entryCode: code);
    } on ApiException catch (e) {
      final exists = e.status == 409 || e.code == 'opening_exists';
      return OpeningPostResult(
        ok: false,
        message: e.message,
        exists: exists,
        entryCode: (e.data['entry_code'] ?? e.data['code'] ?? '').toString(),
      );
    }
  }
}
