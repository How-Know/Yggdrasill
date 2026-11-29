import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

enum PrintRoutingChannel {
  general,
  todoSheet,
}

enum PrintDuplexMode {
  systemDefault,
  oneSided,
  twoSidedLongEdge,
  twoSidedShortEdge,
}

class PrintRoutingService {
  PrintRoutingService._internal();
  static final PrintRoutingService instance = PrintRoutingService._internal();

  /// 연결 교재 PDF 홈메뉴 인쇄 시 raw TCP(9100 PJL) 대신 Windows 드라이버
  /// (Acrobat / PrintTo) 경로를 우선한다.
  ///
  /// 일부 교재(예: 쎈 2-1) temp PDF는 PC 수동 인쇄는 되지만 raw TCP 직접 PDF
  /// 전송에서만 복사기 RIP이 실패할 수 있다.
  ///
  /// 즉시 롤백: 아래 값을 `false`로 바꾸면 기존 raw TCP 우선 동작으로 복귀한다.
  static const bool kTextbookHomeworkPrintPreferDriverSpooler = true;

  static const String _kGeneralPrinterKey = 'print_routing.general_printer';
  static const String _kTodoPrinterKey = 'print_routing.todo_printer';

  String _prefKeyOf(PrintRoutingChannel channel) {
    switch (channel) {
      case PrintRoutingChannel.general:
        return _kGeneralPrinterKey;
      case PrintRoutingChannel.todoSheet:
        return _kTodoPrinterKey;
    }
  }

  String _psSingleQuoted(String input) => "'${input.replaceAll("'", "''")}'";

  void _printLog(String source, String message) {
    final ts = DateTime.now().toIso8601String();
    print('[PRINT][$ts][$source] $message');
  }

  String _compact(Object? value, {int max = 280}) {
    final raw =
        (value ?? '').toString().replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
    if (raw.length <= max) return raw;
    return '${raw.substring(0, max)}...';
  }

  String _duplexModeLabel(PrintDuplexMode mode) {
    switch (mode) {
      case PrintDuplexMode.systemDefault:
        return 'systemDefault';
      case PrintDuplexMode.oneSided:
        return 'oneSided';
      case PrintDuplexMode.twoSidedLongEdge:
        return 'twoSidedLongEdge';
      case PrintDuplexMode.twoSidedShortEdge:
        return 'twoSidedShortEdge';
    }
  }

  String? _windowsDuplexToken(PrintDuplexMode mode) {
    switch (mode) {
      case PrintDuplexMode.systemDefault:
        return null;
      case PrintDuplexMode.oneSided:
        return 'OneSided';
      case PrintDuplexMode.twoSidedLongEdge:
        return 'TwoSidedLongEdge';
      case PrintDuplexMode.twoSidedShortEdge:
        return 'TwoSidedShortEdge';
    }
  }

  String _normalizePaperSizeText(String raw) {
    return raw.trim().toUpperCase().replaceAll(RegExp(r'[\s\-_]+'), '');
  }

  String? _windowsPaperSizeToken(String raw) {
    var normalized = _normalizePaperSizeText(raw);
    if (normalized.endsWith('ROTATED')) {
      normalized =
          normalized.substring(0, normalized.length - 'ROTATED'.length);
    }
    if (normalized.isEmpty) return null;
    switch (normalized) {
      case 'A3':
        return 'A3';
      case 'A4':
        return 'A4';
      case 'A5':
        return 'A5';
      case 'B4':
      case 'B4JIS':
      case 'JISB4':
      case 'ISOB4':
        return 'B4';
      case 'B5':
      case 'B5JIS':
      case 'JISB5':
      case 'ISOB5':
        return 'B5';
      case '8K':
      case 'K8':
      case 'PRC8K':
      case 'ROC8K':
      case '8절':
        return '8K';
      case 'LETTER':
      case 'NORTHAMERICALETTER':
        return 'NorthAmericaLetter';
      case 'LEGAL':
      case 'NORTHAMERICALEGAL':
        return 'NorthAmericaLegal';
      default:
        return null;
    }
  }

  String _paperSizeLabel(String raw) {
    final token = _windowsPaperSizeToken(raw);
    if (token != null) return token;
    return raw.trim().isEmpty ? 'systemDefault' : raw.trim();
  }

  bool _isSamePaperSize({
    required String currentRaw,
    required String requestedRaw,
  }) {
    return _normalizePaperSizeText(currentRaw) ==
        _normalizePaperSizeText(requestedRaw);
  }

  PrintDuplexMode _parseWindowsDuplexMode(String raw) {
    final normalized = raw.trim().toLowerCase();
    if (normalized.contains('twosidedshortedge')) {
      return PrintDuplexMode.twoSidedShortEdge;
    }
    if (normalized.contains('twosidedlongedge')) {
      return PrintDuplexMode.twoSidedLongEdge;
    }
    if (normalized.contains('onesided')) {
      return PrintDuplexMode.oneSided;
    }
    return PrintDuplexMode.systemDefault;
  }

