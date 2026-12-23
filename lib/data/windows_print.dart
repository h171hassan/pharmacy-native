import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import '../app/i18n.dart';

/// طباعة على ويندوز: قائمة الطابعات المثبتة، وإرسال بيانات ESC/POS خام
/// للطابعة عبر spooler (نفس طريقة برامج الكاشير على ويندوز).
///
/// بنستخدم PowerShell مع استدعاء winspool.drv مباشرة، عشان الإرسال يبقى
/// بايتات خام زي ما الطابعة الحرارية متوقعة، مش نص متطبّع من الدرايفر.
class WindowsPrinter {
  const WindowsPrinter();

  static const String _docName = 'PharmacyReceipt';

  /// أسماء الطابعات المثبتة على الجهاز.
  static Future<List<String>> listPrinters() async {
    if (!Platform.isWindows) return const [];
    final result = await Process.run('powershell', [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      "Get-Printer | Select-Object -ExpandProperty Name",
    ]);
    if (result.exitCode != 0) {
      throw StateError(
          trf('مش قادر أقرأ طابعات ويندوز: {error}', {'error': _short(result.stderr)}));
    }
    return (result.stdout as String)
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
  }

  /// بيبعت بايتات ESC/POS خام للطابعة.
  static Future<void> printRaw(String printerName, List<int> bytes) async {
    if (!Platform.isWindows) {
      throw UnsupportedError(tr('الطباعة الخام على ويندوز بس'));
    }
    if (printerName.trim().isEmpty) {
      throw StateError(tr('اسم طابعة ويندوز مطلوب'));
    }
    final file = await _writeTemp(bytes);
    try {
      final script = buildRawScript(printerName: printerName, filePath: file.path, docName: _docName);
      final result = await Process.run('powershell', ['-NoProfile', '-NonInteractive', '-Command', script]);
      if (result.exitCode != 0) {
        throw StateError(trf('الطباعة فشلت: {error}', {'error': _short(result.stderr)}));
      }
      final out = (result.stdout as String).trim();
      if (out.contains('FAILED')) {
        throw StateError(trf('الطابعة رفضت الطباعة ({printer})', {'printer': printerName}));
      }
    } finally {
      try {
        await file.delete();
      } catch (_) {}
    }
  }

  /// طباعة نص عادي على أي طابعة ويندوز (ورق A4/إيصال عادي) عبر الدرايفر.
  static Future<void> printText(String printerName, String text) async {
    if (!Platform.isWindows) {
      throw UnsupportedError(tr('الطباعة على ويندوز بس'));
    }
    // من غير اسم طابعة → الطابعة الافتراضية على الجهاز.
    final file = await _writeTemp(utf8.encode(text), suffix: '.txt');
    try {
      final script = buildTextScript(printerName: printerName, filePath: file.path);
      final result = await Process.run('powershell', ['-NoProfile', '-NonInteractive', '-Command', script]);
      if (result.exitCode != 0) {
        throw StateError(trf('الطباعة فشلت: {error}', {'error': _short(result.stderr)}));
      }
    } finally {
      try {
        await file.delete();
      } catch (_) {}
    }
  }

  static Future<File> _writeTemp(List<int> bytes, {String suffix = '.bin'}) async {
    final dir = Directory.systemTemp;
    final file = File('${dir.path}${Platform.pathSeparator}pharm_print_'
        '${DateTime.now().microsecondsSinceEpoch}$suffix');
    await file.writeAsBytes(Uint8List.fromList(bytes), flush: true);
    return file;
  }

  static String _short(Object? value) {
    final text = (value ?? '').toString().trim();
    return text.isEmpty ? tr('خطأ غير معروف') : text.split('\n').first;
  }

  /// سكربت PowerShell لإرسال ملف بايتات خام للطابعة (دالة خالصة للاختبار).
  static String buildRawScript({
    required String printerName,
    required String filePath,
    String docName = _docName,
  }) {
    final printer = _psQuote(printerName);
    final path = _psQuote(filePath);
    final doc = _psQuote(docName);
    return '''
\$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition @"
using System;
using System.IO;
using System.Runtime.InteropServices;
public class PharmRawPrinter {
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
  public class DOCINFOA {
    [MarshalAs(UnmanagedType.LPWStr)] public string pDocName;
    [MarshalAs(UnmanagedType.LPWStr)] public string pOutputFile;
    [MarshalAs(UnmanagedType.LPWStr)] public string pDataType;
  }
  [DllImport("winspool.drv", CharSet = CharSet.Unicode, SetLastError = true)]
  public static extern bool OpenPrinter(string src, out IntPtr hPrinter, IntPtr pd);
  [DllImport("winspool.drv", SetLastError = true)]
  public static extern bool ClosePrinter(IntPtr hPrinter);
  [DllImport("winspool.drv", CharSet = CharSet.Unicode, SetLastError = true)]
  public static extern bool StartDocPrinter(IntPtr hPrinter, int level, [In, MarshalAs(UnmanagedType.LPStruct)] DOCINFOA di);
  [DllImport("winspool.drv", SetLastError = true)]
  public static extern bool EndDocPrinter(IntPtr hPrinter);
  [DllImport("winspool.drv", SetLastError = true)]
  public static extern bool StartPagePrinter(IntPtr hPrinter);
  [DllImport("winspool.drv", SetLastError = true)]
  public static extern bool EndPagePrinter(IntPtr hPrinter);
  [DllImport("winspool.drv", SetLastError = true)]
  public static extern bool WritePrinter(IntPtr hPrinter, IntPtr pBytes, int dwCount, out int dwWritten);
  public static string Send(string printer, string path, string doc) {
    IntPtr hPrinter;
    if (!OpenPrinter(printer, out hPrinter, IntPtr.Zero)) { return "FAILED:open"; }
    try {
      DOCINFOA di = new DOCINFOA();
      di.pDocName = doc;
      di.pDataType = "RAW";
      if (!StartDocPrinter(hPrinter, 1, di)) { return "FAILED:startdoc"; }
      try {
        if (!StartPagePrinter(hPrinter)) { return "FAILED:startpage"; }
        byte[] bytes = File.ReadAllBytes(path);
        IntPtr p = Marshal.AllocCoTaskMem(bytes.Length);
        try {
          Marshal.Copy(bytes, 0, p, bytes.Length);
          int written;
          if (!WritePrinter(hPrinter, p, bytes.Length, out written)) { return "FAILED:write"; }
          if (written != bytes.Length) { return "FAILED:partial"; }
        } finally { Marshal.FreeCoTaskMem(p); }
        EndPagePrinter(hPrinter);
      } finally { EndDocPrinter(hPrinter); }
    } finally { ClosePrinter(hPrinter); }
    return "OK";
  }
}
"@
Write-Output ([PharmRawPrinter]::Send($printer, $path, $doc))
''';
  }

  /// سكربت PowerShell لطباعة نص عبر درايفر الطابعة (دالة خالصة للاختبار).
  static String buildTextScript({required String printerName, required String filePath}) {
    final printer = printerName.trim();
    final path = _psQuote(filePath);
    // اسم فاضي = الطابعة الافتراضية (من غير -Name).
    final target = printer.isEmpty ? '' : ' -Name ${_psQuote(printer)}';
    return '''
\$ErrorActionPreference = 'Stop'
Get-Content -LiteralPath $path -Encoding UTF8 | Out-Printer$target
''';
  }

  /// تهريب نص لسكربت PowerShell (علامات تنصيص مفردة بتتضاعف).
  static String _psQuote(String value) => "'${value.replaceAll("'", "''")}'";
}
