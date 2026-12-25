import 'api_client.dart';

/// قيد يدوي متوازن — نفس عقد الموقع:
/// `POST /api/accounting/entry {description, lines:[{account_code, debit, credit}]}`
class JournalRepository {
  JournalRepository({this.api});

  ApiClient? api;

  Future<ApiClient> _client() async => api ?? await ApiClient.fromSettings();

  /// بترجع رسالة السيرفر عند النجاح لو موجودة، وإلا null.
  Future<String?> createEntry({
    required String description,
    required String debitAccount,
    required String creditAccount,
    required double amount,
  }) async {
    final client = await _client();
    final res = await client.raw('POST', '/api/accounting/entry', body: {
      'description': description,
      'lines': [
        {'account_code': debitAccount, 'debit': amount, 'credit': 0},
        {'account_code': creditAccount, 'debit': 0, 'credit': amount},
      ],
    });
    final code = (res['code'] ?? '').toString();
    return code.isEmpty ? null : code;
  }
}
