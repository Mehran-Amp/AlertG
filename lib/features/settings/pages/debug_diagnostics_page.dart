import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../../../core/config.dart';
import '../../../core/services/device_health_service.dart';
import '../../../core/services/fcm_notification_service.dart';
import '../../../core/services/server_alert_service.dart';
import '../../../core/services/service_logger.dart';
import '../../../core/services/tts_service.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/oem_reliability_guide.dart';
import '../../alert_engine/repositories/json_alert_rule_repository.dart';
import '../models/app_settings.dart';
import '../services/settings_service.dart';
import 'notification_health_page.dart';
import 'subpages/reliability_settings_page.dart';

enum _CheckState { checking, pass, warn, fail }

enum _LogFilter { all, errors, notifications, syncAndHealth }

/// User-facing System Diagnostics, Notification Delivery Health & Hardware Test Center.
class DebugDiagnosticsPage extends StatefulWidget {
  /// Allows widget tests to render deterministically without kicking off
  /// live network/platform probes automatically when set to `false`.
  final bool autoRunChecks;
  final http.Client? httpClient;

  const DebugDiagnosticsPage({
    super.key,
    this.autoRunChecks = true,
    this.httpClient,
  });

  @override
  State<DebugDiagnosticsPage> createState() => _DebugDiagnosticsPageState();
}

