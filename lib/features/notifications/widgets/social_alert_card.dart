import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../../../core/config.dart';
import '../../../core/localization/app_strings.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/app_lifecycle_helper.dart';
import '../../../core/utils/crypto_icons.dart';
import '../../settings/models/app_settings.dart';
import '../../settings/services/settings_service.dart';
import '../background/persistent_notification_text.dart';
import '../models/notification_log.dart';
import '../utils/history_log_presenter.dart';

enum ShareCardRatio { square, story }

enum ShareCardTheme { dark, light, accent }

/// Cohesive, multi-market Visual Share Card aligned with the redesigned History & Watchlist cards.
/// Supports 1:1 Post (440x440) and 9:16 Story (360x640), Dark/Light/Gradient themes,
/// Persian (RTL + Jalali + Rial/Toman) & English (LTR) layouts, and zero-overflow virtual scaling.
class SocialAlertCard extends StatelessWidget {
  final NotificationLog log;
  final GlobalKey? repaintKey;
  final ShareCardRatio ratio;
  final ShareCardTheme cardTheme;
  final String cardLang;
  final bool showNote;
  final bool showReference;
  final String calendarPref;
  final int hijriOffsetDays;

  const SocialAlertCard({
    super.key,
    required this.log,
    this.repaintKey,
    this.ratio = ShareCardRatio.square,
    this.cardTheme = ShareCardTheme.dark,
    this.cardLang = 'fa',
    this.showNote = true,
    this.showReference = true,
    this.calendarPref = PersistentNotificationText.prefAuto,
    this.hijriOffsetDays = 0,
  });