  Future<String?> _loadWindowsPrinterPaperSize(String printerName) async {
    if (!Platform.isWindows) return null;
    final escapedName = printerName.replaceAll("'", "''");
    try {
      final result = await Process.run(
        'powershell',
        <String>[
          '-NoProfile',
          '-Command',
          "\$cfg = Get-PrintConfiguration -PrinterName '$escapedName' -ErrorAction SilentlyContinue; if (\$null -ne \$cfg) { Write-Output \"\$(\$cfg.PaperSize)\" }",
        ],
      );
      if (result.exitCode != 0) return null;
      final line = (result.stdout?.toString() ?? '')
          .split(RegExp(r'[\r\n]+'))
          .map((e) => e.trim())
          .firstWhere(
            (e) => e.isNotEmpty,
            orElse: () => '',
          );
      if (line.isEmpty) return null;
      return line;
    } catch (_) {
      return null;
    }
  }

  Future<bool> _setWindowsPrinterPaperSize({
    required String printerName,
    required String paperSizeToken,
    required String debugSource,
  }) async {
    if (!Platform.isWindows) return false;
    final safeToken = paperSizeToken.trim();
    if (safeToken.isEmpty) return false;
    final escapedName = printerName.replaceAll("'", "''");
    try {
      final result = await Process.run(
        'powershell',
        <String>[
          '-NoProfile',
          '-Command',
          "Set-PrintConfiguration -PrinterName '$escapedName' -PaperSize $safeToken -ErrorAction Stop",
        ],
        runInShell: true,
      );
      _printLog(
        debugSource,
        'Set paper size=$safeToken exit=${result.exitCode} stdout="${_compact(result.stdout)}" stderr="${_compact(result.stderr)}"',
      );
      return result.exitCode == 0;
    } catch (e) {
      _printLog(debugSource, 'Set paper size failed: ${_compact(e)}');
      return false;
    }
  }

  Future<void> _restoreWindowsPrinterPaperSizeLater({
    required String printerName,
    required String paperSizeToken,
    required String debugSource,
    Duration delay = const Duration(seconds: 12),
  }) async {
    await Future<void>.delayed(delay);
    await _setWindowsPrinterPaperSize(
      printerName: printerName,
      paperSizeToken: paperSizeToken,
      debugSource: '$debugSource.restore',
    );
  }

  Future<int?> _loadWindowsPrinterJobCount(String printerName) async {
    if (!Platform.isWindows) return null;
    final escapedName = printerName.replaceAll("'", "''");
    try {
      final result = await Process.run(
        'powershell',
        <String>[
          '-NoProfile',
          '-Command',
          "\$jobs = Get-PrintJob -PrinterName '$escapedName' -ErrorAction SilentlyContinue; if (\$null -eq \$jobs) { Write-Output '0' } else { Write-Output \"\$(\$jobs.Count)\" }",
        ],
      );
      if (result.exitCode != 0) return null;
      final line = (result.stdout?.toString() ?? '')
          .split(RegExp(r'[\r\n]+'))
          .map((e) => e.trim())
          .firstWhere(
            (e) => e.isNotEmpty,
            orElse: () => '',
          );
      if (line.isEmpty) return null;
      return int.tryParse(line);
    } catch (_) {
      return null;
    }
  }

  Future<bool> _waitForSpoolerJobIncrease({
    required String printerName,
    required int beforeJobCount,
    required String debugSource,
    required String reason,
    Duration maxWait = const Duration(seconds: 6),
  }) async {
    if (!Platform.isWindows) return false;
    final startedAt = DateTime.now();
    var attempt = 0;
    while (DateTime.now().difference(startedAt) < maxWait) {
      attempt += 1;
      await Future<void>.delayed(const Duration(milliseconds: 450));
      final elapsed = DateTime.now().difference(startedAt);
      final remaining = maxWait - elapsed;
      if (remaining <= Duration.zero) break;
      final pollTimeout = remaining > const Duration(seconds: 1)
          ? const Duration(seconds: 1)
          : remaining;
      final afterJobCount = await _loadWindowsPrinterJobCount(printerName)
          .timeout(pollTimeout, onTimeout: () => null);
      if (afterJobCount != null && afterJobCount > beforeJobCount) {
        _printLog(
          debugSource,
          'Spooler accepted ($reason) jobs: $beforeJobCount -> $afterJobCount attempt=$attempt elapsedMs=${elapsed.inMilliseconds}',
        );
        return true;
      }
    }
    _printLog(
      debugSource,
      'Spooler poll timeout ($reason) maxWaitMs=${maxWait.inMilliseconds} baseline=$beforeJobCount',
    );
    return false;
  }

