import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../data/delivery_models.dart';
import '../../data/delivery_repository.dart';
import '../../data/product_repository.dart';
import '../../data/rx_image.dart';
import '../../widgets/common.dart';
import 'order_items_editor.dart';

/// الروشتات — نفس تبويب الموقع: استلام روشتة (حضور/هاتف/واتساب) بصورتها،
/// ومراجعة الصيدلي بتحويلها لطلب توصيل ببنود يدوية أو رفضها بملاحظة.
class RxRequestsScreen extends StatefulWidget {
  const RxRequestsScreen({
    super.key,
    this.repository,
    this.products,
    this.branches = const [],
    this.branchId,
    this.role = '',
    this.pickImageBytes,
  });

  final DeliveryRepository? repository;
  final ProductRepository? products;
  final List<({int id, String name})> branches;
  final int? branchId;
  final String role;

  /// اختيار صورة الروشتة — قابل للحقن في الاختبارات.
  final Future<List<int>?> Function()? pickImageBytes;

  @override
  State<RxRequestsScreen> createState() => _RxRequestsScreenState();
}

class _RxRequestsScreenState extends State<RxRequestsScreen> {
  late final DeliveryRepository _repo = widget.repository ?? DeliveryRepository();
  List<RxRequest>? _rows;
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
      final rows = await _repo.rxRequests();
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = deliveryError(e);
        _loading = false;
      });
    }
  }

  Future<void> _newRx() async {
    final code = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _NewRxSheet(
        repository: _repo,
        branches: widget.branches,
        branchId: widget.branchId,
        pickImageBytes: widget.pickImageBytes,
      ),
    );
    if (code == null || !mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(trf('اتسجلت الروشتة {code}', {'code': code}))));
    await _load();
  }

  Future<void> _review(RxRequest request) async {
    try {
      final detail = await _repo.rxRequest(request.id);
      if (!mounted) return;
      final changed = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        builder: (_) => _ReviewRxSheet(
          request: request,
          detail: detail,
          repository: _repo,
          products: widget.products,
          branchId: widget.branchId,
        ),
      );
      if (changed == true) await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(deliveryError(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('الروشتات')),
        actions: [
          IconButton(
            tooltip: tr('تحديث'),
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _newRx,
        icon: const Icon(Icons.add_rounded),
        label: Text(tr('استلام روشتة جديدة')),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: Builder(
          builder: (context) {
            if (_loading && _rows == null) {
              return const Center(child: CircularProgressIndicator());
            }
            if (_error != null && _rows == null) {
              return ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  ErrorBanner(_error!),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: _load, child: Text(tr('إعادة المحاولة'))),
                ],
              );
            }
            final rows = _rows ?? const <RxRequest>[];
            if (rows.isEmpty) {
              return ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  Text(tr('مفيش روشتات مسجلة لحد دلوقتي'),
                      textAlign: TextAlign.center, style: TextStyle(color: PharmColors.mutedOf(context))),
                ],
              );
            }
            return ListView.builder(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 90),
              itemCount: rows.length,
              itemBuilder: (_, i) => _card(rows[i]),
            );
          },
        ),
      ),
    );
  }

  Widget _card(RxRequest rx) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: PharmCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(rx.code, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                ),
                InfoPill(text: tr(rx.statusLabel)),
              ],
            ),
            const SizedBox(height: 4),
            Text(rx.customerName, style: const TextStyle(fontSize: 13.5)),
            Text(
              [rx.phone, if (rx.insuranceName.trim().isNotEmpty) rx.insuranceName, rx.insuranceCard]
                  .where((s) => s.trim().isNotEmpty)
                  .join(' · '),
              style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context)),
            ),
            if (rx.createdAt.trim().isNotEmpty)
              Text(rx.createdAt, style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context))),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => _review(rx),
                child: Text(tr('مراجعة الصيدلي')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// استلام روشتة جديدة — نفس حقول الموقع.
class _NewRxSheet extends StatefulWidget {
  const _NewRxSheet({
    required this.repository,
    required this.branches,
    required this.branchId,
    this.pickImageBytes,
  });

  final DeliveryRepository repository;
  final List<({int id, String name})> branches;
  final int? branchId;
  final Future<List<int>?> Function()? pickImageBytes;

  @override
  State<_NewRxSheet> createState() => _NewRxSheetState();
}

class _NewRxSheetState extends State<_NewRxSheet> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  final _card = TextEditingController();
  final _note = TextEditingController();
  int? _branchId;
  String _imageData = '';
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _branchId = widget.branchId ?? (widget.branches.isEmpty ? null : widget.branches.first.id);
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _address.dispose();
    _card.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    try {
      List<int>? bytes;
      if (widget.pickImageBytes != null) {
        bytes = await widget.pickImageBytes!();
      } else {
        final files = await FilePicker.pickFiles(type: FileType.image);
        if (files.isEmpty) return;
        bytes = await files.first.readAsBytes();
      }
      if (bytes == null || bytes.isEmpty) return;
      final uri = RxImage.toDataUri(Uint8List.fromList(bytes));
      if (!mounted) return;
      setState(() => _imageData = uri);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final phone = _phone.text.trim();
    if (name.isEmpty || phone.isEmpty) {
      setState(() => _error = tr('اسم العميل والهاتف مطلوبين.'));
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final code = await widget.repository.createRx(
        customerName: name,
        phone: phone,
        address: _address.text,
        branchId: _branchId,
        insuranceCard: _card.text,
        imageData: _imageData,
        note: _note.text,
      );
      if (!mounted) return;
      Navigator.of(context).pop(code);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = deliveryError(e);
      });
    }
  }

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
              Text(tr('استلام روشتة'),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              TextField(controller: _name, decoration: InputDecoration(labelText: tr('اسم العميل'))),
              TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: tr('الهاتف'))),
              TextField(controller: _address, decoration: InputDecoration(labelText: tr('العنوان'))),
              if (widget.branches.isNotEmpty)
                DropdownButtonFormField<int>(
                  initialValue: _branchId,
                  decoration: InputDecoration(labelText: tr('الفرع')),
                  items: [for (final b in widget.branches) DropdownMenuItem(value: b.id, child: Text(b.name))],
                  onChanged: (v) => setState(() => _branchId = v),
                ),
              TextField(
                controller: _card,
                decoration: InputDecoration(labelText: tr('رقم كارنيه التأمين')),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: _pickImage,
                    icon: const Icon(Icons.photo_camera_outlined, size: 18),
                    label: Text(tr('صورة الروشتة')),
                  ),
                  const SizedBox(width: 8),
                  if (_imageData.isNotEmpty)
                    Icon(Icons.check_circle_rounded, color: PharmColors.primaryOf(context), size: 18),
                ],
              ),
              if (_imageData.isNotEmpty) ...[
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.memory(
                    base64Decode(_imageData.split(',').last),
                    height: 140,
                    fit: BoxFit.cover,
                  ),
                ),
              ],
              TextField(controller: _note, decoration: InputDecoration(labelText: tr('ملاحظة'))),
              if (_error != null) ...[
                const SizedBox(height: 8),
                ErrorBanner(_error!),
              ],
              const SizedBox(height: 12),
              FilledButton(onPressed: _saving ? null : _save, child: Text(tr('حفظ الروشتة للمراجعة'))),
            ],
          ),
        ),
      ),
    );
  }
}