  @override
  Widget build(BuildContext context) {
    final vm = HistoryLogPresenter.present(log, lang: cardLang);
    final isFa = cardLang == 'fa';
    final isRtl = AppStrings.isRtl(cardLang);
    final isStory = ratio == ShareCardRatio.story;

    final Color primaryAccent = vm.isSuppressed
        ? AppTokens.warning
        : (vm.isUpward
            ? const Color(0xFF10B981)
            : (vm.isDownward ? const Color(0xFFF43F5E) : const Color(0xFF06B6D4)));

    final _CardPalette palette = _CardPalette.resolve(
      cardTheme: cardTheme,
      accent: primaryAccent,
    );

    final double canvasW = isStory ? 360 : 440;
    final double canvasH = isStory ? 640 : 440;

    final stamp = HistoryLogPresenter.formatShareTimestamp(
      log.timestamp,
      cardLang: cardLang,
      calendarPref: calendarPref,
      hijriOffsetDays: hijriOffsetDays,
    );

    final hasAnyReference = showReference &&
        (vm.formattedPreviousPrice != null ||
            vm.formattedTargetText != null ||
            (vm.formattedVolumeText != null &&
                vm.formattedVolumeText != vm.formattedTriggeredValue));

    final showNoteBox = showNote && vm.hasNote;

    final canvasWidget = Directionality(
      textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
      child: MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
        child: Container(
          width: canvasW,
          height: canvasH,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(isStory ? 26 : 24),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: palette.bgGradient,
            ),
            border: Border.all(
              color: primaryAccent.withValues(alpha: palette.isLight ? 0.42 : 0.55),
              width: 2.0,
            ),
            boxShadow: [
              BoxShadow(
                color: primaryAccent.withValues(alpha: palette.isLight ? 0.14 : 0.25),
                blurRadius: 28,
                spreadRadius: 1,
              ),
              BoxShadow(
                color: Colors.black.withValues(alpha: palette.isLight ? 0.12 : 0.55),
                blurRadius: 20,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Stack(
            children: [
              // Ambient corner glow
              Positioned(
                top: -55,
                right: isRtl ? null : -55,
                left: isRtl ? -55 : null,
                child: Container(
                  width: 190,
                  height: 190,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        primaryAccent.withValues(alpha: palette.isLight ? 0.15 : 0.24),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
              if (isStory)
                Positioned(
                  bottom: 60,
                  left: isRtl ? null : -65,
                  right: isRtl ? -65 : null,
                  child: Container(
                    width: 170,
                    height: 170,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          primaryAccent.withValues(alpha: palette.isLight ? 0.08 : 0.14),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),

              // Main Content Column
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: isStory ? 20 : 16,
                  vertical: isStory ? 22 : 14,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1. TOP BRAND BAR
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6.5),
                      decoration: BoxDecoration(
                        color: primaryAccent.withValues(alpha: palette.isLight ? 0.10 : 0.13),
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(
                          color: primaryAccent.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: AlignmentDirectional.centerStart,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(4),
                                    decoration: BoxDecoration(
                                      color: primaryAccent.withValues(alpha: 0.2),
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      Icons.radar_rounded,
                                      size: 14,
                                      color: primaryAccent,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    'ANI PriceAlert',
                                    style: TextStyle(
                                      color: palette.textPrimary,
                                      fontWeight: FontWeight.w900,
                                      fontSize: 13.5,
                                      letterSpacing: 0.2,
                                    ),
                                  ),
                                  if (!isStory) ...[
                                    const SizedBox(width: 5),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                      decoration: BoxDecoration(
                                        color: palette.chipBg,
                                        borderRadius: BorderRadius.circular(5),
                                      ),
                                      child: Text(
                                        isFa ? 'رادار قیمت' : 'PRICE RADAR',
                                        style: TextStyle(
                                          color: palette.textSecondary,
                                          fontSize: 8.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: primaryAccent,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 5,
                                  height: 5,
                                  decoration: const BoxDecoration(
                                    color: Colors.white,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  isFa ? 'هشدار لحظه‌ای' : 'LIVE ALERT',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 9,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    // 2. ASSET HEADER ROW
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        _buildShareAvatar(vm, primaryAccent, palette, size: isStory ? 44 : 38),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                vm.primarySymbol,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: isStory ? 20 : 18,
                                  color: palette.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Wrap(
                                spacing: 5,
                                runSpacing: 3,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: palette.surfaceColor,
                                      borderRadius: BorderRadius.circular(5),
                                      border: Border.all(color: palette.subtleBorder),
                                    ),
                                    child: Text(
                                      vm.exchangeLabel,
                                      style: TextStyle(
                                        color: primaryAccent,
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: primaryAccent.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                    child: Text(
                                      vm.conditionBadge,
                                      style: TextStyle(
                                        color: primaryAccent,
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  if (vm.secondaryName.isNotEmpty)
                                    Text(
                                      vm.secondaryName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        color: palette.textSecondary,
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        if (vm.formattedMovePercent != null && !isStory) ...[
                          const SizedBox(width: 6),
                          _buildMoveBadge(vm.formattedMovePercent!, primaryAccent),
                        ],
                      ],
                    ),

                    // 3. HERO TRIGGER PANEL
                    Container(
                      width: double.infinity,
                      padding: EdgeInsets.symmetric(
                        horizontal: isStory ? 16 : 13,
                        vertical: isStory ? 18 : 11,
                      ),
                      decoration: BoxDecoration(
                        color: palette.surfaceColor,
                        borderRadius: BorderRadius.circular(isStory ? 18 : 14),
                        border: Border.all(
                          color: primaryAccent.withValues(alpha: 0.36),
                          width: 1.3,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                vm.isSuppressed
                                    ? Icons.shield_outlined
                                    : (vm.isUpward
                                        ? Icons.trending_up_rounded
                                        : (vm.isDownward
                                            ? Icons.trending_down_rounded
                                            : Icons.bolt_rounded)),
                                size: isStory ? 17 : 15,
                                color: primaryAccent,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  vm.conditionHeadline,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: palette.textPrimary,
                                    fontSize: isStory ? 13 : 11.5,
                                    fontWeight: FontWeight.w800,
                                    height: 1.3,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: isStory ? 14 : 7),

                          // Triggered Price / Value
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: isRtl ? Alignment.centerRight : Alignment.centerLeft,
                                  child: Text(
                                    vm.formattedTriggeredValue,
                                    style: TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: isStory ? 34 : 26,
                                      fontWeight: FontWeight.w900,
                                      color: primaryAccent,
                                      letterSpacing: -0.4,
                                    ),
                                  ),
                                ),
                              ),
                              if (isStory && vm.formattedMovePercent != null) ...[
                                const SizedBox(width: 8),
                                _buildMoveBadge(vm.formattedMovePercent!, primaryAccent),
                              ],
                            ],
                          ),

                          if (hasAnyReference) ...[
                            SizedBox(height: isStory ? 14 : 8),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                              decoration: BoxDecoration(
                                color: palette.innerBoxBg,
                                borderRadius: BorderRadius.circular(9),
                                border: Border.all(color: palette.subtleBorder),
                              ),
                              child: Wrap(
                                spacing: 14,
                                runSpacing: 5,
                                children: [
                                  if (vm.formattedPreviousPrice != null)
                                    _buildRefPair(
                                      AppStrings.get('history_previous_price', cardLang),
                                      vm.formattedPreviousPrice!,
                                      palette,
                                    ),
                                  if (vm.formattedTargetText != null)
                                    _buildRefPair(
                                      AppStrings.get('history_target_label', cardLang),
                                      vm.formattedTargetText!,
                                      palette,
                                    ),
                                  if (vm.formattedVolumeText != null &&
                                      vm.formattedVolumeText != vm.formattedTriggeredValue)
                                    _buildRefPair(
                                      AppStrings.get('history_volume_label', cardLang),
                                      vm.formattedVolumeText!,
                                      palette,
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),

                    // 4. STRATEGY NOTE OR PROMO HIGHLIGHT
                    if (showNoteBox)
                      Container(
                        width: double.infinity,
                        padding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: isStory ? 11 : 7,
                        ),
                        decoration: BoxDecoration(
                          color: primaryAccent.withValues(alpha: palette.isLight ? 0.08 : 0.10),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: primaryAccent.withValues(alpha: 0.28),
                            width: 0.9,
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.format_quote_rounded,
                              size: 16,
                              color: primaryAccent,
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                vm.cleanedNote!,
                                maxLines: isStory ? 3 : 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: isStory ? 12 : 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: palette.textPrimary,
                                  height: 1.3,
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      Container(
                        width: double.infinity,
                        padding: EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: isStory ? 10 : 6,
                        ),
                        decoration: BoxDecoration(
                          color: palette.chipBg,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.bolt_rounded, size: 15, color: primaryAccent),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                isFa
                                    ? 'هشدار لحظه‌ای ارز دیجیتال، بورس ایران، طلا و بازارهای جهانی'
                                    : 'Instant multi-market alerts for crypto, stocks, bourse, gold & forex.',
                                maxLines: isStory ? 2 : 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: isStory ? 11 : 9.5,
                                  color: palette.textSecondary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                    // 5. FOOTER: STORE & TELEGRAM BOT BADGES + JALALI/UTC TIMESTAMP
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: palette.surfaceColor,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: palette.subtleBorder),
                      ),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  isFa
                                      ? 'دریافت هشدارها در موبایل و ربات تلگرام:'
                                      : 'Get Instant Alerts on Mobile & Telegram Bot:',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w700,
                                    color: palette.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Expanded(
                                child: _buildFooterPill(
                                  icon: Icons.play_arrow_rounded,
                                  iconColor: const Color(0xFF10B981),
                                  label: 'Google Play',
                                  palette: palette,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: _buildFooterPill(
                                  icon: Icons.apple_rounded,
                                  iconColor: palette.textPrimary,
                                  label: 'App Store',
                                  palette: palette,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4.5),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF0EA5E9).withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: const Color(0xFF0EA5E9).withValues(alpha: 0.35),
                                    ),
                                  ),
                                  child: const Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(Icons.send_rounded, size: 12, color: Color(0xFF0EA5E9)),
                                      SizedBox(width: 3),
                                      Flexible(
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(
                                            AppConfig.telegramBotUsername,
                                            maxLines: 1,
                                            style: TextStyle(
                                              fontSize: 9,
                                              fontWeight: FontWeight.w900,
                                              color: Color(0xFF0EA5E9),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  stamp,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 8.5,
                                    fontFamily: 'monospace',
                                    color: palette.textSecondary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 4.5,
                                    height: 4.5,
                                    decoration: BoxDecoration(
                                      color: primaryAccent,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    isFa ? 'پایش بدون تأخیر' : 'Zero Delay Engine',
                                    style: TextStyle(
                                      fontSize: 8.5,
                                      fontWeight: FontWeight.w800,
                                      color: primaryAccent,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (repaintKey != null) {
      return RepaintBoundary(
        key: repaintKey,
        child: canvasWidget,
      );
    }

    return AspectRatio(
      aspectRatio: canvasW / canvasH,
      child: FittedBox(
        fit: BoxFit.contain,
        alignment: Alignment.center,
        child: canvasWidget,
      ),
    );
  }

  Widget _buildShareAvatar(
    HistoryLogViewModel vm,
    Color accent,
    _CardPalette palette, {
    required double size,
  }) {
    final Widget inner;
    if (vm.isBourse) {
      final shortTicker = vm.primarySymbol.length > 4
          ? vm.primarySymbol.substring(0, 4)
          : vm.primarySymbol;
      inner = Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              accent.withValues(alpha: 0.25),
              accent.withValues(alpha: 0.08),
            ],
          ),
        ),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(4),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            shortTicker,
            style: TextStyle(
              color: palette.textPrimary,
              fontWeight: FontWeight.w900,
              fontSize: 13,
            ),
          ),
        ),
      );
    } else {
      inner = CryptoIcons.buildLogo(vm.logoLookupSymbol, size: size);
    }

    return Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: accent.withValues(alpha: 0.65),
          width: 1.8,
        ),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: palette.isLight ? 0.16 : 0.30),
            blurRadius: 10,
          ),
        ],
      ),
      child: inner,
    );
  }

  Widget _buildMoveBadge(String text, Color accent) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: accent.withValues(alpha: 0.45)),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: accent,
          fontSize: 12,
          fontWeight: FontWeight.w900,
          fontFamily: 'monospace',
        ),
      ),
    );
  }

  Widget _buildRefPair(String label, String value, _CardPalette palette) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label: ',
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: palette.textSecondary,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 10.5,
            fontFamily: 'monospace',
            fontWeight: FontWeight.w800,
            color: palette.textPrimary,
          ),
        ),
      ],
    );
  }

  Widget _buildFooterPill({
    required IconData icon,
    required Color iconColor,
    required String label,
    required _CardPalette palette,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4.5),
      decoration: BoxDecoration(
        color: palette.chipBg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: palette.subtleBorder),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 13.5, color: iconColor),
          const SizedBox(width: 3),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  color: palette.textPrimary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Backwards-compatible 1:1 wrapper kept so external references compile cleanly.