  Future<PrintDuplexMode?> _loadWindowsPrinterDuplexMode(
      String printerName) async {
    if (!Platform.isWindows) return null;
    final escapedName = printerName.replaceAll("'", "''");
    try {
      final result = await Process.run(
        'powershell',
        <String>[
          '-NoProfile',
          '-Command',
          "\$cfg = Get-PrintConfiguration -PrinterName '$escapedName' -ErrorAction SilentlyContinue; if (\$null -ne \$cfg) { Write-Output \"\$(\$cfg.DuplexingMode)\" }",
        ],
      );
      if (result.exitCode != 0) return null;
      final line = (result.stdout?.toString() ?? '')
          .split(RegExp(r'[\r\n]+'))
          .map((e) => e.trim())
          .firstWhere(
            (e) => e.isNotEmpty,
            orElse: () => '',
          );
      if (line.isEmpty) return null;
      return _parseWindowsDuplexMode(line);
    } catch (_) {
      return null;
    }
  }

  Future<bool> _setWindowsPrinterDuplexMode({
    required String printerName,
    required PrintDuplexMode mode,
    required String debugSource,
  }) async {
    if (!Platform.isWindows) return false;
    final token = _windowsDuplexToken(mode);
    if (token == null) return false;
    final escapedName = printerName.replaceAll("'", "''");
    try {
      final result = await Process.run(
        'powershell',
        <String>[
          '-NoProfile',
          '-Command',
          "Set-PrintConfiguration -PrinterName '$escapedName' -DuplexingMode $token -ErrorAction Stop",
        ],
        runInShell: true,
      );
      _printLog(
        debugSource,
        'Set duplex mode=$token exit=${result.exitCode} stdout="${_compact(result.stdout)}" stderr="${_compact(result.stderr)}"',
      );
      return result.exitCode == 0;
    } catch (e) {
      _printLog(debugSource, 'Set duplex mode failed: ${_compact(e)}');
      return false;
    }
  }

  Future<void> _restoreWindowsPrinterDuplexLater({
    required String printerName,
    required PrintDuplexMode mode,
    required String debugSource,
    Duration delay = const Duration(seconds: 12),
  }) async {
    await Future<void>.delayed(delay);
    final token = _windowsDuplexToken(mode);
    if (token == null) return;
    await _setWindowsPrinterDuplexMode(
      printerName: printerName,
      mode: mode,
      debugSource: '$debugSource.restore',
    );
  }

  String? _resolveAcrobatExecutablePath() {
    const candidates = <String>[
      r'C:\Program Files\Adobe\Acrobat DC\Acrobat\Acrobat.exe',
      r'C:\Program Files\Adobe\Acrobat Reader DC\Reader\AcroRd32.exe',
      r'C:\Program Files (x86)\Adobe\Acrobat DC\Acrobat\Acrobat.exe',
      r'C:\Program Files (x86)\Adobe\Acrobat Reader DC\Reader\AcroRd32.exe',
    ];
    for (final path in candidates) {
      if (File(path).existsSync()) return path;
    }
    return null;
  }

  Future<
      ({
        String driver,
        String port,
        String? hostAddress,
        int? portNumber,
      })?> _loadWindowsPrinterMeta(String printerName) async {
    if (!Platform.isWindows) return null;
    final escapedName = printerName.replaceAll("'", "''");
    try {
      final result = await Process.run(
        'powershell',
        <String>[
          '-NoProfile',
          '-Command',
          "\$p = Get-CimInstance -ClassName Win32_Printer | Where-Object { \$_.Name -eq '$escapedName' } | Select-Object -First 1; if (\$null -ne \$p) { \$port = Get-PrinterPort -Name \$p.PortName -ErrorAction SilentlyContinue; \$hostAddress = ''; \$portNumber = ''; if (\$null -ne \$port) { \$hostAddress = [string]\$port.PrinterHostAddress; \$portNumber = [string]\$port.PortNumber }; Write-Output \"\$(\$p.DriverName)||\$(\$p.PortName)||\$hostAddress||\$portNumber\" }",
        ],
      );
      if (result.exitCode != 0) return null;
      final line = (result.stdout?.toString() ?? '')
          .split(RegExp(r'[\r\n]+'))
          .map((e) => e.trim())
          .firstWhere(
            (e) => e.isNotEmpty,
            orElse: () => '',
          );
      if (line.isEmpty || !line.contains('||')) return null;
      final parts = line.split('||');
      if (parts.length < 2) return null;
      final driver = parts[0].trim();
      final port = parts[1].trim();
      if (driver.isEmpty || port.isEmpty) return null;
      final hostAddress = parts.length > 2 ? parts[2].trim() : '';
      final portNumber =
          parts.length > 3 ? int.tryParse(parts[3].trim()) : null;
      return (
        driver: driver,
        port: port,
        hostAddress: hostAddress.isEmpty ? null : hostAddress,
        portNumber: portNumber,
      );
    } catch (_) {
      return null;
    }
  }

