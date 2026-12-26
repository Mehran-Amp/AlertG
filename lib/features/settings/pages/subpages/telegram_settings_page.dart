import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import '../../../../core/config.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/services/server_alert_service.dart';
import '../../../../core/theme/tokens.dart';
import '../../../../core/utils/app_lifecycle_helper.dart';
import '../../../alert_engine/repositories/json_alert_rule_repository.dart';
import '../../../subscription/pages/subscription_plans_page.dart';
import '../../../subscription/services/subscription_policy.dart';
import '../../services/settings_service.dart';
import '../../widgets/settings_group_widgets.dart';
import 'account_page.dart';

/// Re-implemented Telegram Bot Alert settings sub-page for `@ANIPriceAlert_bot`.
///
/// Works seamlessly for all users (without requiring Google Sign-In), featuring:
/// - Official bot header card for `@ANIPriceAlert_bot` with one-tap deep-link launch & copy handle
/// - Interactive 3-step setup guide
/// - Direct inline Chat ID input with clipboard paste, validation, and cloud sync
/// - Connected Chat ID card, test message verification, alert toggles, and disconnect control
class TelegramSettingsPage extends StatefulWidget {
  const TelegramSettingsPage({
    super.key,
    this.subscriptionEnforceOverride,
  });

  final bool? subscriptionEnforceOverride;

  static const String botUsername = AppConfig.telegramBotUsername;
  static const String botDomain = AppConfig.telegramBotDomain;
  static const String botWebUrl = AppConfig.telegramBotUrl;

  @override
  State<TelegramSettingsPage> createState() => _TelegramSettingsPageState();
}

class _TelegramSettingsPageState extends State<TelegramSettingsPage> {
  static const Color _telegramColor = Color(0xFF229ED9);
  static const Color _telegramDarkAccent = Color(0xFF0288D1);

  late final TextEditingController _chatIdController;
  String? _lastSyncedChatId;
  bool _isSaving = false;
  bool _isSendingTest = false;
  String? _inlineFeedbackMessage;
  bool? _inlineFeedbackSuccess;

  @override
  void initState() {
    super.initState();
    _chatIdController = TextEditingController();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final settings = context.read<SettingsService>().settings;
    final saved = settings.isTelegramConnected ? settings.telegramChatId : '';
    if (_lastSyncedChatId != saved) {
      _lastSyncedChatId = saved;
      if (_chatIdController.text.trim().isEmpty || _chatIdController.text.trim() == _lastSyncedChatId) {
        _chatIdController.text = saved ?? '';
      }
    }
  }

  @override
  void dispose() {
    _chatIdController.dispose();
    super.dispose();
  }

  bool _isInvalidBotSelfHandle(String value) {
    final lower = value.trim().toLowerCase();
    return lower == AppConfig.telegramBotUsername.toLowerCase() ||
        lower == AppConfig.telegramBotDomain.toLowerCase() ||
        lower.contains('t.me/${AppConfig.telegramBotDomain.toLowerCase()}');
  }