class SocialAlertCard1x1 extends StatelessWidget {
  final NotificationLog log;
  final GlobalKey? repaintKey;
  final String cardLang;

  const SocialAlertCard1x1({
    super.key,
    required this.log,
    this.repaintKey,
    this.cardLang = 'en',
  });

  @override
  Widget build(BuildContext context) {
    return SocialAlertCard(
      log: log,
      repaintKey: repaintKey,
      ratio: ShareCardRatio.square,
      cardTheme: ShareCardTheme.dark,
      cardLang: cardLang,
    );
  }
}

class _CardPalette {
  final bool isLight;
  final List<Color> bgGradient;
  final Color surfaceColor;
  final Color innerBoxBg;
  final Color chipBg;
  final Color subtleBorder;
  final Color textPrimary;
  final Color textSecondary;

  const _CardPalette({
    required this.isLight,
    required this.bgGradient,
    required this.surfaceColor,
    required this.innerBoxBg,
    required this.chipBg,
    required this.subtleBorder,
    required this.textPrimary,
    required this.textSecondary,
  });

  factory _CardPalette.resolve({
    required ShareCardTheme cardTheme,
    required Color accent,
  }) {
    switch (cardTheme) {
      case ShareCardTheme.light:
        return _CardPalette(
          isLight: true,
          bgGradient: const [
            Color(0xFFFFFFFF),
            Color(0xFFF8FAFC),
            Color(0xFFF1F5F9),
          ],
          surfaceColor: const Color(0xFFFFFFFF).withValues(alpha: 0.94),
          innerBoxBg: const Color(0xFFF1F5F9),
          chipBg: const Color(0xFFE2E8F0).withValues(alpha: 0.65),
          subtleBorder: const Color(0xFFCBD5E1),
          textPrimary: const Color(0xFF0F172A),
          textSecondary: const Color(0xFF475569),
        );
      case ShareCardTheme.accent:
        return _CardPalette(
          isLight: false,
          bgGradient: [
            Color.lerp(const Color(0xFF0B1324), accent, 0.28)!,
            Color.lerp(const Color(0xFF070C18), accent, 0.14)!,
            const Color(0xFF030712),
          ],
          surfaceColor: const Color(0xFF0F172A).withValues(alpha: 0.72),
          innerBoxBg: Colors.black.withValues(alpha: 0.24),
          chipBg: Colors.white.withValues(alpha: 0.08),
          subtleBorder: Colors.white.withValues(alpha: 0.14),
          textPrimary: Colors.white,
          textSecondary: Colors.white.withValues(alpha: 0.72),
        );
      case ShareCardTheme.dark:
        return _CardPalette(
          isLight: false,
          bgGradient: const [
            Color(0xFF0F172A),
            Color(0xFF0A0F1D),
            Color(0xFF030712),
          ],
          surfaceColor: const Color(0xFF1E293B).withValues(alpha: 0.62),
          innerBoxBg: const Color(0xFF0F172A).withValues(alpha: 0.68),
          chipBg: Colors.white.withValues(alpha: 0.07),
          subtleBorder: Colors.white.withValues(alpha: 0.12),
          textPrimary: Colors.white,
          textSecondary: Colors.white.withValues(alpha: 0.68),
        );
    }
  }
}

