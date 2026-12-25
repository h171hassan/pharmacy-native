import 'dart:io';

import 'package:flutter/material.dart';

import '../../app/app_prefs.dart';
import '../../app/theme.dart';
import '../../data/settings_repository.dart';
import '../../data/account_repository.dart';
import '../../data/models.dart';
import '../../data/backup_service.dart';
import '../../data/local_db.dart';

import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'package:file_picker/file_picker.dart';

import '../../app/root_gate.dart';
import '../../widgets/common.dart';
import 'telegram_link_screen.dart';
import 'my_account_screen.dart';
import '../../app/i18n.dart';

/// إعدادات التطبيق نفسه: الوضع الليلي، اللغة، الثيم اللوني، الإشعارات.
class AppSettingsScreen extends StatefulWidget {
  const AppSettingsScreen({
    super.key,
    required this.prefs,
    this.role = 'cashier',
    this.repository,
    this.accountRepository,
    this.user,
    this.onProfileUpdated,
  });

  final AppPrefs prefs;
  final String role;
  final SettingsRepository? repository;
  final AccountRepository? accountRepository;
  final SessionUser? user;
  final ValueChanged<AccountProfile>? onProfileUpdated;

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
    return _backups = BackupService(
      databasePath: dbPath,
      backupDir: p.join(dir.path, 'backups'),
    );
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
        _notice = trf('اتعملت نسخة احتياطية ({size}) · {date}', {
          'size': info.sizeLabel,
          'date': _dateLabel(info.createdAt),
        });
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = trf('مش قادر أعمل نسخة: {error}', {'error': e});
      });
    }
  }

  /// بحث عن نسخ محفوظة في الأماكن المشتركة (Download/Documents ومجلدات
  /// المستخدم) + مجلد النسخ الداخلي، وكل صف بياخد اسم الصيدلية من جوه الملف
  /// نفسه مع وقت النسخة وحجمها. لو مفيش حاجة، المستخدم يقدر يختار ملف بنفسه.
  Future<void> _searchBackups() async {
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    List<FoundBackup> found = const [];
    try {
      final service = await _service();
      found = await service.search();
    } catch (e) {
      if (mounted)
        setState(() => _error = '${t('تعذر البحث', 'Search failed')}: $e');
    }
    if (!mounted) return;
    setState(() => _busy = false);
    await _showFoundBackups(found);
  }

  Future<void> _showFoundBackups(List<FoundBackup> found) async {
    final picked = await showDialog<FoundBackup>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: prefs.direction,
        child: AlertDialog(
          title: Text(
            t('نسخ محفوظة على الجهاز', 'Saved backups on this device'),
          ),
          content: SizedBox(
            width: 420,
            child: found.isEmpty
                ? Text(
                    t(
                      'مفيش نسخة نسخة احتياطية اتلاقت في Download أو Documents أو مجلد نسخ التطبيق. لو عندك ملف نسخة في مكان تاني (واتساب/درايف/فلاشة) اختاره بنفسك.',
                      'No backup was found in Download, Documents or the app backup folder. If your backup file is somewhere else (WhatsApp, Drive, a USB stick), pick it yourself.',
                    ),
                    style: const TextStyle(fontSize: 12.5),
                  )
                : ListView.separated(
                    shrinkWrap: true,
                    itemCount: found.length,
                    separatorBuilder: (_, __) => const Divider(height: 10),
                    itemBuilder: (_, i) {
                      final item = found[i];
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(
                          Icons.inventory_2_outlined,
                          size: 20,
                        ),
                        title: Text(
                          item.pharmacyLabel,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        subtitle: Text(
                          '${_dateLabel(item.createdAt)} · ${item.sizeLabel}\n${item.location}',
                          style: const TextStyle(fontSize: 11),
                        ),
                        isThreeLine: true,
                        onTap: () => Navigator.pop(ctx, item),
                      );
                    },
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                Navigator.pop(ctx);
                await _pickBackupFile();
              },
              child: Text(t('اختار ملف نسخة', 'Pick a backup file')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(t('إغلاق', 'Close')),
            ),
          ],
        ),
      ),
    );
    if (picked == null) return;
    await _restore(
      picked.info,
      pharmacy: picked.pharmacyLabel,
      takenAt: picked.createdAt,
    );
  }

  /// اختيار ملف نسخة من أي مكان (Google Drive / واتساب / فلاشة) لما البحث
  /// مايلاقيش حاجة — الملف بيتقرا ويتأكد إنه نسخة نظام صيدلية قبل أي استعادة.
  Future<void> _pickBackupFile() async {
    setState(() => _busy = true);
    try {
      final picked = await FilePicker.pickFiles(type: FileType.any);
      if (picked.isEmpty) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      final path = picked.first.xFile.path;
      final described = await BackupService.describe(
        path,
        location: t('ملف مختار', 'Picked file'),
      );
      if (!mounted) return;
      setState(() => _busy = false);
      if (described == null) {
        setState(
          () => _error = t(
            'الملف ده مش نسخة احتياطية لنظام الصيدلية.',
            'This file is not a pharmacy system backup.',
          ),
        );
        return;
      }
      await _restore(
        described.info,
        pharmacy: described.pharmacyLabel,
        takenAt: described.createdAt,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '${t('تعذر فتح الملف', 'Could not open the file')}: $e';
      });
    }
  }

  Future<void> _restore(
    BackupInfo info, {
    String pharmacy = '',
    DateTime? takenAt,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: prefs.direction,
        child: AlertDialog(
          title: Text(t('استعادة نسخة', 'Restore backup')),
          content: Text(
            [
              t(
                'هتستبدل كل البيانات الحالية (أصناف، فواتير، عملاء، طابور المزامنة) بالنسخة دي:',
                'This replaces all current data with this backup:',
              ),
              t('الصيدلية: $pharmacy', 'Pharmacy: $pharmacy'),
              t(
                'وقت النسخة: ${_dateLabel(takenAt ?? info.createdAt)} · الحجم: ${info.sizeLabel}',
                'Taken: ${_dateLabel(takenAt ?? info.createdAt)} · Size: ${info.sizeLabel}',
              ),
              t(
                'هيتعمل نسخة أمان من الوضع الحالي الأول.',
                'A safety backup of the current state is taken first.',
              ),
            ].join('\n'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(t('إلغاء', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(t('استعادة', 'Restore')),
            ),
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
        _notice = t(
          'تمت الاستعادة — البيانات رجعت زي وقت النسخة.',
          'Restored successfully.',
        );
      });
      // البيانات رجعت لصيدلية ممكن تكون غير الحالية — المسار يعيد القراءة
      // من الترخيص والجلسة اللي في النسخة المستعادة.
      RootGate.restartSignal.value++;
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
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(info.path)],
          text: t('نسخة احتياطية لنظام الصيدلية', 'Pharmacy system backup'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _error = '${t('مش قادر أشارك الملف', 'Cannot share file')}: $e',
      );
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
              _accountCard(context),
              _telegramCard(context),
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
                      ('ar', tr('العربية (RTL)')),
                      ('en', 'English (LTR)'),
                    ],
                    selected: prefs.languageId,
                    onSelected: prefs.setLanguage,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    t(
                      'اللغة بتتغير فورًا والاتجاه بيتظبط معاها.',
                      'Language switches instantly and the layout direction follows it.',
                    ),
                    style: TextStyle(
                      fontSize: 12,
                      color: PharmColors.mutedOf(context),
                    ),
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
                                color: prefs.palette.id == palette.id
                                    ? palette.primary
                                    : PharmColors.lineOf(context),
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
                                Text(
                                  t(palette.nameAr, palette.nameEn),
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: palette.primaryDark,
                                  ),
                                ),
                                if (prefs.palette.id == palette.id)
                                  Icon(
                                    Icons.check_circle,
                                    size: 16,
                                    color: palette.primary,
                                  ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
              _backupCard(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _accountCard(BuildContext context) => _card(
    title: t('حسابي', 'My account'),
    children: [
      Text(
        t(
          'تعديل الاسم ورقم الموبايل والبريد والصورة، وتغيير كلمة المرور.',
          'Edit your name, phone, email and photo, or change your password.',
        ),
        style: TextStyle(
          fontSize: 12,
          color: PharmColors.mutedOf(context),
          height: 1.5,
        ),
      ),
      const SizedBox(height: 8),
      SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => MyAccountScreen(
                repository: widget.accountRepository,
                initialUser: widget.user,
                onProfileUpdated: widget.onProfileUpdated,
              ),
            ),
          ),
          icon: const Icon(Icons.manage_accounts_outlined),
          label: Text(t('إعدادات الحساب', 'Account settings')),
        ),
      ),
    ],
  );

  Widget _telegramCard(BuildContext context) => _card(
    title: t('ربط تليجرام', 'Telegram link'),
    children: [
      Text(
        t(
          'كل مستخدم بيربط حسابه بنفسه، والتنبيهات بتوصله في محادثته الخاصة مع بوت التطبيق.',
          'Each user links their own account. Alerts go to their private chat with the app bot.',
        ),
        style: TextStyle(
          fontSize: 12,
          color: PharmColors.mutedOf(context),
          height: 1.6,
        ),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => TelegramLinkScreen(
              role: widget.role,
              repository: widget.repository,
            ),
          ),
        ),
        icon: const Icon(Icons.send_rounded, size: 18),
        label: Text(t('إعدادات ربط تليجرام', 'Telegram linking settings')),
      ),
    ],
  );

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
              style: TextStyle(
                fontSize: 11.5,
                color: PharmColors.warnOf(context),
                fontWeight: FontWeight.w600,
              ),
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
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _busy ? null : _searchBackups,
          icon: const Icon(Icons.travel_explore_rounded, size: 18),
          label: Text(t('ابحث عن نسخ محفوظة', 'Search for saved backups')),
        ),
        if (_busy)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: LinearProgressIndicator(minHeight: 3),
          ),
        if (_notice != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _notice!,
              style: TextStyle(fontSize: 12, color: PharmColors.primaryOf(context)),
            ),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _error!,
              style: TextStyle(fontSize: 12, color: PharmColors.dangerOf(context)),
            ),
          ),
        if (_list.length > 1) ...[
          const SizedBox(height: 10),
          Text(
            t('نسخ محفوظة (آخر ٧)', 'Saved backups (last 7)'),
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
          for (final info in _list.skip(1))
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(
                _dateLabel(info.createdAt),
                style: const TextStyle(fontSize: 12.5),
              ),
              subtitle: Text(
                info.sizeLabel,
                style: const TextStyle(fontSize: 11),
              ),
              trailing: TextButton(
                onPressed: _busy ? null : () => _restore(info),
                child: Text(
                  t('استعادة', 'Restore'),
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
        ],
        const SizedBox(height: 6),
        Text(
          t(
            'نسخة تلقائية يومية بتتعمل عند فتح التطبيق، وبنحتفظ بآخر ٧ نسخ.',
            'A daily automatic backup runs on app start and the last 7 are kept.',
          ),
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
            Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            ),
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