  Future<bool> _tryDirectAcrobatPrintTo({
    required String target,
    required String printerName,
    required String debugSource,
  }) async {
    if (!Platform.isWindows) return false;
    if (!target.toLowerCase().endsWith('.pdf')) return false;
    final normalizedPrinter = printerName.trim();
    if (normalizedPrinter.isEmpty) return false;

    final acrobatExe = _resolveAcrobatExecutablePath();
    if (acrobatExe == null) {
      _printLog(debugSource, 'Acrobat executable not found for direct /t.');
      return false;
    }

    final meta = await _loadWindowsPrinterMeta(normalizedPrinter);
    if (meta == null) {
      _printLog(
        debugSource,
        'Printer meta(driver/port) not found for "$normalizedPrinter".',
      );
      return false;
    }

    try {
      final beforeJobCount =
          await _loadWindowsPrinterJobCount(normalizedPrinter)
              .timeout(const Duration(seconds: 2), onTimeout: () => null);
      final startedAt = DateTime.now();
      _printLog(
        debugSource,
        'Try direct Acrobat /t exe="$acrobatExe" printer="$normalizedPrinter" driver="${meta.driver}" port="${meta.port}" beforeJobs=${beforeJobCount ?? -1}',
      );
      final process = await Process.start(
        acrobatExe,
        <String>[
          '/n',
          '/s',
          '/o',
          '/h',
          '/t',
          target,
          normalizedPrinter,
          meta.driver,
          meta.port,
        ],
        runInShell: false,
      );
      _printLog(
          debugSource, 'Direct Acrobat /t process started pid=${process.pid}');

      final stdoutFuture = process.stdout.transform(utf8.decoder).join();
      final stderrFuture = process.stderr.transform(utf8.decoder).join();
      const acrobatExitWait = Duration(seconds: 12);
      late int exitCode;
      late String out;
      late String err;
      try {
        exitCode = await process.exitCode.timeout(acrobatExitWait);
        out = (await stdoutFuture).trim();
        err = (await stderrFuture).trim();
      } on TimeoutException {
        _printLog(
          debugSource,
          'Direct Acrobat /t exitCode wait exceeded ${acrobatExitWait.inSeconds}s; polling spooler.',
        );
        if (beforeJobCount != null) {
          final accepted = await _waitForSpoolerJobIncrease(
            printerName: normalizedPrinter,
            beforeJobCount: beforeJobCount,
            debugSource: debugSource,
            reason: 'acrobat-timeout',
            maxWait: const Duration(seconds: 5),
          );
          if (accepted) return true;
        }
        final elapsedMs = DateTime.now().difference(startedAt).inMilliseconds;
        if (elapsedMs >= 5000) {
          _printLog(
            debugSource,
            'Direct Acrobat /t timeout but elapsed=${elapsedMs}ms; assuming accepted to avoid duplicate dialog.',
          );
          return true;
        }
        return false;
      }
      if (out.isNotEmpty) {
        _printLog(debugSource, 'Direct Acrobat /t stdout="${_compact(out)}"');
      }
      if (err.isNotEmpty) {
        _printLog(debugSource, 'Direct Acrobat /t stderr="${_compact(err)}"');
      }
      final elapsedMs = DateTime.now().difference(startedAt).inMilliseconds;
      _printLog(
        debugSource,
        'Direct Acrobat /t process exit=$exitCode elapsedMs=$elapsedMs',
      );
      if (exitCode == 0) return true;

      if (beforeJobCount != null) {
        final accepted = await _waitForSpoolerJobIncrease(
          printerName: normalizedPrinter,
          beforeJobCount: beforeJobCount,
          debugSource: debugSource,
          reason: 'acrobat-nonzero-exit-$exitCode',
          maxWait: const Duration(seconds: 5),
        );
        if (accepted) return true;
      }
      if (out.isEmpty && err.isEmpty && elapsedMs >= 5000) {
        _printLog(
          debugSource,
          'Direct Acrobat /t exited non-zero but looked accepted (silent output + elapsed=${elapsedMs}ms). Skip PrintTo fallback to avoid duplicate print dialog.',
        );
        return true;
      }
      return false;
    } catch (_) {
      _printLog(debugSource, 'Direct Acrobat /t threw exception.');
      return false;
    }
  }

