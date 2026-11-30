import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/services/server_alert_service.dart';
import '../../../../core/theme/tokens.dart';
import '../../../../core/utils/app_lifecycle_helper.dart';
import '../../../alert_engine/repositories/json_alert_rule_repository.dart';
import '../../services/settings_service.dart';
import '../../widgets/settings_group_widgets.dart';

/// Dedicated sub-page for connecting, testing, editing, and disconnecting the Telegram VIP Bot.
class TelegramSettingsPage extends StatelessWidget {
  const TelegramSettingsPage({super.key});

  static const Color _telegramColor = Color(0xFF229ED9);

  Widget _buildStepItem({
    required String stepNum,
    required String text,
    required ThemeData theme,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 22,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0xFF0288D1).withValues(alpha: 0.18),
            shape: BoxShape.circle,
          ),
          child: Text(
            stepNum,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0288D1),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 11.5,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.85),
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }

  void _showTelegramConnectSheet(
    BuildContext context,
    SettingsService settingsService,
    String currentLang,
  ) {
    final theme = Theme.of(context);
    final isRtl = AppStrings.isRtl(currentLang);
    final isFa = currentLang == 'fa' || currentLang == 'ar' || currentLang == 'ckb';
    final currentChatId = settingsService.settings.telegramChatId;
    final textController = TextEditingController(
      text: currentChatId != null && currentChatId != '@aegkalair_bot' ? currentChatId : '',
    );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: theme.colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Directionality(
        textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
        child: Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 20,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF29B6F6).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.send_rounded, color: Color(0xFF29B6F6), size: 20),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        isFa ? 'اتصال به تلگرام و ثبت شناسه چت' : 'Connect Telegram & Set ID',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.close_rounded, color: theme.colorScheme.onSurface.withValues(alpha: 0.5)),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF29B6F6).withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFF29B6F6).withValues(alpha: 0.25)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isFa ? 'راهنمای ۳ مرحله‌ای فعال‌سازی:' : '3-Step Setup Guide:',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0288D1),
                        ),
                      ),
                      const SizedBox(height: 8),
                      _buildStepItem(
                        stepNum: isFa ? '۱' : '1',
                        text: isFa
                            ? 'روی دکمهٔ «باز کردن ربات تلگرام» بزنید و گزینه Start یا /start را ارسال کنید.'
                            : 'Tap "Open Telegram Bot" below and send /start in Telegram.',
                        theme: theme,
                      ),
                      const SizedBox(height: 6),
                      _buildStepItem(
                        stepNum: isFa ? '۲' : '2',
                        text: isFa
                            ? 'ربات بلافاصله شناسهٔ عددی اختصاصی (Chat ID) شما را می‌فرستد؛ آن را کپی کنید.'
                            : 'The bot replies with your unique numerical Chat ID; tap to copy it.',
                        theme: theme,
                      ),
                      const SizedBox(height: 6),
                      _buildStepItem(
                        stepNum: isFa ? '۳' : '3',
                        text: isFa
                            ? 'شناسه را در کادر زیر وارد کرده و «تأیید و اتصال» را بزنید.'
                            : 'Paste your Chat ID below and tap "Confirm & Connect".',
                        theme: theme,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => AppLifecycleHelper.openTelegramBot(),
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: Text(
                      isFa ? '۱. باز کردن ربات تلگرام (@aegkalair_bot)' : '1. Open Telegram Bot (@aegkalair_bot)',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF0288D1),
                      side: const BorderSide(color: Color(0xFF0288D1), width: 1.4),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  isFa ? 'شناسه تلگرام شما (Chat ID عددی یا نام کاربری):' : 'Your Telegram Chat ID (Number or @username):',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.8),
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: textController,
                  keyboardType: TextInputType.text,
                  style: const TextStyle(fontSize: 14, fontFamily: 'monospace', fontWeight: FontWeight.bold),
                  decoration: InputDecoration(
                    hintText: isFa ? 'مثلاً: 123456789 یا @username' : 'e.g. 123456789 or @username',
                    hintStyle: TextStyle(
                      fontSize: 12,
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.35),
                      fontFamily: 'sans-serif',
                    ),
                    prefixIcon: const Icon(Icons.badge_rounded, color: Color(0xFF29B6F6), size: 20),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.content_paste_rounded, size: 18),
                      tooltip: isFa ? 'جای‌گذاری از کلیپ‌بورد' : 'Paste from clipboard',
                      onPressed: () async {
                        final data = await Clipboard.getData(Clipboard.kTextPlain);
                        if (data?.text != null && data!.text!.trim().isNotEmpty) {
                          textController.text = data.text!.trim();
                        }
                      },
                    ),
                    filled: true,
                    fillColor: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: theme.dividerColor),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFF0288D1), width: 1.8),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      final entered = textController.text.trim();
                      if (entered.isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              isFa ? 'لطفاً شناسه تلگرام (Chat ID) خود را وارد کنید.' : 'Please enter your Telegram Chat ID.',
                            ),
                            backgroundColor: AppTokens.negative,
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                        return;
                      }

                      await settingsService.setTelegramChatId(entered);

                      final email = settingsService.settings.userEmail;
                      final targetUid = (email != null && email.trim().isNotEmpty) ? email.trim() : 'user_default';
                      try {
                        final dir = await getApplicationDocumentsDirectory();
                        final lastTgFile = File('${dir.path}/last_telegram_chat.txt');
                        await lastTgFile.writeAsString(entered);

                        if (email != null && email.trim().isNotEmpty) {
                          final profFile = File('${dir.path}/account_profile_${email.trim().toLowerCase()}.json');
                          await profFile.writeAsString(jsonEncode({
                            'email': email,
                            'telegram_chat_id': entered,
                            'is_connected': true,
                            'last_updated': DateTime.now().toIso8601String(),
                          }));
                        }
                      } catch (_) {}

                      ServerAlertService.saveUserTelegramStatus(
                        userId: targetUid,
                        chatId: entered,
                        isConnected: true,
                      );
                      if (context.mounted) {
                        try {
                          final repo = context.read<JsonAlertRuleRepository>();
                          if (repo.allRules.isNotEmpty) {
                            ServerAlertService.syncAllRulesToServer(repo.allRules, userId: targetUid);
                          }
                        } catch (_) {}

                        ServerAlertService.syncWithServer(context);
                        Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              isFa
                                  ? 'شناسه تلگرام ($entered) ثبت شد و اتصال برقرار گردید.'
                                  : 'Telegram ID ($entered) saved and connected.',
                            ),
                            backgroundColor: AppTokens.positive,
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.check_circle_rounded, size: 18),
                    label: Text(
                      isFa ? '۲. تأیید و اتصال به تلگرام' : '2. Confirm & Connect',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0288D1),
                      foregroundColor: Colors.white,
                      elevation: 1,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settingsService = context.watch<SettingsService>();
    final settings = settingsService.settings;
    final lang = settings.language;
    final isFa = lang == 'fa' || lang == 'ar' || lang == 'ckb';
    final theme = Theme.of(context);

    final isSignedIn = settings.isSignedInWithGoogle;
    final isConnected = isSignedIn && settings.isTelegramConnected;

    return SettingsSubPageScaffold(
      title: isFa ? 'ربات تلگرام (VIP)' : 'Telegram Bot Alerts',
      lang: lang,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isConnected
                    ? _telegramColor.withValues(alpha: 0.55)
                    : theme.dividerColor.withValues(alpha: 0.85),
                width: isConnected ? 1.3 : 1.0,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: (!isSignedIn ? AppTokens.warning : _telegramColor).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        !isSignedIn ? Icons.lock_outline_rounded : Icons.send_rounded,
                        color: !isSignedIn ? AppTokens.warning : _telegramColor,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isFa ? 'ارسال لحظه‌ای هشدار به تلگرام' : 'Instant Telegram Delivery',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.bold,
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isFa
                                ? 'دریافت تضمینی آلارم‌ها در چت یا کانال حتی در حالت خواب گوشی'
                                : 'Guaranteed instant alert delivery to your Telegram chat or channel',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    SettingsStatusChip(
                      label: isConnected
                          ? (isFa ? 'متصل' : 'Connected')
                          : (isFa ? 'غیرمتصل' : 'Offline'),
                      color: isConnected ? AppTokens.positive : theme.colorScheme.onSurface.withValues(alpha: 0.55),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                if (isConnected) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: AppTokens.positive.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTokens.positive.withValues(alpha: 0.25)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.badge_rounded, size: 16, color: theme.colorScheme.primary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isFa ? 'شناسه چت ثبت‌شده' : 'Registered Chat ID',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                                ),
                              ),
                              Text(
                                settings.telegramChatId ?? '@aegkalair_bot',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ],
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () => _showTelegramConnectSheet(context, settingsService, lang),
                          icon: const Icon(Icons.edit_rounded, size: 14),
                          label: Text(isFa ? 'ویرایش' : 'Edit', style: const TextStyle(fontSize: 11.5)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            await settingsService.setTelegramChatId(null);
                            try {
                              final dir = await getApplicationDocumentsDirectory();
                              final lastTgFile = File('${dir.path}/last_telegram_chat.txt');
                              if (await lastTgFile.exists()) {
                                await lastTgFile.delete();
                              }
                              final email = settingsService.settings.userEmail;
                              if (email != null && email.trim().isNotEmpty) {
                                final profFile = File('${dir.path}/account_profile_${email.trim().toLowerCase()}.json');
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
                          },
                          icon: const Icon(Icons.link_off_rounded, size: 16),
                          label: Text(
                            isFa ? 'قطع اتصال' : 'Disconnect',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppTokens.negative,
                            side: BorderSide(color: AppTokens.negative.withValues(alpha: 0.5)),
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () async {
                            final targetChat = settings.telegramChatId ?? '@aegkalair_bot';
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  isFa ? 'در حال ارسال پیام تست به تلگرام...' : 'Sending test alert to Telegram...',
                                ),
                                duration: const Duration(seconds: 1),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                            final res = await ServerAlertService.sendTelegramTestAlert(targetChat);
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).hideCurrentSnackBar();
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    res['success'] == true
                                        ? (isFa ? 'پیام تست با موفقیت به تلگرام ارسال شد.' : 'Test alert sent to Telegram.')
                                        : (res['error'] ?? (isFa ? 'خطا در ارسال پیام' : 'Failed to send test alert')),
                                  ),
                                  backgroundColor: res['success'] == true ? AppTokens.positive : AppTokens.negative,
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            }
                          },
                          icon: const Icon(Icons.notifications_active_rounded, size: 16),
                          label: Text(
                            isFa ? 'تست ارسال پیام' : 'Test Alert',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _telegramColor,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ] else ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: _telegramColor.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: _telegramColor.withValues(alpha: 0.22)),
                    ),
                    child: Text(
                      isFa
                          ? 'برای فعال‌سازی اعلان‌های ۲۴ ساعته در تلگرام، دکمه زیر را بزنید تا ربات باز شود و شناسه چت خود را ثبت کنید.'
                          : 'Tap below to open the setup sheet, start the bot, and save your Telegram Chat ID.',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.78),
                        height: 1.45,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () => _showTelegramConnectSheet(context, settingsService, lang),
                      icon: const Icon(Icons.send_rounded, size: 18),
                      label: Text(
                        isFa ? 'اتصال به ربات تلگرام' : 'Connect Telegram Bot',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _telegramColor,
                        foregroundColor: Colors.white,
                        elevation: 1,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 16),
          SettingsCardGroup(
            children: [
              SettingsNavRow(
                icon: Icons.open_in_new_rounded,
                iconColor: _telegramColor,
                title: isFa ? 'باز کردن ربات در تلگرام' : 'Open Bot in Telegram',
                subtitle: '@aegkalair_bot',
                onTap: () => AppLifecycleHelper.openTelegramBot(),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
