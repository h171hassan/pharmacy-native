import 'package:flutter/material.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../data/complaints_repository.dart';
import '../../widgets/common.dart';

Map<String, String> get complaintStatusLabels => {
      'new': tr('جديدة'),
      'in_progress': tr('قيد المتابعة'),
      'resolved': tr('تم الحل'),
    };

List<String> get complaintTypes => [tr('شكوى'), tr('استفسار'), tr('اقتراح'), tr('طلب دواء')];

/// الشكاوى والتواصل — نفس تبويب الموقع: تسجيل شكوى/رسالة عميل، والرد وحلها.
class ComplaintsScreen extends StatefulWidget {
  const ComplaintsScreen({super.key, this.repository});
  final ComplaintsRepository? repository;

  @override
  State<ComplaintsScreen> createState() => _ComplaintsScreenState();
}

class _ComplaintsScreenState extends State<ComplaintsScreen> {
  late final ComplaintsRepository _repo = widget.repository ?? ComplaintsRepository();
  List<Map<String, dynamic>>? _rows;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await _repo.list();
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = ComplaintsRepository.errorText(e);
        _loading = false;
      });
    }
  }

  String _str(dynamic v) => v == null ? '' : v.toString();

  Future<void> _newComplaint() async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _NewComplaintSheet(repository: _repo),
    );
    if (ok == true) await _load();
  }

  Future<void> _reply(Map<String, dynamic> row) async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ReplySheet(
        repository: _repo,
        id: (row['id'] as num?)?.toInt() ?? 0,
        customer: _str(row['name']),
        message: _str(row['message']),
      ),
    );
    if (ok == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('الشكاوى والتواصل')),
        actions: [
          IconButton(
            tooltip: tr('تحديث'),
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _newComplaint,
        icon: const Icon(Icons.add_rounded),
        label: Text(tr('تسجيل شكوى / رسالة عميل')),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: Builder(
          builder: (context) {
            if (_loading && _rows == null) return const Center(child: CircularProgressIndicator());
            if (_error != null && _rows == null) {
              return ListView(padding: const EdgeInsets.all(20), children: [
                ErrorBanner(_error!),
                const SizedBox(height: 12),
                FilledButton(onPressed: _load, child: Text(tr('إعادة المحاولة'))),
              ]);
            }
            final rows = _rows ?? const <Map<String, dynamic>>[];
            if (rows.isEmpty) {
              return ListView(padding: const EdgeInsets.all(24), children: [
                Text(tr('مفيش شكاوى أو رسائل لحد دلوقتي'),
                    textAlign: TextAlign.center, style: TextStyle(color: PharmColors.mutedOf(context))),
              ]);
            }
            return ListView.builder(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 90),
              itemCount: rows.length,
              itemBuilder: (_, i) {
                final row = rows[i];
                final status = _str(row['status']);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: PharmCard(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(_str(row['code']),
                                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                            ),
                            InfoPill(text: tr(complaintStatusLabels[status] ?? status)),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(_str(row['name']), style: const TextStyle(fontSize: 13.5)),
                        Text(
                          [_str(row['phone']), _str(row['type'])].where((s) => s.trim().isNotEmpty).join(' · '),
                          style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context)),
                        ),
                        if (_str(row['message']).isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(_str(row['message']), style: const TextStyle(fontSize: 12.5)),
                          ),
                        if (_str(row['reply']).isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(trf('الرد: {reply}', {'reply': _str(row['reply'])}),
                                style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context))),
                          ),
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton(onPressed: () => _reply(row), child: Text(tr('رد وحل'))),
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _NewComplaintSheet extends StatefulWidget {
  const _NewComplaintSheet({required this.repository});
  final ComplaintsRepository repository;

  @override
  State<_NewComplaintSheet> createState() => _NewComplaintSheetState();
}

class _NewComplaintSheetState extends State<_NewComplaintSheet> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _message = TextEditingController();
  String _type = complaintTypes.first;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_message.text.trim().isEmpty) {
      setState(() => _error = tr('نص الشكوى مطلوب.'));
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.create(
        name: _name.text.trim(),
        phone: _phone.text.trim(),
        type: _type,
        message: _message.text.trim(),
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = ComplaintsRepository.errorText(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) => _Sheet(
        title: tr('تسجيل شكوى / رسالة'),
        saving: _saving,
        error: _error,
        onSave: _save,
        children: [
          TextField(controller: _name, decoration: InputDecoration(labelText: tr('اسم العميل'))),
          TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: tr('الهاتف'))),
          DropdownButtonFormField<String>(
            initialValue: _type,
            decoration: InputDecoration(labelText: tr('النوع')),
            items: [for (final t in complaintTypes) DropdownMenuItem(value: t, child: Text(tr(t)))],
            onChanged: (v) => setState(() => _type = v ?? complaintTypes.first),
          ),
          TextField(
            controller: _message,
            maxLines: 3,
            decoration: InputDecoration(labelText: tr('نص الشكوى / الرسالة')),
          ),
        ],
      );
}

class _ReplySheet extends StatefulWidget {
  const _ReplySheet({
    required this.repository,
    required this.id,
    required this.customer,
    required this.message,
  });

  final ComplaintsRepository repository;
  final int id;
  final String customer;
  final String message;

  @override
  State<_ReplySheet> createState() => _ReplySheetState();
}

class _ReplySheetState extends State<_ReplySheet> {
  final _reply = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _reply.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_reply.text.trim().isEmpty) {
      setState(() => _error = tr('اكتب الرد الأول.'));
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.resolve(id: widget.id, reply: _reply.text.trim());
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = ComplaintsRepository.errorText(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) => _Sheet(
        title: trf('الرد على {name}', {'name': widget.customer}),
        saving: _saving,
        error: _error,
        onSave: _save,
        saveLabel: tr('رد وحل'),
        children: [
          Text(widget.message, style: TextStyle(fontSize: 12.5, color: PharmColors.mutedOf(context))),
          TextField(controller: _reply, maxLines: 3, decoration: InputDecoration(labelText: tr('الرد على العميل'))),
        ],
      );
}

class _Sheet extends StatelessWidget {
  const _Sheet({
    required this.title,
    required this.children,
    required this.onSave,
    required this.saving,
    this.error,
    this.saveLabel,
  });

  final String title;
  final List<Widget> children;
  final VoidCallback onSave;
  final bool saving;
  final String? error;
  final String? saveLabel;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              ...children,
              if (error != null) ...[
                const SizedBox(height: 8),
                ErrorBanner(error!),
              ],
              const SizedBox(height: 12),
              FilledButton(onPressed: saving ? null : onSave, child: Text(saveLabel ?? tr('حفظ'))),
            ],
          ),
        ),
      ),
    );
  }
}