  String? _extractIpFromPrinterPort(String portRaw) {
    final cleaned = portRaw.trim();
    if (cleaned.isEmpty) return null;
    final match =
        RegExp(r'(\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3})').firstMatch(cleaned);
    return match?.group(1);
  }

  String? _resolveRawTcpHostFromPrinterMeta(
    ({
      String driver,
      String port,
      String? hostAddress,
      int? portNumber,
    }) meta,
  ) {
    final host = (meta.hostAddress ?? '').trim();
    final hostIp = _extractIpFromPrinterPort(host);
    if (hostIp != null) return hostIp;
    if (host.isNotEmpty && !host.contains('System.Management.Automation')) {
      return host;
    }
    return _extractIpFromPrinterPort(meta.port);
  }

  String? _pjlDuplexCommands(PrintDuplexMode mode) {
    switch (mode) {
      case PrintDuplexMode.systemDefault:
        return null;
      case PrintDuplexMode.oneSided:
        return '@PJL SET DUPLEX=OFF\r\n';
      case PrintDuplexMode.twoSidedLongEdge:
        return '@PJL SET DUPLEX=ON\r\n@PJL SET BINDING=LONGEDGE\r\n';
      case PrintDuplexMode.twoSidedShortEdge:
        return '@PJL SET DUPLEX=ON\r\n@PJL SET BINDING=SHORTEDGE\r\n';
    }
  }

  /// PJL `@PJL SET PAPER=...` 커맨드 조각을 생성한다.
  /// raw TCP(9100) 경로에서 프린터가 용지 토큰을 인식하도록 PDF 앞에 삽입한다.
  String? _pjlPaperCommands(String preferredPaperSize) {
    final token = _windowsPaperSizeToken(preferredPaperSize);
    if (token == null) return null;
    // PJL 표준 용지 토큰(대다수 벤더 공통). B4는 JISB4 별칭을 함께 사용.
    String? pjlToken;
    switch (token) {
      case 'A3':
        pjlToken = 'A3';
        break;
      case 'A4':
        pjlToken = 'A4';
        break;
      case 'A5':
        pjlToken = 'A5';
        break;
      case 'B4':
        pjlToken = 'JISB4';
        break;
      case 'B5':
        pjlToken = 'JISB5';
        break;
      case '8K':
        pjlToken = '8K';
        break;
      case 'NorthAmericaLetter':
        pjlToken = 'LETTER';
        break;
      case 'NorthAmericaLegal':
        pjlToken = 'LEGAL';
        break;
      default:
        pjlToken = null;
    }
    if (pjlToken == null) return null;
    return '@PJL SET PAPER=$pjlToken\r\n';
  }

  Future<bool> _tryRawTcpPrint({
    required String target,
    required String portHost,
    required String debugSource,
    int tcpPort = 9100,
    PrintDuplexMode duplexMode = PrintDuplexMode.systemDefault,
    String preferredPaperSize = '',
  }) async {
    if (!Platform.isWindows) return false;

    final file = File(target);
    if (!await file.exists()) {
      _printLog(debugSource, 'Raw TCP: file not found "$target"');
      return false;
    }

    try {
      final duplexLabel = _duplexModeLabel(duplexMode);
      final paperLabel = _paperSizeLabel(preferredPaperSize);
      _printLog(
        debugSource,
        'Try raw TCP print to $portHost:$tcpPort duplex=$duplexLabel paper=$paperLabel',
      );
      final socket = await Socket.connect(
        portHost,
        tcpPort,
        timeout: const Duration(seconds: 5),
      );

      final pdfBytes = await file.readAsBytes();
      _printLog(
        debugSource,
        'Raw TCP connected, sending ${pdfBytes.length} bytes',
      );

      const uel = '\x1b%-12345X';
      final duplexPjl = _pjlDuplexCommands(duplexMode) ?? '';
      final paperPjl = _pjlPaperCommands(preferredPaperSize) ?? '';
      socket.add(utf8.encode(
        '$uel@PJL\r\n$paperPjl$duplexPjl@PJL ENTER LANGUAGE = PDF\r\n',
      ));
      socket.add(pdfBytes);
      socket.add(utf8.encode('$uel@PJL EOJ\r\n$uel'));

      await socket.flush();
      try {
        await socket.close().timeout(const Duration(seconds: 5));
      } catch (e) {
        _printLog(
          debugSource,
          'Raw TCP close timed out or failed (${_compact(e)}); destroying socket.',
        );
        try {
          socket.destroy();
        } catch (_) {}
      }
      _printLog(
        debugSource,
        'Raw TCP print completed (${pdfBytes.length} bytes, duplex=$duplexLabel).',
      );
      return true;
    } catch (e) {
      _printLog(debugSource, 'Raw TCP print failed: ${_compact(e)}');
      return false;
    }
  }

