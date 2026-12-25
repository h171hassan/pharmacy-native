import 'package:flutter/material.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../data/journal_repository.dart';
import '../../widgets/common.dart';

/// قيد يدوي متوازن — نفس اللي الموقع بيعمله من `newJournal()`.
class JournalEntryScreen extends StatefulWidget {
  const JournalEntryScreen({super.key, this.repository});

  final JournalRepository? repository;

  @override
  State<JournalEntryScreen> createState() => _JournalEntryScreenState();
}

class _JournalEntryScreenState extends State<JournalEntryScreen> {
  late final JournalRepository _repo = widget.repository ?? JournalRepository();
  final _description = TextEditingController();
  final _debit = TextEditingController();
  final _credit = TextEditingController();
  final _amount = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _description.dispose();
    _debit.dispose();
    _credit.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    final description = _description.text.trim();
    final debit = _debit.text.trim();
    final credit = _credit.text.trim();
    final amount = double.tryParse(_amount.text.trim().replaceAll(',', '.')) ?? 0;
    if (description.isEmpty) {
      setState(() => _error = tr('اكتب وصف القيد'));
      return;
    }
    if (debit.isEmpty || credit.isEmpty) {
      setState(() => _error = tr('اكتب كود الحساب المدين والدائن'));
      return;
    }
    if (debit == credit) {
      setState(() => _error = tr('الحساب المدين والدائن لازم يختلفوا'));
      return;
    }
    if (amount <= 0) {
      setState(() => _error = tr('المبلغ لازم يكون أكبر من صفر'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _repo.createEntry(
        description: description,
        debitAccount: debit,
        creditAccount: credit,
        amount: amount,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('تم حفظ القيد'))));
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('قيد يدوي متوازن'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_error != null) ...[ErrorBanner(_error!), const SizedBox(height: 12)],
          PharmCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FieldLabel(tr('الوصف')),
                TextField(
                  controller: _description,
                  decoration: InputDecoration(hintText: tr('مثال: إيداع خزنة في البنك')),
                ),
                const SizedBox(height: 14),
                FieldLabel(tr('حساب مدين')),
                TextField(
                  controller: _debit,
                  keyboardType: TextInputType.number,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(hintText: '1010'),
                ),
                const SizedBox(height: 14),
                FieldLabel(tr('حساب دائن')),
                TextField(
                  controller: _credit,
                  keyboardType: TextInputType.number,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(hintText: '4010'),
                ),
                const SizedBox(height: 14),
                FieldLabel(tr('المبلغ')),
                TextField(
                  controller: _amount,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(hintText: '0.00'),
                ),
                const SizedBox(height: 18),
                PrimaryButton(
                  label: tr('حفظ القيد'),
                  icon: Icons.save_outlined,
                  busy: _busy,
                  onPressed: _save,
                ),
                const SizedBox(height: 8),
                Text(
                  tr('القيد بيتسجل بسطرين متساويين: المدين = الدائن.'),
                  style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