class _DebugDiagnosticsPageState extends State<DebugDiagnosticsPage>
    with SingleTickerProviderStateMixin {
  static const MethodChannel _nativeChannel =
      MethodChannel('com.example.bitcoin_checker/app_lifecycle');

  late final TabController _tabController;

  // --- Diagnostics state (Tab 1) ---
  bool _isRunningChecks = false;
  DateTime? _lastCheckedAt;

  // 1. Server connectivity
  _CheckState _serverState = _CheckState.checking;
  int? _serverPingMs;
  String? _serverDetail;

  // 2. FCM Cloud Push
  _CheckState _fcmState = _CheckState.checking;
  String? _fcmTail;

  // 3. Rules Sync
  _CheckState _syncState = _CheckState.checking;
  DateTime? _lastSyncOk;
  bool _syncPending = false;
  bool _deviceTransferred = false;
  bool _isResyncing = false;

  // 4. Device Permissions & Background Service
  _CheckState _permState = _CheckState.checking;
  bool? _notifGranted;
  bool? _batteryExempt;
  bool? _fgsRunning;
  OemDeviceGuide _oemGuide = OemDeviceGuide.generic;

  // 5. Heartbeat & Pending Acks
  _CheckState _heartbeatState = _CheckState.checking;
  int? _heartbeatAgeSec;
  int _pendingAcksCount = 0;

  // 6. Local Silence / Sound settings
  _CheckState _silenceState = _CheckState.pass;
  String? _silenceDetail;

  // --- Live Test state (Tab 2) ---
  bool _isSendingTestPush = false;
  bool? _testPushOk;
  String? _testPushMessage;

  bool _isSendingHeartbeat = false;
  bool? _heartbeatSendOk;
  String? _heartbeatSendMessage;

  bool _isPlayingAlarm = false;
  bool _isSpeakingTts = false;
  bool _isTestingFlash = false;
  Timer? _flashTimer;

  // --- Local Logs state (Tab 3) ---
  bool _isLoadingLogs = false;
  List<String> _logLines = const [];
  _LogFilter _logFilter = _LogFilter.all;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    if (widget.autoRunChecks) {
      unawaited(_runAllDiagnostics());
      unawaited(_loadLocalLogs());
    } else {
      _serverState = _CheckState.warn;
      _fcmState = _CheckState.warn;
      _syncState = _CheckState.warn;
      _permState = _CheckState.warn;
      _heartbeatState = _CheckState.warn;
    }
  }

  @override
  void dispose() {
    _flashTimer?.cancel();
    _tabController.dispose();
    super.dispose();
  }

  bool _isFaLang(String lang) => lang == 'fa' || lang == 'ar' || lang == 'ckb';

  // ---------------------------------------------------------------------------
  // Tab 1: Automated System Diagnostics
  // ---------------------------------------------------------------------------

  Future<void> _runAllDiagnostics() async {
    if (!mounted) return;
    final settings = context.read<SettingsService>().settings;
    final isFa = _isFaLang(settings.language);

    setState(() {
      _isRunningChecks = true;
      _serverState = _CheckState.checking;
      _fcmState = _CheckState.checking;
      _syncState = _CheckState.checking;
      _permState = _CheckState.checking;
      _heartbeatState = _CheckState.checking;
    });

    // Evaluate local silence/sound immediately
    _evaluateSilenceCheck(settings, isFa);

    // Run independent probes concurrently
    await Future.wait([
      _probeServer(isFa),
      _probeFcm(),
      _probeSync(),
      _probePermissionsAndDevice(),
      _probeHeartbeatAndAcks(),
    ]);

    if (mounted) {
      setState(() {
        _isRunningChecks = false;
        _lastCheckedAt = DateTime.now();
      });
    }
  }

  void _evaluateSilenceCheck(AppSettings settings, bool isFa) {
    final reasons = <String>[];
    if (settings.isSilentModeActive) {
      reasons.add(isFa ? 'حالت سکوت موقت فعال است' : 'Temporary Silent Mode is ON');
    }
    if (settings.quietHoursEnabled) {
      reasons.add(isFa ? 'ساعات خاموشی برنامه‌ریزی‌شده فعال است' : 'Scheduled Quiet Hours are ON');
    }
    if (!settings.soundEnabled && !settings.vibrationEnabled) {
      reasons.add(isFa ? 'هم صدا و هم ویبره خاموش هستند' : 'Both sound and vibration are disabled');
    } else if (!settings.soundEnabled) {
      reasons.add(isFa ? 'صدای آژیر خاموش است (فقط ویبره)' : 'Alarm sound is disabled (vibration only)');
    }

    if (reasons.isEmpty) {
      _silenceState = _CheckState.pass;
      _silenceDetail = isFa
          ? 'صدای هشدار (مطابق با صدای آلارم گوشی) و ویبره بدون محدودیت آماده هستند.'
          : 'Alarm sound (follows device alarm volume) and haptics are active with no mute overrides.';
    } else {
      _silenceState = _CheckState.warn;
      _silenceDetail = reasons.join(' • ');
    }
  }

  Future<void> _probeServer(bool isFa) async {
    final sw = Stopwatch()..start();
    try {
      final client = widget.httpClient;
      final uri = Uri.parse(ServerAlertService.baseUrl);
      final res = await (client != null ? client.get(uri) : http.get(uri))
          .timeout(const Duration(seconds: 6));
      sw.stop();
      final ms = sw.elapsedMilliseconds;
      final ok = res.statusCode >= 200 && res.statusCode < 500;
      if (mounted) {
        setState(() {
          _serverPingMs = ms;
          if (ok && ms <= 1800) {
            _serverState = _CheckState.pass;
            _serverDetail = isFa
                ? 'پاسخ سرور پایدار (${ms}ms)'
                : 'Server reachable (${ms}ms)';
          } else if (ok) {
            _serverState = _CheckState.warn;
            _serverDetail = isFa
                ? 'اتصال برقرار است اما پینگ بالاست (${ms}ms)'
                : 'Reachable with high latency (${ms}ms)';
          } else {
            _serverState = _CheckState.fail;
            _serverDetail = isFa
                ? 'پاسخ غیرمنتظره سرور (کد ${res.statusCode})'
                : 'Unexpected server status (${res.statusCode})';
          }
        });
      }
    } catch (_) {
      sw.stop();
      if (mounted) {
        setState(() {
          _serverPingMs = null;
          _serverState = _CheckState.fail;
          _serverDetail = isFa
              ? 'ارتباط با سرور برقرار نشد. اینترنت یا VPN را بررسی کنید.'
              : 'Could not reach server. Check your internet or VPN.';
        });
      }
    }
  }

  Future<void> _probeFcm() async {
    String? token = FCMNotificationService.currentToken;
    if (token == null || token.trim().isEmpty) {
      try {
        token = await FCMNotificationService.getFCMToken();
      } catch (_) {}
    }
    final trimmed = token?.trim() ?? '';
    final isReal = FCMNotificationService.isRealFCMActive ||
        (trimmed.isNotEmpty && !trimmed.startsWith('offline_'));
    final tail = trimmed.length > 6
        ? trimmed.substring(trimmed.length - 6)
        : (trimmed.isNotEmpty ? trimmed : null);

    if (mounted) {
      setState(() {
        _fcmTail = tail;
        if (isReal && tail != null) {
          _fcmState = _CheckState.pass;
        } else if (tail != null) {
          _fcmState = _CheckState.warn;
        } else {
          _fcmState = _CheckState.fail;
        }
      });
    }
  }

  Future<void> _probeSync() async {
    final lastOk = ServerAlertService.lastSyncOk;
    final pending = ServerAlertService.syncPending;
    final transferred = ServerAlertService.isDeviceTransferred;

    _CheckState state;
    if (transferred) {
      state = _CheckState.fail;
    } else if (pending) {
      state = _CheckState.warn;
    } else if (lastOk != null) {
      state = _CheckState.pass;
    } else {
      state = _CheckState.warn;
    }

    if (mounted) {
      setState(() {
        _lastSyncOk = lastOk;
        _syncPending = pending;
        _deviceTransferred = transferred;
        _syncState = state;
      });
    }
  }

  Future<void> _probePermissionsAndDevice() async {
    OemDeviceGuide guide = _oemGuide;
    try {
      guide = await OemDeviceGuide.detect();
    } catch (_) {}

    bool? notif;
    bool? battery;
    bool? fgs;

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        notif = await Permission.notification.status.isGranted;
      } catch (_) {}
      try {
        battery = await Permission.ignoreBatteryOptimizations.status.isGranted;
      } catch (_) {}
      try {
        fgs = await FlutterBackgroundService().isRunning();
      } catch (_) {}
    }

    _CheckState state;
    if (notif == false) {
      state = _CheckState.fail;
    } else if (battery == false || fgs == false) {
      state = _CheckState.warn;
    } else if (notif == true && battery == true) {
      state = _CheckState.pass;
    } else {
      state = _CheckState.warn;
    }

    if (mounted) {
      setState(() {
        _oemGuide = guide;
        _notifGranted = notif;
        _batteryExempt = battery;
        _fgsRunning = fgs;
        _permState = state;
      });
    }
  }

  Future<void> _probeHeartbeatAndAcks() async {
    int? ageSec;
    int pendingAcks = 0;

    final uid = (await ServerAlertService.getEffectiveUserId()).trim();
    if (uid.isNotEmpty) {
      try {
        final record = await DeviceHealthService.getDeviceHealth(userId: uid);
        if (record != null) {
          ageSec = (record['age_seconds'] as num?)?.toInt();
        }
      } catch (_) {}
    }

    try {
      final dir = await getApplicationDocumentsDirectory();
      final acksDir = Directory('${dir.path}/acks');
      if (acksDir.existsSync()) {
        pendingAcks = acksDir
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.json') && !f.path.endsWith('.tmp'))
            .length;
      }
    } catch (_) {}

    _CheckState state;
    if (ageSec != null && !DeviceHealthService.isSilent(ageSec) && pendingAcks == 0) {
      state = _CheckState.pass;
    } else if (ageSec != null && DeviceHealthService.isSilent(ageSec)) {
      state = _CheckState.fail;
    } else {
      state = _CheckState.warn;
    }

    if (mounted) {
      setState(() {
        _heartbeatAgeSec = ageSec;
        _pendingAcksCount = pendingAcks;
        _heartbeatState = state;
      });
    }
  }

  Future<void> _triggerManualResync(bool isFa) async {
    setState(() => _isResyncing = true);
    bool ok = false;
    try {
      final repo = Provider.of<JsonAlertRuleRepository?>(context, listen: false);
      if (repo != null) {
        ok = await ServerAlertService.syncAllRulesToServer(repo.allRules);
      }
    } catch (e, st) {
      ServiceLogger.logError('diagnostics.resync', e, st).ignore();
    }
    if (!mounted) return;
    setState(() => _isResyncing = false);
    await _probeSync();
    if (!mounted) return;
    _showFeedback(
      ok
          ? (isFa ? 'همگام‌سازی هشدارها با سرور با موفقیت انجام شد.' : 'Alert rules synced with server.')
          : (isFa ? 'همگام‌سازی انجام نشد. اتصال سرور را بررسی کنید.' : 'Sync failed. Check server connection.'),
      isError: !ok,
    );
  }

  Future<void> _copyDiagnosticReport(AppSettings settings) async {
    final isFa = _isFaLang(settings.language);
    final lines = <String>[
      '=== ANI PriceAlert Diagnostic Report ===',
      'App Version: ${AppConfig.appVersionBuild}',
      'Device: ${_oemGuide.deviceLabel(isFa: false)} (OEM: ${_oemGuide.family.name}, SDK: ${_oemGuide.sdkInt})',
      'Timestamp: ${DateTime.now().toIso8601String()}',
      'Server: ${_serverState.name} (${_serverPingMs != null ? "${_serverPingMs}ms" : "no-ping"})',
      'FCM Push: ${_fcmState.name} (tail: ${_fcmTail != null ? "...$_fcmTail" : "none"})',
      'Sync: ${_syncState.name} (pending=$_syncPending, transferred=$_deviceTransferred, lastOk=${_lastSyncOk?.toIso8601String() ?? "never"})',
      'Permissions: notif=$_notifGranted, batteryUnrestricted=$_batteryExempt, fgsRunning=$_fgsRunning',
      'Heartbeat: ageSec=${_heartbeatAgeSec ?? "unknown"}, pendingAcks=$_pendingAcksCount',
      'Audio/Mute: sound=${settings.soundEnabled}, vibrate=${settings.vibrationEnabled}, tts=${settings.ttsEnabled}, vol=device, silentMode=${settings.isSilentModeActive}, quietHours=${settings.quietHoursEnabled}',
    ];

    await Clipboard.setData(ClipboardData(text: lines.join('\n')));
    if (!mounted) return;
    _showFeedback(
      isFa
          ? 'گزارش عیب‌یابی در کلیپ‌بورد کپی شد (بدون اطلاعات حساس).'
          : 'Diagnostic report copied to clipboard.',
    );
  }

  // ---------------------------------------------------------------------------
  // Tab 2: Live Delivery & Hardware Tests
  // ---------------------------------------------------------------------------

  Future<void> _runTestPush(bool isFa) async {
    setState(() {
      _isSendingTestPush = true;
      _testPushOk = null;
      _testPushMessage = null;
    });

    try {
      final res = await ServerAlertService.sendTestPush(
        customTitle: isFa ? '🔔 تست پوش ابری' : '🔔 Live Cloud Push Test',
        customBody: isFa
            ? 'اتصال سرور و کانال پوش گوشی شما کاملاً فعال است.'
            : 'Server and cloud push channel are active.',
      );
      final ok = res['success'] == true;
      if (mounted) {
        setState(() {
          _isSendingTestPush = false;
          _testPushOk = ok;
          _testPushMessage = ok
              ? (isFa
                  ? 'درخواست پوش با موفقیت از سرور ارسال شد. اعلان باید ظرف چند ثانیه روی گوشی ظاهر شود.'
                  : 'Test push dispatched by server. Notification should arrive within seconds.')
              : (res['error']?.toString() ??
                  (isFa ? 'ارسال پوش ناموفق بود.' : 'Failed to dispatch test push.'));
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSendingTestPush = false;
          _testPushOk = false;
          _testPushMessage = isFa ? 'خطا در ارتباط با سرور: $e' : 'Server error: $e';
        });
      }
    }
  }

  Future<void> _runSendHeartbeat(bool isFa) async {
    setState(() {
      _isSendingHeartbeat = true;
      _heartbeatSendOk = null;
      _heartbeatSendMessage = null;
    });

    final uid = (await ServerAlertService.getEffectiveUserId()).trim();
    bool ok = false;
    if (uid.isNotEmpty) {
      ok = await DeviceHealthService.sendHeartbeat(userId: uid);
    }

    if (!mounted) return;
    setState(() {
      _isSendingHeartbeat = false;
      _heartbeatSendOk = ok;
      _heartbeatSendMessage = ok
          ? (isFa
              ? 'نبض سلامت دستگاه با موفقیت در سرور ثبت شد.'
              : 'Device health heartbeat recorded on server.')
          : (uid.isEmpty
              ? (isFa
                  ? 'شناسه دستگاه/کاربر ثبت نشده است.'
                  : 'No user/device ID registered yet.')
              : (isFa
                  ? 'ارسال نبض سلامت ناموفق بود. اتصال اینترنت را بررسی کنید.'
                  : 'Heartbeat failed. Check internet connection.'));
    });

    if (ok) {
      await _probeHeartbeatAndAcks();
    }
  }

  Future<void> _runTestAlarm(
    AppSettings settings,
    bool isFa, {
    bool isUpward = true,
  }) async {
    setState(() => _isPlayingAlarm = true);
    try {
      await _nativeChannel.invokeMethod('playAlarm', {
        'sound': settings.resolveTrendSound(isUpward: isUpward),
        'vibrate': true,
        'volume': 1.0,
      });
      _showFeedback(
        isFa ? 'آژیر تست در حال پخش است. برای قطع دکمه توقف را بزنید.' : 'Playing test alarm. Tap Stop to silence.',
      );
    } catch (_) {
      if (mounted) setState(() => _isPlayingAlarm = false);
      _showFeedback(
        isFa ? 'پخش آژیر در این دستگاه پشتیبانی نشد.' : 'Native alarm playback unavailable on this device.',
        isError: true,
      );
    }
  }

  Future<void> _stopTestAlarm(bool isFa) async {
    try {
      await _nativeChannel.invokeMethod('stopAlarm');
    } catch (_) {}
    if (mounted) {
      setState(() {
        _isPlayingAlarm = false;
        _isSpeakingTts = false;
      });
    }
    _showFeedback(isFa ? 'آژیر و صدای تست متوقف شد.' : 'Test alarm stopped.');
  }

  Future<void> _runTestTts(String lang, bool isFa) async {
    setState(() => _isSpeakingTts = true);
    try {
      await TtsService.instance.testVoice(lang);
      _showFeedback(
        isFa ? 'نمونه خوانش صوتی (TTS) اجرا شد.' : 'Voice TTS sample played.',
      );
    } catch (_) {
      _showFeedback(
        isFa ? 'موتور خوانش صوتی (TTS) پاسخ نداد.' : 'TTS engine unavailable.',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isSpeakingTts = false);
    }
  }

  Future<void> _runTestVibrate(bool isFa) async {
    try {
      await _nativeChannel.invokeMethod('vibrate');
    } catch (_) {
      try {
        await HapticFeedback.heavyImpact();
      } catch (_) {}
    }
    if (!mounted) return;
    _showFeedback(isFa ? 'دستور ویبره ارسال شد.' : 'Vibration triggered.');
  }

  Future<void> _toggleTestFlash(bool isFa) async {
    if (_isTestingFlash) {
      _flashTimer?.cancel();
      _flashTimer = null;
      try {
        await _nativeChannel.invokeMethod('stopFlashSOS');
      } catch (_) {}
      if (mounted) setState(() => _isTestingFlash = false);
      return;
    }

    setState(() => _isTestingFlash = true);
    try {
      await _nativeChannel.invokeMethod('startFlashSOS');
      _showFeedback(
        isFa ? 'فلاش SOS به مدت ۵ ثانیه فعال شد.' : 'SOS flash active for 5 seconds.',
      );
      _flashTimer?.cancel();
      _flashTimer = Timer(const Duration(seconds: 5), () async {
        try {
          await _nativeChannel.invokeMethod('stopFlashSOS');
        } catch (_) {}
        if (mounted) setState(() => _isTestingFlash = false);
      });
    } catch (_) {
      if (mounted) setState(() => _isTestingFlash = false);
      _showFeedback(
        isFa ? 'فلاش دوربین در این دستگاه در دسترس نیست.' : 'Camera flash unavailable on this device.',
        isError: true,
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Tab 3: Local Service Logs
  // ---------------------------------------------------------------------------

  Future<void> _loadLocalLogs() async {
    if (!mounted) return;
    setState(() => _isLoadingLogs = true);
    List<String> lines = const [];
    try {
      final dir = await getApplicationDocumentsDirectory();
      final logFile = File('${dir.path}/service_log.txt');
      if (logFile.existsSync()) {
        final raw = await logFile.readAsString();
        final all = LineSplitter.split(raw).where((l) => l.trim().isNotEmpty).toList();
        lines = all.length > 250 ? all.sublist(all.length - 250) : all;
      }
    } catch (_) {}
    if (mounted) {
      setState(() {
        _logLines = lines.reversed.toList();
        _isLoadingLogs = false;
      });
    }
  }

  Future<void> _clearLocalLogs(bool isFa) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final logFile = File('${dir.path}/service_log.txt');
      if (logFile.existsSync()) {
        await logFile.writeAsString('');
      }
      if (mounted) setState(() => _logLines = const []);
      _showFeedback(isFa ? 'گزارش رویدادهای محلی پاک شد.' : 'Local logs cleared.');
    } catch (_) {
      _showFeedback(
        isFa ? 'امکان پاک‌سازی فایل گزارش وجود نداشت.' : 'Could not clear local logs.',
        isError: true,
      );
    }
  }

  List<String> _filteredLogs() {
    switch (_logFilter) {
      case _LogFilter.all:
        return _logLines;
      case _LogFilter.errors:
        return _logLines.where((l) {
          final low = l.toLowerCase();
          return low.contains('error') || low.contains('fail') || low.contains('exception');
        }).toList();
      case _LogFilter.notifications:
        return _logLines.where((l) {
          final low = l.toLowerCase();
          return low.contains('fcm') ||
              low.contains('notif') ||
              low.contains('alarm') ||
              low.contains('flash') ||
              low.contains('push');
        }).toList();
      case _LogFilter.syncAndHealth:
        return _logLines.where((l) {
          final low = l.toLowerCase();
          return low.contains('sync') ||
              low.contains('health') ||
              low.contains('heartbeat') ||
              low.contains('ack');
        }).toList();
    }
  }

  void _showFeedback(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppTokens.negative : AppTokens.positive,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Formatting & Styling Helpers
  // ---------------------------------------------------------------------------

  int get _passedChecksCount {
    int count = 0;
    for (final s in [
      _serverState,
      _fcmState,
      _syncState,
      _permState,
      _heartbeatState,
      _silenceState,
    ]) {
      if (s == _CheckState.pass) count++;
    }
    return count;
  }

  int get _failedChecksCount {
    int count = 0;
    for (final s in [
      _serverState,
      _fcmState,
      _syncState,
      _permState,
      _heartbeatState,
      _silenceState,
    ]) {
      if (s == _CheckState.fail) count++;
    }
    return count;
  }

  Color _stateColor(_CheckState state, ThemeData theme) {
    switch (state) {
      case _CheckState.checking:
        return theme.colorScheme.primary;
      case _CheckState.pass:
        return AppTokens.positive;
      case _CheckState.warn:
        return AppTokens.warning;
      case _CheckState.fail:
        return AppTokens.negative;
    }
  }

  IconData _stateIcon(_CheckState state) {
    switch (state) {
      case _CheckState.checking:
        return Icons.hourglass_top_rounded;
      case _CheckState.pass:
        return Icons.check_circle_rounded;
      case _CheckState.warn:
        return Icons.warning_amber_rounded;
      case _CheckState.fail:
        return Icons.error_rounded;
    }
  }

  String _stateBadgeText(_CheckState state, bool isFa) {
    switch (state) {
      case _CheckState.checking:
        return isFa ? 'در حال بررسی' : 'Checking';
      case _CheckState.pass:
        return isFa ? 'سالم' : 'OK';
      case _CheckState.warn:
        return isFa ? 'نیاز به توجه' : 'Notice';
      case _CheckState.fail:
        return isFa ? 'خطا' : 'Issue';
    }
  }

  String _formatAge(int? seconds, bool isFa) {
    if (seconds == null) return isFa ? 'ثبت نشده' : 'None yet';
    if (seconds < 60) return isFa ? '$seconds ثانیه قبل' : '${seconds}s ago';
    final min = seconds ~/ 60;
    if (min < 60) return isFa ? '$min دقیقه قبل' : '${min}m ago';
    final hrs = min ~/ 60;
    return isFa ? '$hrs ساعت قبل' : '${hrs}h ago';
  }

  String _formatTime(DateTime? dt, bool isFa) {
    if (dt == null) return isFa ? 'هرگز' : 'Never';
    final diff = DateTime.now().difference(dt);
    if (diff.inSeconds < 60) {
      return isFa ? '${diff.inSeconds} ثانیه قبل' : '${diff.inSeconds}s ago';
    }
    if (diff.inMinutes < 60) {
      return isFa ? '${diff.inMinutes} دقیقه قبل' : '${diff.inMinutes}m ago';
    }
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>().settings;
    final lang = settings.language;
    final isFa = _isFaLang(lang);
    final theme = Theme.of(context);

    return Directionality(
      textDirection: isFa ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(
          title: Text(isFa ? 'عیب‌یابی و تست سیستم' : 'Diagnostics & System Tests'),
          actions: [
            IconButton(
              key: const Key('diag_appbar_refresh_btn'),
              tooltip: isFa ? 'بررسی مجدد' : 'Re-run checks',
              onPressed: _isRunningChecks ? null : _runAllDiagnostics,
              icon: _isRunningChecks
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded),
            ),
          ],
          bottom: TabBar(
            controller: _tabController,
            indicatorWeight: 2.5,
            labelStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
            unselectedLabelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
            tabs: [
              Tab(
                key: const Key('diag_tab_system'),
                icon: const Icon(Icons.health_and_safety_rounded, size: 19),
                text: isFa ? 'عیب‌یابی' : 'Diagnostics',
              ),
              Tab(
                key: const Key('diag_tab_tests'),
                icon: const Icon(Icons.tune_rounded, size: 19),
                text: isFa ? 'تست عملی' : 'Live Tests',
              ),
              Tab(
                key: const Key('diag_tab_logs'),
                icon: const Icon(Icons.receipt_long_rounded, size: 19),
                text: isFa ? 'رویدادها' : 'Logs',
              ),
            ],
          ),
        ),
        body: TabBarView(
          controller: _tabController,
          children: [
            _buildSystemCheckTab(context, theme, settings, lang, isFa),
            _buildLiveTestsTab(context, theme, settings, lang, isFa),
            _buildLogsTab(context, theme, isFa),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Tab 1 UI: System Diagnostics + Relocated Notification Delivery Health
  // ---------------------------------------------------------------------------

  Widget _buildSystemCheckTab(
    BuildContext context,
    ThemeData theme,
    AppSettings settings,
    String lang,
    bool isFa,
  ) {
    final passed = _passedChecksCount;
    final hasFail = _failedChecksCount > 0;
    final allOk = passed == 6 && !_isRunningChecks;
    final accent = _isRunningChecks
        ? theme.colorScheme.primary
        : allOk
            ? AppTokens.positive
            : hasFail
                ? AppTokens.negative
                : AppTokens.warning;

    final permSubtitle = () {
      if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
        return isFa
            ? 'بررسی مجوزهای پس‌زمینه مخصوص دستگاه‌های اندروید است.'
            : 'Background keep-alive checks apply on Android devices.';
      }
      final n = _notifGranted == true ? (isFa ? 'فعال' : 'ON') : (isFa ? 'غیرفعال' : 'OFF');
      final b = _batteryExempt == true ? (isFa ? 'بدون محدودیت' : 'Unrestricted') : (isFa ? 'محدود' : 'Restricted');
      final f = _fgsRunning == true ? (isFa ? 'در حال اجرا' : 'Running') : (isFa ? 'متوقف' : 'Stopped');
      return isFa
          ? 'اعلان: $n • باتری: $b • سرویس پس‌زمینه: $f'
          : 'Notifications: $n • Battery: $b • Service: $f';
    }();

    final syncSubtitle = () {
      if (_deviceTransferred) {
        return isFa
            ? 'این دستگاه به گوشی دیگری منتقل شده است و هشدارها روی دستگاه جدید فعال‌اند.'
            : 'Alerts were transferred to another device.';
      }
      if (_syncPending) {
        return isFa
            ? 'همگام‌سازی در صف انتظار است • آخرین همگام‌سازی موفق: ${_formatTime(_lastSyncOk, isFa)}'
            : 'Sync pending • Last OK: ${_formatTime(_lastSyncOk, isFa)}';
      }
      return isFa
          ? 'آخرین همگام‌سازی موفق با سرور: ${_formatTime(_lastSyncOk, isFa)}'
          : 'Last successful server sync: ${_formatTime(_lastSyncOk, isFa)}';
    }();

    final fcmSubtitle = () {
      if (_fcmState == _CheckState.pass) {
        return isFa
            ? 'توکن پوش واقعی فعال است (شناسه: ...$_fcmTail)'
            : 'Real FCM push token active (ID: ...$_fcmTail)';
      }
      if (_fcmState == _CheckState.warn) {
        return isFa
            ? 'شناسه آفلاین موقت ثبت شده؛ برای دریافت اعلان فوری اینترنت را بررسی کنید.'
            : 'Temporary offline token; check connectivity to register live FCM.';
      }
      return isFa
          ? 'توکن پوش دریافت نشده است. روی تلاش مجدد بزنید.'
          : 'No FCM push token registered yet. Tap retry.';
    }();

    final heartbeatSubtitle = () {
      final ageStr = _formatAge(_heartbeatAgeSec, isFa);
      if (_pendingAcksCount > 0) {
        return isFa
            ? 'آخرین نبض: $ageStr • $_pendingAcksCount تاییدیه دریافت در صف ارسال'
            : 'Last heartbeat: $ageStr • $_pendingAcksCount pending delivery acks';
      }
      return isFa
          ? 'آخرین نبض سلامت ثبت‌شده در سرور: $ageStr'
          : 'Last heartbeat recorded on server: $ageStr';
    }();

    return RefreshIndicator(
      onRefresh: _runAllDiagnostics,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          // Top Health Summary Card
          Container(
            key: const Key('diag_summary_card'),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: theme.cardColor,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: accent.withValues(alpha: 0.45)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        allOk
                            ? Icons.verified_rounded
                            : hasFail
                                ? Icons.gpp_bad_rounded
                                : Icons.shield_outlined,
                        color: accent,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _isRunningChecks
                                ? (isFa ? 'در حال بررسی سلامت سیستم...' : 'Running system checks...')
                                : allOk
                                    ? (isFa ? 'همه بخش‌ها سالم و آماده‌اند' : 'All systems healthy')
                                    : (isFa ? '$passed از ۶ بررسی در وضعیت سالم' : '$passed of 6 checks passed'),
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${_oemGuide.deviceLabel(isFa: isFa)} • v${AppConfig.appVersionBuild}'
                            '${_lastCheckedAt != null ? " • ${_formatTime(_lastCheckedAt, isFa)}" : ""}',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        key: const Key('diag_run_all_btn'),
                        onPressed: _isRunningChecks ? null : _runAllDiagnostics,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 44),
                        ),
                        icon: const Icon(Icons.play_arrow_rounded, size: 19),
                        label: Text(
                          isFa ? 'اجرای عیب‌یابی' : 'Run Checks',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: OutlinedButton.icon(
                        key: const Key('diag_copy_report_btn'),
                        onPressed: () => _copyDiagnosticReport(settings),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 44),
                        ),
                        icon: const Icon(Icons.copy_rounded, size: 17),
                        label: Text(
                          isFa ? 'کپی گزارش' : 'Copy Report',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Relocated Notification Delivery Health Card (moved from 24/7 Reliability)
          Material(
            color: theme.cardColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: theme.colorScheme.primary.withValues(alpha: 0.35)),
            ),
            child: InkWell(
              key: const Key('diag_open_notif_health_btn'),
              borderRadius: BorderRadius.circular(14),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => NotificationHealthPage(lang: lang),
                  ),
                );
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Icon(
                        Icons.notifications_active_rounded,
                        color: theme.colorScheme.primary,
                        size: 21,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isFa ? 'بررسی سلامت تحویل اعلان‌ها' : 'Notification Delivery Health',
                            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isFa
                                ? 'بررسی کامل صف تحویل، تاییدیه‌های دریافت و تست انتها به انتهای اعلان'
                                : 'Full delivery pipeline inspection, acks queue & end-to-end verification',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: theme.colorScheme.onSurface.withValues(alpha: 0.68),
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),

          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: Text(
              isFa ? 'چک‌لیست خودکار عیب‌یابی' : 'AUTOMATED SYSTEM CHECKS',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
              ),
            ),
          ),
          const SizedBox(height: 6),

          // Check 1: Server & Ping
          _buildDiagnosticRow(
            key: const Key('diag_check_server'),
            theme: theme,
            isFa: isFa,
            state: _serverState,
            title: isFa ? 'اتصال سرور و پینگ' : 'Server Connection & Ping',
            subtitle: _serverDetail ??
                (isFa ? 'در حال بررسی ارتباط با سرور هشدار...' : 'Checking alert server connectivity...'),
            actionLabel: _serverState == _CheckState.fail
                ? (isFa ? 'تست مجدد' : 'Retry')
                : null,
            onAction: _serverState == _CheckState.fail ? () => _probeServer(isFa) : null,
          ),

          // Check 2: FCM Cloud Push
          _buildDiagnosticRow(
            key: const Key('diag_check_fcm'),
            theme: theme,
            isFa: isFa,
            state: _fcmState,
            title: isFa ? 'کانال پوش ابری (FCM)' : 'Cloud Push Channel (FCM)',
            subtitle: fcmSubtitle,
            actionLabel: _fcmState != _CheckState.pass
                ? (isFa ? 'دریافت مجدد توکن' : 'Refresh Token')
                : null,
            onAction: _fcmState != _CheckState.pass ? _probeFcm : null,
          ),

          // Check 3: Alert Rules Sync
          _buildDiagnosticRow(
            key: const Key('diag_check_sync'),
            theme: theme,
            isFa: isFa,
            state: _syncState,
            title: isFa ? 'همگام‌سازی هشدارها با سرور' : 'Alert Rules Sync',
            subtitle: syncSubtitle,
            actionLabel: _syncState != _CheckState.pass && !_deviceTransferred
                ? (_isResyncing
                    ? (isFa ? 'در حال همگام‌سازی...' : 'Syncing...')
                    : (isFa ? 'همگام‌سازی مجدد' : 'Re-sync'))
                : null,
            onAction: (_syncState != _CheckState.pass && !_deviceTransferred && !_isResyncing)
                ? () => _triggerManualResync(isFa)
                : null,
          ),

          // Check 4: OS Permissions & Background Service
          _buildDiagnosticRow(
            key: const Key('diag_check_permissions'),
            theme: theme,
            isFa: isFa,
            state: _permState,
            title: isFa ? 'مجوزها و سرویس پس‌زمینه ۲۴/۷' : 'Permissions & 24/7 Background',
            subtitle: permSubtitle,
            actionLabel: _permState != _CheckState.pass
                ? (isFa ? 'اصلاح در پایداری ۲۴/۷' : 'Fix in Reliability')
                : null,
            onAction: _permState != _CheckState.pass
                ? () {
                    Navigator.of(context)
                        .push(
                          MaterialPageRoute(
                            builder: (_) => const ReliabilitySettingsPage(),
                          ),
                        )
                        .then((_) => _probePermissionsAndDevice());
                  }
                : null,
          ),

          // Check 5: Device Heartbeat & Pending Acks
          _buildDiagnosticRow(
            key: const Key('diag_check_heartbeat'),
            theme: theme,
            isFa: isFa,
            state: _heartbeatState,
            title: isFa ? 'نبض سلامت دستگاه و صف تایید' : 'Device Heartbeat & Ack Queue',
            subtitle: heartbeatSubtitle,
            actionLabel: _heartbeatState != _CheckState.pass
                ? (isFa ? 'ارسال نبض' : 'Send Pulse')
                : null,
            onAction: _heartbeatState != _CheckState.pass
                ? () => _runSendHeartbeat(isFa)
                : null,
          ),

          // Check 6: Local Silence / Audio Overrides
          _buildDiagnosticRow(
            key: const Key('diag_check_silence'),
            theme: theme,
            isFa: isFa,
            state: _silenceState,
            title: isFa ? 'وضعیت صدا، سکوت و ساعات خاموشی' : 'Audio, Silent Mode & Quiet Hours',
            subtitle: _silenceDetail ??
                (isFa ? 'بررسی محدودیت‌های صدای هشدار' : 'Checking local audio overrides'),
          ),
        ],
      ),
    );
  }

  Widget _buildDiagnosticRow({
    required Key key,
    required ThemeData theme,
    required bool isFa,
    required _CheckState state,
    required String title,
    required String subtitle,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final color = _stateColor(state, theme);

    return Container(
      key: key,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: state == _CheckState.fail
              ? AppTokens.negative.withValues(alpha: 0.45)
              : theme.dividerColor,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: state == _CheckState.checking
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: color),
                      )
                    : Icon(_stateIcon(state), size: 20, color: color),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _stateBadgeText(state, isFa),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: color,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.4,
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.72),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 10),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: OutlinedButton(
                onPressed: onAction,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                ),
                child: Text(actionLabel, style: const TextStyle(fontSize: 12)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Tab 2 UI: Live Delivery & Hardware Tests
  // ---------------------------------------------------------------------------

  Widget _buildLiveTestsTab(
    BuildContext context,
    ThemeData theme,
    AppSettings settings,
    String lang,
    bool isFa,
  ) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        // 1. Live Server Push Test
        _buildActionCard(
          theme: theme,
          icon: Icons.cloud_done_rounded,
          iconColor: theme.colorScheme.primary,
          title: isFa ? 'تست پوش ابری از سرور (FCM)' : 'Live Server Push Test (FCM)',
          description: isFa
              ? 'یک اعلان واقعی از سرور به همین گوشی ارسال می‌کند تا از باز بودن کامل مسیر دریافت مطمئن شوید.'
              : 'Dispatches a real push notification from the server to verify end-to-end delivery.',
          feedbackOk: _testPushOk,
          feedbackMessage: _testPushMessage,
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const Key('diag_test_push_btn'),
              onPressed: _isSendingTestPush ? null : () => _runTestPush(isFa),
              style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
              icon: _isSendingTestPush
                  ? const SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.notifications_active_rounded, size: 19),
              label: Text(
                _isSendingTestPush
                    ? (isFa ? 'در حال ارسال پوش تست...' : 'Sending Test Push...')
                    : (isFa ? 'ارسال پوش تست از سرور' : 'Send Test Push'),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),

        // 2. Relocated Immediate Health Heartbeat
        _buildActionCard(
          theme: theme,
          icon: Icons.monitor_heart_rounded,
          iconColor: AppTokens.positive,
          title: isFa ? 'ارسال فوری نبض سلامت (Heartbeat)' : 'Send Immediate Health Pulse',
          description: isFa
              ? 'وضعیت فعلی مجوزها، باتری و سرویس پس‌زمینه گوشی را همین الان به سرور گزارش می‌کند.'
              : 'Reports current notification, battery, and background service status to the server now.',
          feedbackOk: _heartbeatSendOk,
          feedbackMessage: _heartbeatSendMessage,
          child: SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const Key('diag_send_heartbeat_btn'),
              onPressed: _isSendingHeartbeat ? null : () => _runSendHeartbeat(isFa),
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
              icon: _isSendingHeartbeat
                  ? const SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.favorite_rounded, size: 18),
              label: Text(
                _isSendingHeartbeat
                    ? (isFa ? 'در حال ارسال نبض...' : 'Sending Pulse...')
                    : (isFa ? 'ارسال فوری نبض سلامت' : 'Send Health Heartbeat'),
              ),
            ),
          ),
        ),
        const SizedBox(height: 18),

        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Text(
            isFa ? 'تست سخت‌افزار و صدای هشدار' : 'HARDWARE & ALERT PLAYBACK TESTS',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
            ),
          ),
        ),
        const SizedBox(height: 6),

        // 3. Alarm Sound & Stop
        _buildActionCard(
          theme: theme,
          icon: Icons.volume_up_rounded,
          iconColor: AppTokens.warning,
          title: isFa ? 'آژیر صوتی و ویبره' : 'Audible Alarm & Vibration',
          description: isFa
              ? 'روند مثبت: ${settings.soundUpDisplayName ?? settings.soundUpName} • روند منفی: ${settings.soundDownDisplayName ?? settings.soundDownName} (مطابق با صدای آلارم گوشی).'
              : 'Up trend: ${settings.soundUpDisplayName ?? settings.soundUpName} • Down trend: ${settings.soundDownDisplayName ?? settings.soundDownName} (device alarm volume).',
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      key: const Key('diag_test_alarm_btn'),
                      onPressed: () => _runTestAlarm(settings, isFa, isUpward: true),
                      style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                      icon: const Icon(Icons.trending_up_rounded, size: 18, color: AppTokens.positive),
                      label: Text(isFa ? 'تست مثبت' : 'Play Up'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      key: const Key('diag_test_alarm_down_btn'),
                      onPressed: () => _runTestAlarm(settings, isFa, isUpward: false),
                      style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                      icon: const Icon(Icons.trending_down_rounded, size: 18, color: AppTokens.negative),
                      label: Text(isFa ? 'تست منفی' : 'Play Down'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const Key('diag_stop_alarm_btn'),
                  onPressed: () => _stopTestAlarm(isFa),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 42),
                    foregroundColor: AppTokens.negative,
                    side: _isPlayingAlarm
                        ? const BorderSide(color: AppTokens.negative, width: 1.5)
                        : null,
                  ),
                  icon: const Icon(Icons.stop_rounded, size: 19),
                  label: Text(
                    _isPlayingAlarm
                        ? (isFa ? 'توقف آژیر' : 'Stop Alarm')
                        : (isFa ? 'توقف' : 'Stop'),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 4. TTS, Vibrate & SOS Flash quick grid
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: theme.cardColor,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: theme.dividerColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isFa ? 'تست سریع امکانات جانبی' : 'Quick Hardware Checks',
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('diag_test_tts_btn'),
                      onPressed: _isSpeakingTts ? null : () => _runTestTts(lang, isFa),
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                      icon: const Icon(Icons.record_voice_over_rounded, size: 18),
                      label: Text(
                        isFa ? 'تست خوانش صوتی' : 'Test TTS',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('diag_test_vibrate_btn'),
                      onPressed: () => _runTestVibrate(isFa),
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                      icon: const Icon(Icons.vibration_rounded, size: 18),
                      label: Text(
                        isFa ? 'تست ویبره' : 'Vibrate',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const Key('diag_test_flash_btn'),
                  onPressed: () => _toggleTestFlash(isFa),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    foregroundColor: _isTestingFlash ? AppTokens.warning : null,
                  ),
                  icon: Icon(
                    _isTestingFlash ? Icons.flashlight_off_rounded : Icons.flashlight_on_rounded,
                    size: 18,
                  ),
                  label: Text(
                    _isTestingFlash
                        ? (isFa ? 'خاموش کردن فلاش SOS' : 'Stop SOS Flash')
                        : (isFa ? 'تست فلاش دوربین (SOS ۵ ثانیه)' : 'Test Camera Flash (5s SOS)'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildActionCard({
    required ThemeData theme,
    required IconData icon,
    required Color iconColor,
    required String title,
    required String description,
    required Widget child,
    bool? feedbackOk,
    String? feedbackMessage,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: iconColor, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            description,
            style: TextStyle(
              fontSize: 12,
              height: 1.45,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
            ),
          ),
          const SizedBox(height: 12),
          child,
          if (feedbackMessage != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
              decoration: BoxDecoration(
                color: (feedbackOk == true ? AppTokens.positive : AppTokens.negative)
                    .withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: (feedbackOk == true ? AppTokens.positive : AppTokens.negative)
                      .withValues(alpha: 0.35),
                ),
              ),
              child: Text(
                feedbackMessage,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.4,
                  color: feedbackOk == true ? AppTokens.positive : AppTokens.negative,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Tab 3 UI: Local Device Event Logs
  // ---------------------------------------------------------------------------

  Widget _buildLogsTab(BuildContext context, ThemeData theme, bool isFa) {
    final visibleLogs = _filteredLogs();

    return Column(
      children: [
        // Filter & Action Toolbar
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _buildLogFilterButton(theme, _LogFilter.all, isFa ? 'همه' : 'All'),
                    const SizedBox(width: 8),
                    _buildLogFilterButton(theme, _LogFilter.errors, isFa ? 'خطاها' : 'Errors'),
                    const SizedBox(width: 8),
                    _buildLogFilterButton(theme, _LogFilter.notifications, isFa ? 'اعلان و پوش' : 'Push & Alerts'),
                    const SizedBox(width: 8),
                    _buildLogFilterButton(theme, _LogFilter.syncAndHealth, isFa ? 'همگام‌سازی و نبض' : 'Sync & Health'),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Text(
                      isFa ? '${visibleLogs.length} رویداد محلی' : '${visibleLogs.length} local entries',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    TextButton.icon(
                      key: const Key('diag_logs_refresh_btn'),
                      onPressed: _isLoadingLogs ? null : _loadLocalLogs,
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      ),
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: Text(isFa ? 'بروزرسانی' : 'Refresh', style: const TextStyle(fontSize: 12)),
                    ),
                    TextButton.icon(
                      key: const Key('diag_logs_copy_btn'),
                      onPressed: visibleLogs.isEmpty
                          ? null
                          : () async {
                              await Clipboard.setData(ClipboardData(text: visibleLogs.join('\n')));
                              if (!mounted) return;
                              _showFeedback(isFa ? 'گزارش رویدادها کپی شد.' : 'Logs copied.');
                            },
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      ),
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: Text(isFa ? 'کپی' : 'Copy', style: const TextStyle(fontSize: 12)),
                    ),
                    TextButton.icon(
                      key: const Key('diag_logs_clear_btn'),
                      onPressed: _logLines.isEmpty ? null : () => _clearLocalLogs(isFa),
                      style: TextButton.styleFrom(
                        foregroundColor: AppTokens.negative,
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      ),
                      icon: const Icon(Icons.delete_outline_rounded, size: 16),
                      label: Text(isFa ? 'پاک‌سازی' : 'Clear', style: const TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _isLoadingLogs
              ? const Center(child: CircularProgressIndicator())
              : visibleLogs.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.receipt_long_rounded,
                              size: 40,
                              color: theme.colorScheme.onSurface.withValues(alpha: 0.35),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              isFa
                                  ? 'هنوز رویدادی در این دسته ثبت نشده است.'
                                  : 'No local events recorded for this filter yet.',
                              style: TextStyle(
                                fontSize: 13,
                                color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    )
                  : Directionality(
                      textDirection: TextDirection.ltr,
                      child: ListView.separated(
                        padding: const EdgeInsets.all(14),
                        itemCount: visibleLogs.length,
                        separatorBuilder: (_, __) => const Divider(height: 10),
                        itemBuilder: (context, index) {
                          final line = visibleLogs[index];
                          final lower = line.toLowerCase();
                          final isErr = lower.contains('error') ||
                              lower.contains('fail') ||
                              lower.contains('exception');
                          return SelectableText(
                            line,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              height: 1.45,
                              color: isErr
                                  ? AppTokens.negative
                                  : theme.colorScheme.onSurface.withValues(alpha: 0.85),
                            ),
                          );
                        },
                      ),
                    ),
        ),
      ],
    );
  }

  Widget _buildLogFilterButton(ThemeData theme, _LogFilter filter, String label) {
    final selected = _logFilter == filter;
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
      selected: selected,
      onSelected: (_) => setState(() => _logFilter = filter),
      visualDensity: VisualDensity.compact,
    );
  }
}
