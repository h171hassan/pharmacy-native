import 'dart:io';

import 'package:flutter/material.dart';

import '../../app/app_prefs.dart';
import '../../app/theme.dart';
import '../../data/backup_service.dart';
import '../../data/local_db.dart';
import '../../data/notifications_bridge.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import '../../widgets/common.dart';

/// إعدادات التطبيق نفسه: الوضع الليلي، اللغة، الثيم اللوني، الإشعارات.
class AppSettingsScreen extends StatefulWidget {
  const AppSettingsScreen({super.key, required this.prefs});

  final AppPrefs prefs;

  @override
  State<AppSettingsScreen> createState() => _AppSettingsScreenState();
}

class _AppSettingsScreenState extends State<AppSettingsScreen> {
  AppPrefs get prefs => widget.prefs;
  BackupService? _backups;

  /// عدد العمليات اللي لسه ما اتزامنتش — داخلة في النسخة لأنها في القاعدة.
  int _pendingOps = 0;
  List<BackupInfo> _list = const [];
  bool _busy = false;
  String? _notice;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadBackups();
  }

  Future<BackupService> _service() async {
    if (_backups != null) return _backups!;
    final dbPath = await LocalDb.databasePathForPlatform();
    final dir = Directory(p.dirname(dbPath));
    return _backups = BackupService(databasePath: dbPath, backupDir: p.join(dir.path, 'backups'));
  }

  Future<void> _loadBackups() async {
    try {
      final service = await _service();
      final pending = await LocalDb.pendingOutboxCount();
      if (!mounted) return;
      setState(() {
        _list = service.list();
        _pendingOps = pending;
      });
    } catch (_) {}
  }

  Future<void> _createBackup() async {
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final service = await _service();
      final info = await service.create();
      await _loadBackups();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _notice = 'اتعملت نسخة احتياطية (${info.sizeLabel}) — ${_dateLabel(info.createdAt)}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'مش قادر أعمل نسخة: $e';
      });
    }
  }

  Future<void> _restore(BackupInfo info) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: prefs.direction,
        child: AlertDialog(
          title: Text(t('استعادة نسخة', 'Restore backup')),
          content: Text(
            t(
              'هتستبدل كل البيانات الحالية (أصناف، فواتير، عملاء، طابور المزامنة) بالنسخة ${info.fileName}.\nهيتعمل نسخة أمان من الوضع الحالي الأول.',
              'This replaces all current data with ${info.fileName}. A safety backup of the current state is taken first.',
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t('إلغاء', 'Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(t('استعادة', 'Restore'))),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final service = await _service();
      await service.restore(info.path);
      await LocalDb.close();
      await _loadBackups();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _notice = t('تمت الاستعادة — البيانات رجعت زي وقت النسخة.', 'Restored successfully.');
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '${t('فشلت الاستعادة', 'Restore failed')}: $e';
      });
    }
  }

  /// مشاركة ملف النسخة (واتساب/درايف/أي تطبيق على الجهاز).
  Future<void> _share(BackupInfo info) async {
    try {
      await SharePlus.instance.share(ShareParams(
        files: [XFile(info.path)],
        text: t('نسخة احتياطية لنظام الصيدلية', 'Pharmacy system backup'),
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '${t('مش قادر أشارك الملف', 'Cannot share file')}: $e');
    }
  }

  String _dateLabel(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} '
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  bool get _en => prefs.languageId == 'en';
  String t(String ar, String en) => _en ? en : ar;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: prefs.direction,
      child: Scaffold(
        appBar: AppBar(title: Text(t('إعدادات التطبيق', 'App settings'))),
        body: AnimatedBuilder(
          animation: prefs,
          builder: (context, _) => ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _card(
                title: t('الوضع', 'Appearance'),
                children: [
                  _chips<String>(
                    options: [
                      ('system', t('حسب النظام', 'System')),
                      ('light', t('فاتح', 'Light')),
                      ('dark', t('غامق', 'Dark')),
                    ],
                    selected: prefs.themeModeId,
                    onSelected: prefs.setThemeModeId,
                  ),
                ],
              ),
              _card(
                title: t('اللغة واتجاه الواجهة', 'Language & direction'),
                children: [
                  _chips<String>(
                    options: [
                      ('ar', 'العربية (RTL)'),
                      ('en', 'English (LTR)'),
                    ],
                    selected: prefs.languageId,
                    onSelected: prefs.setLanguage,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    t('اللغة بتتغير فورًا والاتجاه بيتظبط معاها.',
                        'Language switches instantly and the layout direction follows it.'),
                    style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context)),
                  ),
                ],
              ),
              _card(
                title: t('الثيم اللوني', 'Color theme'),
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final palette in PharmPalette.all)
                        InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => prefs.setPalette(palette.id),
                          child: Container(
                            width: 132,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: palette.mint,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: prefs.palette.id == palette.id ? palette.primary : PharmColors.line,
                                width: prefs.palette.id == palette.id ? 2.4 : 1,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  height: 26,
                                  decoration: BoxDecoration(
                                    color: palette.primary,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(t(palette.nameAr, palette.nameEn),
                                    style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: palette.primaryDark)),
                                if (prefs.palette.id == palette.id)
                                  Icon(Icons.check_circle, size: 16, color: palette.primary),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
              _backupCard(),
              _card(
                title: t('الإشعارات', 'Notifications'),
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: prefs.notificationsEnabled,
                    onChanged: (value) async {
                      // لما يفعّلها بنطلب إذن الإشعارات من النظام (أندرويد ١٣+).
                      if (value) await const NotificationsBridge().requestPermission();
                      await prefs.setNotifications(value);
                    },
                    title: Text(t('إشعارات التطبيق', 'App notifications'),
                        style: const TextStyle(fontSize: 14)),
                    subtitle: Text(
                      t('تنبيهات النواقص وقرب انتهاء الصلاحية وفرق العهدة وفشل المزامنة.',
                          'Alerts for low stock, near expiry, shift cash differences and sync failures.'),
                      style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context), height: 1.5),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _backupCard() {
    final latest = _list.isEmpty ? null : _list.first;
    return _card(
      title: t('النسخ الاحتياطي', 'Backup'),
      children: [
        Text(
          latest == null
              ? t('مفيش نسخة احتياطية لسه.', 'No backups yet.')
              : t(
                  'آخر نسخة: ${_dateLabel(latest.createdAt)} · ${latest.sizeLabel}',
                  'Last backup: ${_dateLabel(latest.createdAt)} · ${latest.sizeLabel}',
                ),
          style: TextStyle(fontSize: 12.5, color: PharmColors.mutedOf(context)),
        ),
        if (_pendingOps > 0)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              t(
                'النسخة بتشمل $_pendingOps عملية لسه ما اتزامنتش',
                'The backup includes $_pendingOps operation(s) not yet synced',
              ),
              style: const TextStyle(fontSize: 11.5, color: PharmColors.warn, fontWeight: FontWeight.w600),
            ),
          ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _busy ? null : _createBackup,
                icon: const Icon(Icons.save_alt_rounded, size: 18),
                label: Text(t('نسخة الآن', 'Backup now')),
              ),
            ),
            const SizedBox(width: 8),
            if (latest != null) ...[
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _restore(latest),
                icon: const Icon(Icons.restore_rounded, size: 18),
                label: Text(t('استعادة', 'Restore')),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: t('مشاركة النسخة', 'Share backup'),
                onPressed: _busy ? null : () => _share(latest),
                icon: const Icon(Icons.share_outlined, size: 20),
              ),
            ],
          ],
        ),
        if (_busy) const Padding(
          padding: EdgeInsets.only(top: 8),
          child: LinearProgressIndicator(minHeight: 3),
        ),
        if (_notice != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_notice!, style: const TextStyle(fontSize: 12, color: PharmColors.primary)),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_error!, style: const TextStyle(fontSize: 12, color: PharmColors.danger)),
          ),
        if (_list.length > 1) ...[
          const SizedBox(height: 10),
          Text(t('نسخ محفوظة (آخر ٧)', 'Saved backups (last 7)'),
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
          for (final info in _list.skip(1))
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(_dateLabel(info.createdAt), style: const TextStyle(fontSize: 12.5)),
              subtitle: Text(info.sizeLabel, style: const TextStyle(fontSize: 11)),
              trailing: TextButton(
                onPressed: _busy ? null : () => _restore(info),
                child: Text(t('استعادة', 'Restore'), style: const TextStyle(fontSize: 12)),
              ),
            ),
        ],
        const SizedBox(height: 6),
        Text(
          t('نسخة تلقائية يومية بتتعمل عند فتح التطبيق، وبنحتفظ بآخر ٧ نسخ.',
              'A daily automatic backup runs on app start and the last 7 are kept.'),
          style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context)),
        ),
      ],
    );
  }

  Widget _card({required String title, required List<Widget> children}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: PharmCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            const SizedBox(height: 10),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _chips<T>({
    required List<(T, String)> options,
    required T selected,
    required void Function(T) onSelected,
  }) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final option in options)
          ChoiceChip(
            label: Text(option.$2),
            selected: option.$1 == selected,
            onSelected: (_) => onSelected(option.$1),
          ),
      ],
    );
  }
}