/// Opens the Visual Share Card Studio bottom sheet with 1:1 / 9:16 ratio selector,
/// Dark / Light / Gradient themes, FA / EN card language switch, privacy toggles,
/// HD PNG export, and Copy Caption action.
void showSocialShareSheet(BuildContext context, NotificationLog log) {
  SettingsService? settingsService;
  try {
    settingsService = Provider.of<SettingsService>(context, listen: false);
  } catch (_) {}
  final settings = settingsService?.settings ?? const AppSettings();
  final uiLang = settings.language;
  final initialCardLang = uiLang == 'fa' ? 'fa' : 'en';
  final isUiDark = Theme.of(context).brightness == Brightness.dark;

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Directionality(
      textDirection: AppStrings.isRtl(uiLang) ? TextDirection.rtl : TextDirection.ltr,
      child: _VisualShareStudioSheet(
        log: log,
        uiLang: uiLang,
        initialCardLang: initialCardLang,
        initialTheme: isUiDark ? ShareCardTheme.dark : ShareCardTheme.light,
        calendarPref: settings.notificationCalendar,
        hijriOffsetDays: settings.hijriOffsetDays,
      ),
    ),
  );
}

class _VisualShareStudioSheet extends StatefulWidget {
  final NotificationLog log;
  final String uiLang;
  final String initialCardLang;
  final ShareCardTheme initialTheme;
  final String calendarPref;
  final int hijriOffsetDays;