  Future<void> _openBot(BuildContext context, bool isFa) async {
    final opened = await AppLifecycleHelper.openTelegramBot(
      bot: TelegramSettingsPage.botDomain,
    );
    if (!opened && context.mounted) {
      await Clipboard.setData(
        const ClipboardData(text: TelegramSettingsPage.botUsername),
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isFa
                  ? 'آدرس ربات ${TelegramSettingsPage.botUsername} در کلیپ‌بورد کپی شد. آن را در تلگرام جستجو کنید.'
                  : 'Bot address ${TelegramSettingsPage.botUsername} copied to clipboard.',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _copyBotHandle(BuildContext context, bool isFa) async {
    await Clipboard.setData(
      const ClipboardData(text: TelegramSettingsPage.botUsername),
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isFa
              ? 'آدرس ربات ${TelegramSettingsPage.botUsername} کپی شد.'
              : '${TelegramSettingsPage.botUsername} copied to clipboard.',
        ),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text != null && text.isNotEmpty && mounted) {
      setState(() {
        _chatIdController.text = text;
        _inlineFeedbackMessage = null;
      });
    }
  }

  Future<void> _saveAndConnect(
    BuildContext context,
    SettingsService settingsService,
    String lang,
    bool isFa,
  ) async {
    final entered = _chatIdController.text.trim();
    if (entered.isEmpty) {
      final msg = isFa
          ? 'لطفاً شناسه تلگرام (Chat ID عددی) خود را وارد کنید.'
          : 'Please enter your numeric Telegram Chat ID.';
      setState(() {
        _inlineFeedbackMessage = msg;
        _inlineFeedbackSuccess = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: AppTokens.negative,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (_isInvalidBotSelfHandle(entered)) {
      final msg = isFa
          ? 'شناسهٔ خود ربات (${TelegramSettingsPage.botUsername}) را وارد نکنید؛ ابتدا وارد ربات شوید، /start بزنید و شناسهٔ عددی اکانت خودتان را وارد کنید.'
          : 'Do not enter the bot handle (${TelegramSettingsPage.botUsername}). Send /start to the bot and enter your own numeric Chat ID.';
      setState(() {
        _inlineFeedbackMessage = msg;
        _inlineFeedbackSuccess = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: AppTokens.negative,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() {
      _isSaving = true;
      _inlineFeedbackMessage = null;
    });

    try {
      await settingsService.setTelegramChatId(entered);
      _lastSyncedChatId = entered;

      final email = settingsService.settings.userEmail;
      final auth = AccountPage.resolveAuthService(context);
      final acctId = auth.isSignedIn ? auth.acctId?.trim() : null;
      final targetUid =
          (acctId != null && acctId.isNotEmpty) ? acctId : 'user_default';

      try {
        final dir = await getApplicationDocumentsDirectory();
        final lastTgFile = File('${dir.path}/last_telegram_chat.txt');
        await lastTgFile.writeAsString(entered);

        if (email != null && email.trim().isNotEmpty) {
          final profFile =
              File('${dir.path}/account_profile_${email.trim().toLowerCase()}.json');
          await profFile.writeAsString(jsonEncode({
            'email': email,
            'telegram_chat_id': entered,
            'is_connected': true,
            'last_updated': DateTime.now().toIso8601String(),
          }));
        }
      } catch (_) {}

      await ServerAlertService.saveUserTelegramStatus(
        userId: targetUid,
        chatId: entered,
        isConnected: true,
        language: lang,
      );

      if (context.mounted) {
        try {
          final repo = context.read<JsonAlertRuleRepository>();
          if (repo.allRules.isNotEmpty) {
            ServerAlertService.syncAllRulesToServer(repo.allRules, userId: targetUid);
          }
        } catch (_) {}

        ServerAlertService.syncWithServer(context);
      }

      if (mounted) {
        final successMsg = isFa
            ? 'شناسه تلگرام ($entered) با موفقیت به ربات ${TelegramSettingsPage.botUsername} متصل شد.'
            : 'Chat ID ($entered) saved and connected to ${TelegramSettingsPage.botUsername}.';
        setState(() {
          _isSaving = false;
          _inlineFeedbackMessage = successMsg;
          _inlineFeedbackSuccess = true;
        });
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(successMsg),
              backgroundColor: AppTokens.positive,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSaving = false;
          _inlineFeedbackMessage = isFa
              ? 'خطا در ذخیره تنظیمات تلگرام: $e'
              : 'Failed to save Telegram settings: $e';
          _inlineFeedbackSuccess = false;
        });
      }
    }
  }

  Future<void> _sendTestMessage(
    BuildContext context,
    String targetChatId,
    bool isFa,
    String lang,
  ) async {
    if (_isSendingTest) return;
    setState(() {
      _isSendingTest = true;
      _inlineFeedbackMessage = null;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isFa
              ? 'در حال ارسال پیام تست از طریق ${TelegramSettingsPage.botUsername}...'
              : 'Sending test alert via ${TelegramSettingsPage.botUsername}...',
        ),
        duration: const Duration(seconds: 1),
        behavior: SnackBarBehavior.floating,
      ),
    );

    final res = await ServerAlertService.sendTelegramTestAlert(
      targetChatId,
      language: lang,
    );
    if (!mounted) return;

    final ok = res['success'] == true;
    final msg = ok
        ? (isFa
            ? 'پیام تست با موفقیت به تلگرام ($targetChatId) ارسال شد.'
            : 'Test alert sent to Telegram ($targetChatId).')
        : (res['error']?.toString() ??
            (isFa ? 'خطا در ارسال پیام تست به تلگرام' : 'Failed to send test alert'));

    setState(() {
      _isSendingTest = false;
      _inlineFeedbackMessage = msg;
      _inlineFeedbackSuccess = ok;
    });

    if (context.mounted) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: ok ? AppTokens.positive : AppTokens.negative,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _disconnectTelegram(
    BuildContext context,
    SettingsService settingsService,
    bool isFa,
  ) async {
    await settingsService.setTelegramChatId(null);
    _lastSyncedChatId = '';
    setState(() {
      _chatIdController.clear();
      _inlineFeedbackMessage = isFa
          ? 'اتصال تلگرام قطع شد و دیگر هشداری به ربات ارسال نمی‌شود.'
          : 'Telegram disconnected. No alerts will be forwarded to the bot.';
      _inlineFeedbackSuccess = null;
    });

    try {
      final dir = await getApplicationDocumentsDirectory();
      final lastTgFile = File('${dir.path}/last_telegram_chat.txt');
      if (await lastTgFile.exists()) {
        await lastTgFile.delete();
      }
      final email = settingsService.settings.userEmail;
      if (email != null && email.trim().isNotEmpty) {
        final profFile =
            File('${dir.path}/account_profile_${email.trim().toLowerCase()}.json');
        await profFile.writeAsString(jsonEncode({
          'email': email,
          'telegram_chat_id': null,
          'is_connected': false,
          'last_updated': DateTime.now().toIso8601String(),
        }));
      }
    } catch (_) {}

    if (context.mounted) {
      ServerAlertService.syncWithServer(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isFa
                ? 'اتصال تلگرام قطع شد و دیگر آلارمی به ربات ارسال نمی‌شود.'
                : 'Telegram disconnected. No alerts will be sent.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Widget _buildStepItem({
    required String stepNum,
    required String title,
    required String subtitle,
    required ThemeData theme,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _telegramDarkAccent.withValues(alpha: 0.16),
            shape: BoxShape.circle,
          ),
          child: Text(
            stepNum,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: _telegramDarkAccent,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 11.5,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.72),
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final settingsService = context.watch<SettingsService>();
    final settings = settingsService.settings;
    final lang = settings.language;
    final isFa = lang == 'fa' || lang == 'ar' || lang == 'ckb';
    final theme = Theme.of(context);

    final isConnected = settings.isTelegramConnected;
    final activeChatId = settings.telegramChatId?.trim() ?? '';
    final authState = AccountPage.resolveAuthService(context).state.value;
    final telegramDecision = SubscriptionPolicy.checkTelegram(
      tier: settings.effectiveSubscriptionTier,
      authState: authState,
      enforceOverride: widget.subscriptionEnforceOverride,
    );
    final telegramAllowed = telegramDecision.allowed;

    return SettingsSubPageScaffold(
      title: AppStrings.get('telegram_page_title', lang),
      lang: lang,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 32),
        children: [
          // 1. Official Bot Identity & Connection Status Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isConnected
                    ? AppTokens.positive.withValues(alpha: 0.55)
                    : _telegramColor.withValues(alpha: 0.45),
                width: 1.25,
              ),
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
                        color: _telegramColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.send_rounded,
                        color: _telegramColor,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AppStrings.get('telegram_page_title', lang),
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            AppStrings.get('telegram_connect_desc', lang),
                            style: TextStyle(
                              fontSize: 11.5,
                              color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    SettingsStatusChip(
                      label: isConnected
                          ? AppStrings.get('status_connected', lang)
                          : AppStrings.get('status_disconnected', lang),
                      color: isConnected
                          ? AppTokens.positive
                          : theme.colorScheme.onSurface.withValues(alpha: 0.55),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Official Bot Handle Bar (@ANIPriceAlert_bot)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: _telegramColor.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _telegramColor.withValues(alpha: 0.25)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.smart_toy_rounded, color: _telegramColor, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isFa ? 'آدرس رسمی ربات تلگرام' : 'Official Telegram Bot',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                              ),
                            ),
                            const SizedBox(height: 1),
                            const Text(
                              TelegramSettingsPage.botUsername,
                              key: Key('telegram_bot_username_text'),
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                fontFamily: 'monospace',
                                color: _telegramDarkAccent,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        key: const Key('telegram_copy_bot_button'),
                        onPressed: () => _copyBotHandle(context, isFa),
                        icon: const Icon(Icons.copy_rounded, size: 17),
                        color: _telegramDarkAccent,
                        tooltip: isFa ? 'کپی آدرس ربات' : 'Copy bot username',
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Direct Open Bot Button
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const Key('telegram_open_bot_button'),
                    onPressed: () => _openBot(context, isFa),
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${AppStrings.get('telegram_open_bot_btn', lang)} (${TelegramSettingsPage.botUsername})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.8, fontWeight: FontWeight.w700),
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _telegramDarkAccent,
                      side: const BorderSide(color: _telegramDarkAccent, width: 1.3),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          if (!telegramAllowed) ...[
            Container(
              key: const Key('telegram_subscription_gate_card'),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: theme.colorScheme.secondaryContainer.withValues(alpha: 0.42),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: theme.colorScheme.primary.withValues(alpha: 0.32),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.lock_outline_rounded,
                        size: 18,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          AppStrings.get('sub_feat_telegram', lang),
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    isFa
                        ? 'ارسال هشدارهای قیمتی از طریق ربات تلگرام مخصوص اشتراک پلاس و بالاتر است. ورود به حساب کاربری با تلگرام همچنان برای همه کاربران رایگان است.'
                        : 'Telegram bot alert notifications require Plus or higher. Signing in with Telegram remains available on all plans.',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.78),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: FilledButton.tonalIcon(
                      key: const Key('telegram_upgrade_plus_button'),
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const SubscriptionPlansPage(),
                          ),
                        );
                      },
                      icon: const Icon(Icons.workspace_premium_rounded, size: 17),
                      label: Text(AppStrings.get('sub_plan_cta_upgrade', lang)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          // 2. Direct Inline Chat ID Configuration & Connection Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: theme.dividerColor.withValues(alpha: 0.85)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      isConnected ? Icons.verified_user_rounded : Icons.link_rounded,
                      size: 18,
                      color: isConnected ? AppTokens.positive : _telegramColor,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        isFa
                            ? 'تنظیم و اتصال شناسه چت (Chat ID)'
                            : 'Chat ID Configuration & Link',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                if (isConnected) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: AppTokens.positive.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTokens.positive.withValues(alpha: 0.28)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.check_circle_rounded, size: 18, color: AppTokens.positive),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isFa ? 'شناسه چت متصل‌شده' : 'Active Connected Chat ID',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                                ),
                              ),
                              Text(
                                activeChatId,
                                key: const Key('telegram_active_chat_id_text'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.copy_rounded, size: 16),
                          tooltip: isFa ? 'کپی شناسه' : 'Copy Chat ID',
                          visualDensity: VisualDensity.compact,
                          onPressed: () async {
                            await Clipboard.setData(ClipboardData(text: activeChatId));
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    isFa ? 'شناسه چت کپی شد.' : 'Chat ID copied.',
                                  ),
                                  duration: const Duration(seconds: 1),
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],

                Text(
                  isFa
                      ? 'شناسه عددی تلگرام شما (Chat ID):'
                      : 'Your Telegram Chat ID (Numeric ID or @username):',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.8),
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  key: const Key('telegram_chat_id_input'),
                  controller: _chatIdController,
                  enabled: telegramAllowed,
                  keyboardType: TextInputType.text,
                  textInputAction: TextInputAction.done,
                  onSubmitted: telegramAllowed
                      ? (_) => _saveAndConnect(context, settingsService, lang, isFa)
                      : null,
                  style: const TextStyle(
                    fontSize: 14,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w700,
                  ),
                  decoration: InputDecoration(
                    hintText: AppStrings.get('telegram_chat_id_hint', lang),
                    hintStyle: TextStyle(
                      fontSize: 12,
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.38),
                      fontFamily: 'sans-serif',
                    ),
                    prefixIcon: const Icon(Icons.badge_rounded, color: _telegramColor, size: 20),
                    suffixIcon: IconButton(
                      key: const Key('telegram_paste_chat_id_button'),
                      icon: const Icon(Icons.content_paste_rounded, size: 18),
                      tooltip: isFa ? 'جای‌گذاری از کلیپ‌بورد' : 'Paste from clipboard',
                      onPressed: _pasteFromClipboard,
                    ),
                    filled: true,
                    fillColor: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.32),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: theme.dividerColor),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: _telegramDarkAccent, width: 1.8),
                    ),
                  ),
                ),

                if (_inlineFeedbackMessage != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    decoration: BoxDecoration(
                      color: (_inlineFeedbackSuccess == true
                              ? AppTokens.positive
                              : (_inlineFeedbackSuccess == false
                                  ? AppTokens.negative
                                  : _telegramColor))
                          .withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _inlineFeedbackSuccess == true
                              ? Icons.check_circle_outline_rounded
                              : (_inlineFeedbackSuccess == false
                                  ? Icons.error_outline_rounded
                                  : Icons.info_outline_rounded),
                          size: 16,
                          color: _inlineFeedbackSuccess == true
                              ? AppTokens.positive
                              : (_inlineFeedbackSuccess == false
                                  ? AppTokens.negative
                                  : _telegramColor),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _inlineFeedbackMessage!,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: theme.colorScheme.onSurface.withValues(alpha: 0.88),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    key: const Key('telegram_save_connect_button'),
                    onPressed: (!telegramAllowed || _isSaving)
                        ? null
                        : () => _saveAndConnect(context, settingsService, lang, isFa),
                    icon: _isSaving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.check_circle_rounded, size: 18),
                    label: Text(
                      AppStrings.get('telegram_save_btn', lang),
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _telegramColor,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),

                if (isConnected) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const Key('telegram_disconnect_button'),
                          onPressed: () =>
                              _disconnectTelegram(context, settingsService, isFa),
                          icon: const Icon(Icons.link_off_rounded, size: 15),
                          label: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              AppStrings.get('telegram_disconnect_btn', lang),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppTokens.negative,
                            side: BorderSide(color: AppTokens.negative.withValues(alpha: 0.5)),
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton.icon(
                          key: const Key('telegram_test_alert_button'),
                          onPressed: (!telegramAllowed || _isSendingTest)
                              ? null
                              : () => _sendTestMessage(context, activeChatId, isFa, lang),
                          icon: _isSendingTest
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.send_rounded, size: 15),
                          label: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              isFa ? 'تست ربات تلگرام' : AppStrings.get('telegram_test_btn', lang),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _telegramDarkAccent,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),

          // 3. Telegram Delivery Preferences (when connected and entitled)
          if (isConnected && telegramAllowed) ...[
            const SizedBox(height: 16),
            SettingsCardGroup(
              children: [
                SettingsSwitchRow(
                  switchKey: const Key('telegram_alerts_enabled_switch'),
                  icon: Icons.notifications_active_rounded,
                  iconColor: _telegramColor,
                  title: AppStrings.get('settings_row_telegram_title', lang),
                  subtitle: isFa
                      ? 'ارسال آنی هشدارهای قیمتی فعال به ${TelegramSettingsPage.botUsername}'
                      : 'Forward triggered price alerts to ${TelegramSettingsPage.botUsername}',
                  value: settings.telegramAlertsEnabled,
                  onChanged: (val) => settingsService.toggleTelegramAlerts(val),
                ),
                SettingsSwitchRow(
                  switchKey: const Key('telegram_events_enabled_switch'),
                  icon: Icons.local_fire_department_rounded,
                  iconColor: const Color(0xFF6366F1),
                  title: AppStrings.get('radar_telegram_title', lang),
                  subtitle: AppStrings.get('radar_telegram_desc', lang),
                  value: settings.eventsTelegramEnabled,
                  onChanged: (val) async {
                    await settingsService.updateSettings(
                      settings.copyWith(eventsTelegramEnabled: val),
                    );
                    final auth = AccountPage.resolveAuthService(context);
                    final acctId = auth.isSignedIn ? auth.acctId?.trim() : null;
                    final targetUid = (acctId != null && acctId.isNotEmpty)
                        ? acctId
                        : 'user_default';
                    ServerAlertService.saveUserTelegramStatus(
                      userId: targetUid,
                      chatId: settings.telegramChatId,
                      isConnected: settings.telegramAlertsEnabled,
                      language: settings.language,
                      eventsTelegramEnabled: val,
                    );
                  },
                ),
              ],
            ),
          ],

          const SizedBox(height: 16),

          // 4. Step-by-Step Setup Guide Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _telegramColor.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _telegramColor.withValues(alpha: 0.24)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.help_outline_rounded, size: 17, color: _telegramDarkAccent),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        isFa
                            ? 'راهنمای ۳ مرحله‌ای اتصال به ${TelegramSettingsPage.botUsername}'
                            : '3-Step Setup Guide (${TelegramSettingsPage.botUsername})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: _telegramDarkAccent,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _buildStepItem(
                  stepNum: isFa ? '۱' : '1',
                  title: isFa
                      ? 'ورود به ربات ${TelegramSettingsPage.botUsername}'
                      : 'Open ${TelegramSettingsPage.botUsername} in Telegram',
                  subtitle: isFa
                      ? 'روی دکمهٔ «باز کردن ربات تلگرام» در بالای صفحه بزنید و در تلگرام دکمهٔ Start (یا دستور /start) را ارسال کنید.'
                      : 'Tap "Open Telegram Bot" above and press Start (or send /start) in Telegram.',
                  theme: theme,
                ),
                const SizedBox(height: 10),
                _buildStepItem(
                  stepNum: isFa ? '۲' : '2',
                  title: isFa
                      ? 'دریافت شناسه عددی (Chat ID)'
                      : 'Copy Your Numeric Chat ID',
                  subtitle: isFa
                      ? 'ربات ${TelegramSettingsPage.botUsername} شناسهٔ عددی اختصاصی اکانت شما را نمایش می‌دهد؛ آن عدد را کپی کنید.'
                      : '${TelegramSettingsPage.botUsername} will reply with your unique numeric Chat ID; copy that number.',
                  theme: theme,
                ),
                const SizedBox(height: 10),
                _buildStepItem(
                  stepNum: isFa ? '۳' : '3',
                  title: isFa
                      ? 'ثبت شناسه و تست ارتباط'
                      : 'Save Chat ID & Send Test Alert',
                  subtitle: isFa
                      ? 'شناسه را در کادر بالا جای‌گذاری کرده، دکمهٔ «ذخیره و اتصال» را بزنید و سپس با «ارسال پیام تستی» از دریافت هشدار مطمئن شوید.'
                      : 'Paste your Chat ID above, tap "Save & Connect", and verify delivery with "Send Test Message".',
                  theme: theme,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