/// مراجعة الصيدلي — بنود يدوية + ملاحظة + تحويل لطلب أو رفض.
class _ReviewRxSheet extends StatefulWidget {
  const _ReviewRxSheet({
    required this.request,
    required this.detail,
    required this.repository,
    required this.products,
    required this.branchId,
  });

  final RxRequest request;
  final RxRequestDetail detail;
  final DeliveryRepository repository;
  final ProductRepository? products;
  final int? branchId;

  @override
  State<_ReviewRxSheet> createState() => _ReviewRxSheetState();
}

class _ReviewRxSheetState extends State<_ReviewRxSheet> {
  final _lines = <OrderItemLine>[];
  final _note = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _note.text = widget.detail.pharmacistNote;
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _convert() async {
    final items = _lines.where((l) => l.qtyStrips > 0).toList();
    if (items.isEmpty) {
      setState(() => _error = tr('أضف صنف واحد على الأقل بكمية أكبر من صفر.'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final code = await widget.repository.convertRx(
        id: widget.request.id,
        items: [for (final l in items) (productId: l.productId, qtyStrips: l.qtyStrips)],
        pharmacistNote: _note.text,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(trf('تحولت لطلب {code}', {'code': code}))));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = deliveryError(e);
      });
    }
  }

  Future<void> _reject() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.repository.rejectRx(id: widget.request.id, pharmacistNote: _note.text);
      if (!mounted) return;
      Navigator.of(context).pop(true);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('تم'))));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = deliveryError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = widget.detail;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(trf('روشتة {code}', {'code': detail.code}),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text('${detail.customerName} · ${detail.phone}'),
              if (detail.address.trim().isNotEmpty) Text(detail.address),
              if (detail.note.trim().isNotEmpty) Text(detail.note),
              if (detail.insuranceCard.trim().isNotEmpty)
                Text(trf('كارنيه: {card}', {'card': detail.insuranceCard})),
              const SizedBox(height: 10),
              if (detail.imageData.trim().isNotEmpty)
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.memory(
                    base64Decode(detail.imageData.split(',').last),
                    fit: BoxFit.fitWidth,
                  ),
                )
              else
                Text(tr('بدون صورة'), style: TextStyle(color: PharmColors.mutedOf(context))),
              const SizedBox(height: 12),
              Text(tr('تحويل لطلب توصيل'), style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              OrderItemsEditor(lines: _lines, repository: widget.products, branchId: widget.branchId),
              TextField(
                controller: _note,
                decoration: InputDecoration(labelText: tr('ملاحظة الصيدلي')),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                ErrorBanner(_error!),
              ],
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _busy ? null : _convert,
                child: Text(tr('اعتماد وتحويل لطلب')),
              ),
              const SizedBox(height: 6),
              OutlinedButton(
                onPressed: _busy ? null : _reject,
                child: Text(tr('رفض / تواصل مع العميل')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
