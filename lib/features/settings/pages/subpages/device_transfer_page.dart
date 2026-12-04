import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/services/server_alert_service.dart';
import '../../../../core/theme/tokens.dart';
import '../../../../core/utils/format_utils.dart';
import '../../../alert_engine/repositories/json_alert_rule_repository.dart';
import '../../services/settings_service.dart';
import '../../widgets/settings_group_widgets.dart';

/// Phase C3 (41): Move guest alerts to a new phone via a single-use 8-character transfer code.
class DeviceTransferPage extends StatefulWidget {
  const DeviceTransferPage({super.key});

  @override
  State<DeviceTransferPage> createState() => _DeviceTransferPageState();
}

class _DeviceTransferPageState extends State<DeviceTransferPage> {
  final TextEditingController _codeController = TextEditingController();

  bool _isCreating = false;
  String? _activeCode;
  int _remainingSeconds = 0;
  Timer? _countdownTimer;
  String? _createErrorKey;

  bool _isRedeeming = false;
  int? _redeemedCount;
  String? _redeemErrorKey;

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _codeController.dispose();
    super.dispose();
  }

  void _startCountdown(int seconds) {
    _countdownTimer?.cancel();
    _remainingSeconds = seconds;
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_remainingSeconds <= 1) {
        timer.cancel();
        setState(() {
          _remainingSeconds = 0;
        });
      } else {
        setState(() {
          _remainingSeconds -= 1;
        });
      }
    });
  }

  String _errorKeyFor(TransferErrorCode code) {
    switch (code) {
      case TransferErrorCode.invalidOrExpired:
        return 'transfer_err_invalid_or_expired';
      case TransferErrorCode.nothingToTransfer:
        return 'transfer_err_nothing_to_transfer';
      case TransferErrorCode.rateLimited:
        return 'transfer_err_rate_limited';
      case TransferErrorCode.offline:
        return 'transfer_err_offline';
      case TransferErrorCode.serverError:
      case TransferErrorCode.none:
        return 'transfer_err_server';
    }
  }

  Future<void> _handleCreateCode() async {
    if (_isCreating) return;
    setState(() {
      _isCreating = true;
      _createErrorKey = null;
    });

    final result = await ServerAlertService.createTransferCode();
    if (!mounted) return;

    if (result.ok && result.code != null && result.code!.isNotEmpty) {
      setState(() {
        _isCreating = false;
        _activeCode = result.code;
        _remainingSeconds = result.expiresInSeconds;
        _createErrorKey = null;
      });
      _startCountdown(result.expiresInSeconds);
    } else {
      _countdownTimer?.cancel();
      setState(() {
        _isCreating = false;
        _activeCode = null;
        _remainingSeconds = 0;
        _createErrorKey = _errorKeyFor(result.errorCode);
      });
    }
  }

  Future<void> _handleCopyCode(String lang) async {
    final code = _activeCode;
    if (code == null || code.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: ServerAlertService.formatTransferCode(code)));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppStrings.get('transfer_code_copied', lang)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _handleRedeemCode() async {
    if (_isRedeeming) return;
    final raw = _codeController.text;
    final normalized = ServerAlertService.normalizeTransferCode(raw);
    if (normalized.isEmpty) {
      setState(() {
        _redeemErrorKey = 'transfer_err_invalid_or_expired';
        _redeemedCount = null;
      });
      return;
    }

    setState(() {
      _isRedeeming = true;
      _redeemErrorKey = null;
      _redeemedCount = null;
    });

    final result = await ServerAlertService.redeemTransferCode(normalized);
    if (!mounted) return;

    if (!result.ok) {
      setState(() {
        _isRedeeming = false;
        _redeemErrorKey = _errorKeyFor(result.errorCode);
      });
      return;
    }

    // Call existing guest restore and reload repository so transferred alerts appear immediately.
    JsonAlertRuleRepository? repo;
    try {
      repo = context.read<JsonAlertRuleRepository>();
    } catch (_) {}

    final restoredCount = await ServerAlertService.restoreUserAlertsFromCloud(
      repository: repo,
      userEmail: 'user_default',
    );
    if (repo != null && restoredCount == 0) {
      await repo.load();
    }

    if (!mounted) return;
    setState(() {
      _isRedeeming = false;
      _redeemErrorKey = null;
      _redeemedCount = result.movedCount > 0 ? result.movedCount : restoredCount;
      _codeController.clear();
    });
  }

  String _formatCountdown(int totalSeconds, String lang, bool usePersianDigits) {
    final mins = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final secs = (totalSeconds % 60).toString().padLeft(2, '0');
    return FormatUtils.localizeNumericDisplay(
      '$mins:$secs',
      lang: lang,
      persianDigits: usePersianDigits,
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>().settings;
    final lang = settings.language;
    final usePersianDigits = settings.usePersianPriceDigits;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Text(AppStrings.get('transfer_device_title', lang)),
        centerTitle: true,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          // Section 1: Create Code (Old Phone)
          SettingsSectionTitle(
            title: AppStrings.get('transfer_create_section_title', lang),
          ),
          SettingsCardGroup(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      AppStrings.get('transfer_create_section_desc', lang),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurface.withValues(alpha: 0.78),
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      key: const Key('transfer_create_code_btn'),
                      onPressed: _isCreating ? null : _handleCreateCode,
                      icon: _isCreating
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.qr_code_2_rounded),
                      label: Text(AppStrings.get('transfer_create_btn', lang)),
                    ),
                    if (_activeCode != null) ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
                        decoration: BoxDecoration(
                          color: isDark
                              ? colorScheme.primary.withValues(alpha: 0.12)
                              : colorScheme.primary.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: colorScheme.primary.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Column(
                          children: [
                            Directionality(
                              textDirection: TextDirection.ltr,
                              child: SelectableText(
                                ServerAlertService.formatTransferCode(_activeCode!),
                                key: const Key('transfer_code_display'),
                                textAlign: TextAlign.center,
                                style: theme.textTheme.headlineMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 3.0,
                                  fontFamily: 'monospace',
                                  color: colorScheme.primary,
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              _remainingSeconds > 0
                                  ? AppStrings.get('transfer_code_expires_in', lang).replaceAll(
                                      '{time}',
                                      _formatCountdown(_remainingSeconds, lang, usePersianDigits),
                                    )
                                  : AppStrings.get('transfer_code_expired', lang),
                              key: const Key('transfer_code_countdown'),
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: _remainingSeconds > 0
                                    ? colorScheme.onSurface.withValues(alpha: 0.75)
                                    : AppTokens.negative,
                              ),
                            ),
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              key: const Key('transfer_copy_code_btn'),
                              onPressed: () => _handleCopyCode(lang),
                              icon: const Icon(Icons.copy_rounded, size: 18),
                              label: Text(AppStrings.get('transfer_copy_code_btn', lang)),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (_createErrorKey != null) ...[
                      const SizedBox(height: 12),
                      _FeedbackBanner(
                        key: const Key('transfer_create_error'),
                        message: AppStrings.get(_createErrorKey!, lang),
                        isError: true,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),

          // Section 2: Receive with Code (New Phone)
          SettingsSectionTitle(
            title: AppStrings.get('transfer_redeem_section_title', lang),
          ),
          SettingsCardGroup(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      AppStrings.get('transfer_redeem_section_desc', lang),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurface.withValues(alpha: 0.78),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: TextField(
                        key: const Key('transfer_redeem_input'),
                        controller: _codeController,
                        textCapitalization: TextCapitalization.characters,
                        autocorrect: false,
                        enableSuggestions: false,
                        inputFormatters: const [_UpperCaseTextFormatter()],
                        style: theme.textTheme.titleMedium?.copyWith(
                          letterSpacing: 2.0,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w700,
                        ),
                        decoration: InputDecoration(
                          labelText: AppStrings.get('transfer_redeem_input_label', lang),
                          hintText: 'ABCD-2345',
                          border: const OutlineInputBorder(),
                          prefixIcon: const Icon(Icons.vpn_key_rounded),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    FilledButton.tonalIcon(
                      key: const Key('transfer_redeem_btn'),
                      onPressed: _isRedeeming ? null : _handleRedeemCode,
                      icon: _isRedeeming
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.download_done_rounded),
                      label: Text(AppStrings.get('transfer_redeem_btn', lang)),
                    ),
                    if (_redeemedCount != null) ...[
                      const SizedBox(height: 12),
                      _FeedbackBanner(
                        key: const Key('transfer_redeem_success'),
                        message: AppStrings.get('transfer_redeem_success_msg', lang).replaceAll(
                          '{count}',
                          FormatUtils.localizeNumericDisplay(
                            '$_redeemedCount',
                            lang: lang,
                            persianDigits: usePersianDigits,
                          ),
                        ),
                        isError: false,
                      ),
                    ],
                    if (_redeemErrorKey != null) ...[
                      const SizedBox(height: 12),
                      _FeedbackBanner(
                        key: const Key('transfer_redeem_error'),
                        message: AppStrings.get(_redeemErrorKey!, lang),
                        isError: true,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _UpperCaseTextFormatter extends TextInputFormatter {
  const _UpperCaseTextFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    return newValue.copyWith(text: newValue.text.toUpperCase());
  }
}

class _FeedbackBanner extends StatelessWidget {
  final String message;
  final bool isError;

  const _FeedbackBanner({
    super.key,
    required this.message,
    required this.isError,
  });

  @override
  Widget build(BuildContext context) {
    final accent = isError ? AppTokens.negative : AppTokens.positive;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(
            isError ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded,
            color: accent,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: accent,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