  const _VisualShareStudioSheet({
    required this.log,
    required this.uiLang,
    required this.initialCardLang,
    required this.initialTheme,
    required this.calendarPref,
    required this.hijriOffsetDays,
  });

  @override
  State<_VisualShareStudioSheet> createState() => _VisualShareStudioSheetState();
}

class _VisualShareStudioSheetState extends State<_VisualShareStudioSheet> {
  final GlobalKey _repaintKey = GlobalKey();
  late ShareCardRatio _ratio = ShareCardRatio.square;
  late ShareCardTheme _cardTheme = widget.initialTheme;
  late String _cardLang = widget.initialCardLang;
  bool _showNote = true;
  bool _showReference = true;
  bool _isExporting = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final uiLang = widget.uiLang;
    final vm = HistoryLogPresenter.present(widget.log, lang: _cardLang);
    final hasRef = vm.formattedPreviousPrice != null ||
        vm.formattedTargetText != null ||
        (vm.formattedVolumeText != null &&
            vm.formattedVolumeText != vm.formattedTriggeredValue);

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border.all(
          color: theme.dividerColor.withValues(alpha: 0.6),
        ),
      ),
      child: SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.90,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 10),

                // Header Row
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Icon(Icons.auto_awesome_rounded, color: theme.colorScheme.primary, size: 20),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              AppStrings.get('share_studio_title', uiLang),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: theme.colorScheme.onSurface,
                                fontSize: 15.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: Icon(
                        Icons.close_rounded,
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
                        size: 22,
                      ),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Live Preview Canvas (Fitted safely for 1:1 or 9:16)
                Container(
                  height: _ratio == ShareCardRatio.square ? 265 : 300,
                  width: double.infinity,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF060A14) : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: theme.dividerColor.withValues(alpha: 0.5)),
                  ),
                  child: AspectRatio(
                    aspectRatio: _ratio == ShareCardRatio.square ? 1.0 : (9.0 / 16.0),
                    child: FittedBox(
                      fit: BoxFit.contain,
                      child: SocialAlertCard(
                        log: widget.log,
                        repaintKey: _repaintKey,
                        ratio: _ratio,
                        cardTheme: _cardTheme,
                        cardLang: _cardLang,
                        showNote: _showNote,
                        showReference: _showReference,
                        calendarPref: widget.calendarPref,
                        hijriOffsetDays: widget.hijriOffsetDays,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // Ratio & Card Language Switch Row
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: SegmentedButton<ShareCardRatio>(
                        key: const Key('share_studio_ratio_segment'),
                        showSelectedIcon: false,
                        style: SegmentedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          textStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                        ),
                        segments: [
                          ButtonSegment(
                            value: ShareCardRatio.square,
                            label: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(AppStrings.get('share_ratio_square', uiLang)),
                            ),
                          ),
                          ButtonSegment(
                            value: ShareCardRatio.story,
                            label: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(AppStrings.get('share_ratio_story', uiLang)),
                            ),
                          ),
                        ],
                        selected: {_ratio},
                        onSelectionChanged: (sel) => setState(() => _ratio = sel.first),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: SegmentedButton<String>(
                        key: const Key('share_studio_lang_segment'),
                        showSelectedIcon: false,
                        style: SegmentedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          textStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                        ),
                        segments: const [
                          ButtonSegment(
                            value: 'fa',
                            label: FittedBox(fit: BoxFit.scaleDown, child: Text('فارسی')),
                          ),
                          ButtonSegment(
                            value: 'en',
                            label: FittedBox(fit: BoxFit.scaleDown, child: Text('EN')),
                          ),
                        ],
                        selected: {_cardLang},
                        onSelectionChanged: (sel) => setState(() => _cardLang = sel.first),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Theme & Privacy Controls
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: [
                    _buildThemeChip(ShareCardTheme.dark, AppStrings.get('share_theme_dark', uiLang), theme),
                    _buildThemeChip(ShareCardTheme.light, AppStrings.get('share_theme_light', uiLang), theme),
                    _buildThemeChip(ShareCardTheme.accent, AppStrings.get('share_theme_accent', uiLang), theme),
                    if (vm.hasNote)
                      FilterChip(
                        label: Text(AppStrings.get('share_toggle_note', uiLang)),
                        selected: _showNote,
                        onSelected: (v) => setState(() => _showNote = v),
                        visualDensity: VisualDensity.compact,
                        labelStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                      ),
                    if (hasRef)
                      FilterChip(
                        label: Text(AppStrings.get('share_toggle_ref', uiLang)),
                        selected: _showReference,
                        onSelected: (v) => setState(() => _showReference = v),
                        visualDensity: VisualDensity.compact,
                        labelStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                      ),
                  ],
                ),
                const SizedBox(height: 14),

                // Action Buttons: Share Image + Copy Caption
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: ElevatedButton.icon(
                        key: const Key('share_studio_export_btn'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: theme.colorScheme.primary,
                          foregroundColor: theme.colorScheme.onPrimary,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: _isExporting
                            ? SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: theme.colorScheme.onPrimary,
                                ),
                              )
                            : const Icon(Icons.share_rounded, size: 18),
                        label: Text(
                          AppStrings.get('share_image_btn', uiLang),
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                        ),
                        onPressed: _isExporting ? null : () => _shareRenderedImage(vm),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: OutlinedButton.icon(
                        key: const Key('share_studio_copy_caption_btn'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.copy_rounded, size: 17),
                        label: Text(
                          AppStrings.get('share_copy_caption_btn', uiLang),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                        ),
                        onPressed: () {
                          final caption = HistoryLogPresenter.buildShareCaption(
                            vm,
                            cardLang: _cardLang,
                            includeNote: _showNote,
                            includeReference: _showReference,
                            calendarPref: widget.calendarPref,
                            hijriOffsetDays: widget.hijriOffsetDays,
                          );
                          Clipboard.setData(ClipboardData(text: caption));
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(AppStrings.get('share_caption_copied', uiLang)),
                              behavior: SnackBarBehavior.floating,
                              duration: const Duration(seconds: 2),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildThemeChip(ShareCardTheme value, String label, ThemeData theme) {
    final selected = _cardTheme == value;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => setState(() => _cardTheme = value),
      visualDensity: VisualDensity.compact,
      selectedColor: theme.colorScheme.primary.withValues(alpha: 0.16),
      labelStyle: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
        color: selected ? theme.colorScheme.primary : theme.colorScheme.onSurface.withValues(alpha: 0.72),
      ),
    );
  }

  Future<void> _shareRenderedImage(HistoryLogViewModel vm) async {
    setState(() => _isExporting = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      final boundary =
          _repaintKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;
      final bytes = byteData.buffer.asUint8List();

      final dir = await getTemporaryDirectory();
      final ratioSuffix = _ratio == ShareCardRatio.story ? '9x16' : '1x1';
      final safeId = widget.log.uuid.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final file = File('${dir.path}/alert_${safeId}_$ratioSuffix.png');
      await file.writeAsBytes(bytes, flush: true);

      final shareText = HistoryLogPresenter.buildShareCaption(
        vm,
        cardLang: _cardLang,
        includeNote: _showNote,
        includeReference: _showReference,
        calendarPref: widget.calendarPref,
        hijriOffsetDays: widget.hijriOffsetDays,
      );

      final shared = await AppLifecycleHelper.shareAlertImage(file.path, shareText);
      if (!shared) {
        await Clipboard.setData(ClipboardData(text: shareText));
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(AppStrings.get('share_caption_copied', widget.uiLang)),
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 2),
            ),
          );
        }
      }

      if (mounted) {
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error sharing card: $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }
}