  Future<List<String>> listInstalledPrinters() async {
    if (!Platform.isWindows) return const <String>[];
    try {
      final result = await Process.run(
        'powershell',
        <String>[
          '-NoProfile',
          '-Command',
          'Get-CimInstance -ClassName Win32_Printer | Select-Object -ExpandProperty Name',
        ],
      );
      if (result.exitCode != 0) return const <String>[];
      final out = result.stdout?.toString() ?? '';
      final printers = out
          .split(RegExp(r'[\r\n]+'))
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toSet()
          .toList()
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      return printers;
    } catch (_) {
      return const <String>[];
    }
  }

  Future<String?> loadConfiguredPrinter(PrintRoutingChannel channel) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = (prefs.getString(_prefKeyOf(channel)) ?? '').trim();
    return raw.isEmpty ? null : raw;
  }

  Future<void> saveConfiguredPrinter({
    required PrintRoutingChannel channel,
    required String? printerName,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final normalized = (printerName ?? '').trim();
    final key = _prefKeyOf(channel);
    if (normalized.isEmpty) {
      await prefs.remove(key);
      return;
    }
    await prefs.setString(key, normalized);
  }

  bool _isA4PaperLabel(String raw) {
    final normalized =
        raw.trim().toUpperCase().replaceAll(RegExp(r'[\s\-_]+'), '');
    return normalized == 'A4';
  }

  bool _isA4PageSize(Size size) {
    bool near(Size a, Size b) =>
        (a.width - b.width).abs() <= 8 && (a.height - b.height).abs() <= 8;
    const portrait = Size(595, 842);
    const landscape = Size(842, 595);
    return near(size, portrait) || near(size, landscape);
  }

  /// 문제지 뒤에 붙은 A4 빠른정답·해설만 떼어 낸다. 본문도 A4면 null.
  Future<({String bodyPath, String answerPath, int answerPages})?>
      _splitTrailingA4Pages(String path) async {
    sf.PdfDocument? doc;
    try {
      final bytes = await File(path).readAsBytes();
      doc = sf.PdfDocument(inputBytes: bytes);
      final pageCount = doc.pages.count;
      if (pageCount < 2) return null;
      var splitAt = pageCount;
      for (var i = pageCount - 1; i >= 0; i--) {
        if (!_isA4PageSize(doc.pages[i].size)) {
          splitAt = i + 1;
          break;
        }
        if (i == 0) splitAt = 0;
      }
      if (splitAt <= 0 || splitAt >= pageCount) return null;

      Future<String> writeRange(int start, int end, String prefix) async {
        final out = sf.PdfDocument();
        try {
          try {
            out.pageSettings.margins.all = 0;
          } catch (_) {}
          for (var i = start; i < end; i++) {
            final src = doc!.pages[i];
            final size = src.size;
            try {
              out.pageSettings.size = size;
              out.pageSettings.margins.all = 0;
            } catch (_) {}
            final page = out.pages.add();
            page.graphics.drawPdfTemplate(
              src.createTemplate(),
              Offset.zero,
              Size(size.width, size.height),
            );
          }
          final saved = await out.save();
          final filePath = p.join(
            Directory.systemTemp.path,
            '$prefix${DateTime.now().microsecondsSinceEpoch}.pdf',
          );
          await File(filePath).writeAsBytes(saved, flush: true);
          return filePath;
        } finally {
          out.dispose();
        }
      }

      final bodyPath = await writeRange(0, splitAt, 'print_body_');
      final answerPath = await writeRange(splitAt, pageCount, 'print_a4_');
      return (
        bodyPath: bodyPath,
        answerPath: answerPath,
        answerPages: pageCount - splitAt,
      );
    } catch (e) {
      _printLog('print.split', 'A4 부록 분리 실패: $e');
      return null;
    } finally {
      doc?.dispose();
    }
  }

  /// Windows에서 Acrobat 직접 인쇄·PrintTo·Print 동사로 스풀러에 넘긴 경우 `true`.
  /// 그 외(파일만 연 경우 등)는 `false`.
  Future<bool> printFile({
    required String path,
    required PrintRoutingChannel channel,
    PrintDuplexMode duplexMode = PrintDuplexMode.systemDefault,
    String preferredPaperSize = '',
    String debugSource = 'unknown',
    bool skipRawTcpFirst = false,
  }) async {
    final target = path.trim();
    if (target.isEmpty) {
      _printLog(debugSource, 'printFile skipped: empty path');
      return false;
    }

    final configuredPrinter = await loadConfiguredPrinter(channel);
    final exists = await File(target).exists();
    _printLog(
      debugSource,
      'printFile request channel=$channel exists=$exists duplex=${_duplexModeLabel(duplexMode)} paper=${_paperSizeLabel(preferredPaperSize)} skipRawTcpFirst=$skipRawTcpFirst printer="${configuredPrinter ?? ''}" path="$target"',
    );
    if (!_isA4PaperLabel(preferredPaperSize)) {
      final split = await _splitTrailingA4Pages(target);
      if (split != null) {
        _printLog(
          debugSource,
          '빠른정답·해설 ${split.answerPages}쪽은 A4로 따로 인쇄합니다.',
        );
        final bodyOk = await _printWithRouting(
          target: split.bodyPath,
          printerName: configuredPrinter,
          channel: channel,
          duplexMode: duplexMode,
          preferredPaperSize: preferredPaperSize,
          debugSource: '$debugSource.body',
          skipRawTcpFirst: skipRawTcpFirst,
        );
        final answerOk = await _printWithRouting(
          target: split.answerPath,
          printerName: configuredPrinter,
          channel: channel,
          duplexMode: duplexMode,
          preferredPaperSize: 'A4',
          debugSource: '$debugSource.answers',
          skipRawTcpFirst: skipRawTcpFirst,
        );
        return bodyOk && answerOk;
      }
    }
    return _printWithRouting(
      target: target,
      printerName: configuredPrinter,
      channel: channel,
      duplexMode: duplexMode,
      preferredPaperSize: preferredPaperSize,
      debugSource: debugSource,
      skipRawTcpFirst: skipRawTcpFirst,
    );
  }

  Future<bool> _printWithRouting({
    required String target,
    required String? printerName,
    required PrintRoutingChannel channel,
    required PrintDuplexMode duplexMode,
    required String preferredPaperSize,
    required String debugSource,
    bool skipRawTcpFirst = false,
  }) async {
    try {
      if (Platform.isWindows) {
        final qPath = _psSingleQuoted(target);
        final normalizedPrinter = (printerName ?? '').trim();
        _printLog(
          debugSource,
          'Windows route start channel=$channel duplex=${_duplexModeLabel(duplexMode)} paper=${_paperSizeLabel(preferredPaperSize)} skipRawTcpFirst=$skipRawTcpFirst printer="${normalizedPrinter.isEmpty ? '(none)' : normalizedPrinter}"',
        );
        bool shouldRestoreDuplex = false;
        PrintDuplexMode? restoreDuplexMode;
        bool shouldRestorePaperSize = false;
        String? restorePaperSizeToken;
        Duration paperRestoreDelay = const Duration(seconds: 12);
        try {
          if (normalizedPrinter.isNotEmpty &&
              duplexMode != PrintDuplexMode.systemDefault) {
            restoreDuplexMode =
                await _loadWindowsPrinterDuplexMode(normalizedPrinter);
            final applied = await _setWindowsPrinterDuplexMode(
              printerName: normalizedPrinter,
              mode: duplexMode,
              debugSource: '$debugSource.duplex',
            );
            if (restoreDuplexMode != null && restoreDuplexMode != duplexMode) {
              shouldRestoreDuplex = applied;
            } else {
              _printLog(
                '$debugSource.duplex',
                'Refreshed duplex override without restore: current=${_duplexModeLabel(restoreDuplexMode ?? PrintDuplexMode.systemDefault)} requested=${_duplexModeLabel(duplexMode)} applied=$applied',
              );
            }
          }

          if (normalizedPrinter.isNotEmpty) {
            final requestedPaperToken =
                _windowsPaperSizeToken(preferredPaperSize);

            // For prints with specific paper size or explicit duplex mode,
            // try raw TCP first. This bypasses Acrobat/PrintTo, which can
            // ignore the queue's current duplex setting on some drivers.
            final shouldTryRawTcp = !skipRawTcpFirst &&
                (requestedPaperToken != null ||
                    duplexMode != PrintDuplexMode.systemDefault);
            if (skipRawTcpFirst) {
              _printLog(
                debugSource,
                'Raw TCP skipped: skipRawTcpFirst=true (driver spooler route).',
              );
            }
            if (shouldTryRawTcp) {
              final tcpMeta = await _loadWindowsPrinterMeta(normalizedPrinter);
              if (tcpMeta != null) {
                final portHost = _resolveRawTcpHostFromPrinterMeta(tcpMeta);
                if (portHost != null) {
                  final rawPrinted = await _tryRawTcpPrint(
                    target: target,
                    portHost: portHost,
                    debugSource: debugSource,
                    duplexMode: duplexMode,
                    preferredPaperSize: preferredPaperSize,
                  );
                  if (rawPrinted) {
                    _printLog(
                      debugSource,
                      'Printed via raw TCP to $portHost:9100.',
                    );
                    return true;
                  }
                } else {
                  _printLog(
                    debugSource,
                    'Raw TCP skipped: no host/IP for port="${tcpMeta.port}".',
                  );
                }
              }
            }

            if (requestedPaperToken != null) {
              final currentPaperRaw =
                  await _loadWindowsPrinterPaperSize(normalizedPrinter);
              if (currentPaperRaw != null &&
                  currentPaperRaw.trim().isNotEmpty &&
                  !_isSamePaperSize(
                    currentRaw: currentPaperRaw,
                    requestedRaw: requestedPaperToken,
                  )) {
                final currentToken = _windowsPaperSizeToken(currentPaperRaw) ??
                    currentPaperRaw.trim();
                final applied = await _setWindowsPrinterPaperSize(
                  printerName: normalizedPrinter,
                  paperSizeToken: requestedPaperToken,
                  debugSource: '$debugSource.paper',
                );
                shouldRestorePaperSize = applied;
                restorePaperSizeToken = currentToken;
              } else {
                _printLog(
                  '$debugSource.paper',
                  'Skip paper override: current=${_paperSizeLabel(currentPaperRaw ?? '')} requested=${_paperSizeLabel(requestedPaperToken)}',
                );
              }
            }

            final directAcrobatPrinted = await _tryDirectAcrobatPrintTo(
              target: target,
              printerName: normalizedPrinter,
              debugSource: debugSource,
            );
            if (directAcrobatPrinted) {
              if (shouldRestorePaperSize) {
                paperRestoreDelay = const Duration(seconds: 45);
              }
              _printLog(debugSource, 'Printed via direct Acrobat /t route.');
              return true;
            }

            final qPrinter = _psSingleQuoted(normalizedPrinter);
            final printerMeta =
                await _loadWindowsPrinterMeta(normalizedPrinter);
            final printToCommand = (printerMeta == null)
                ? 'Start-Process -FilePath $qPath -Verb PrintTo -ArgumentList $qPrinter'
                : (() {
                    final qDriver = _psSingleQuoted(printerMeta.driver);
                    final qPort = _psSingleQuoted(printerMeta.port);
                    return 'Start-Process -FilePath $qPath -Verb PrintTo -ArgumentList @($qPrinter,$qDriver,$qPort)';
                  })();
            final printTo = await Process.run(
              'powershell',
              <String>[
                '-NoProfile',
                '-Command',
                printToCommand,
              ],
              runInShell: true,
            );
            _printLog(
              debugSource,
              'PrintTo exit=${printTo.exitCode} meta=${printerMeta == null ? "none" : "driver+port"} stdout="${_compact(printTo.stdout)}" stderr="${_compact(printTo.stderr)}"',
            );
            if (printTo.exitCode == 0) {
              if (shouldRestorePaperSize) {
                // PrintTo completion timing is app-dependent; keep longer restore window.
                paperRestoreDelay = const Duration(seconds: 120);
              }
              _printLog(debugSource, 'Printed via PowerShell PrintTo route.');
              return true;
            }
          }
        } finally {
          final paperTokenToRestore = restorePaperSizeToken;
          if (normalizedPrinter.isNotEmpty &&
              shouldRestorePaperSize &&
              paperTokenToRestore != null &&
              paperTokenToRestore.trim().isNotEmpty) {
            _printLog(
              '$debugSource.paper',
              'Schedule paper restore token=$paperTokenToRestore delay=${paperRestoreDelay.inSeconds}s',
            );
            unawaited(_restoreWindowsPrinterPaperSizeLater(
              printerName: normalizedPrinter,
              paperSizeToken: paperTokenToRestore,
              debugSource: debugSource,
              delay: paperRestoreDelay,
            ));
          }
          if (normalizedPrinter.isNotEmpty &&
              shouldRestoreDuplex &&
              restoreDuplexMode != null &&
              _windowsDuplexToken(restoreDuplexMode) != null) {
            unawaited(_restoreWindowsPrinterDuplexLater(
              printerName: normalizedPrinter,
              mode: restoreDuplexMode,
              debugSource: debugSource,
            ));
          }
        }

        final printResult = await Process.run(
          'powershell',
          <String>[
            '-NoProfile',
            '-Command',
            'Start-Process -FilePath $qPath -Verb Print',
          ],
          runInShell: true,
        );
        _printLog(
          debugSource,
          'Print fallback exit=${printResult.exitCode} stdout="${_compact(printResult.stdout)}" stderr="${_compact(printResult.stderr)}"',
        );
        if (printResult.exitCode == 0) {
          _printLog(debugSource, 'Printed via PowerShell Print fallback.');
          return true;
        }
        _printLog(debugSource, 'Print fallback failed. Will open file.');
        return false;
      }
    } catch (_) {
      _printLog(debugSource, 'Windows print route threw exception.');
      // fallthrough
    }
    _printLog(debugSource, 'Fallback to OpenFilex.open');
    await OpenFilex.open(target);
    return false;
  }
}
