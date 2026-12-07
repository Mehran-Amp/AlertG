import 'package:flutter/material.dart';

import '../../../core/localization/app_strings.dart';
import '../../../core/theme/tokens.dart';
import '../models/alert_rule.dart';
import 'alert_last_checked_helper.dart';

/// Trust status states for an alert card (Phase 29d / Phase 31c).
enum AlertCardStatus {
  attention,
  paused,
  stale,
  closed,
  live,
  unknown,
}

/// Threshold after which an active alert during an open market is considered stale.
const Duration kAlertStaleThreshold = Duration(minutes: 10);

/// Pure state derivation for an alert card status dot.
///
/// Effective market open state is `marketOpen ?? rule.serverMarketOpen`.
///
/// Precedence (Phase 31c):
/// 1. [AlertCardStatus.attention] when `rule.serverNeedsAttention == true`.
/// 2. [AlertCardStatus.paused] when `!rule.isActive`.
/// 3. [AlertCardStatus.closed] when `effectiveMarketOpen == false`.
/// 4. [AlertCardStatus.stale] when `effectiveMarketOpen == true`, `serverLastCheckedAt != null`,
///    and `now.difference(serverLastCheckedAt) > 10 minutes` (strictly greater:
///    exactly 10 minutes or never-checked `null` remains [AlertCardStatus.live]).
/// 5. [AlertCardStatus.live] when `effectiveMarketOpen == true` and not stale.
/// 6. [AlertCardStatus.unknown] when `effectiveMarketOpen == null` (never green when null).
AlertCardStatus statusFor(
  AlertRule rule,
  DateTime now, {
  bool? marketOpen,
}) {
  if (rule.serverNeedsAttention == true) {
    return AlertCardStatus.attention;
  }
  if (!rule.isActive) {
    return AlertCardStatus.paused;
  }
  final effectiveMarketOpen = marketOpen ?? rule.serverMarketOpen;
  if (effectiveMarketOpen == false) {
    return AlertCardStatus.closed;
  }
  if (effectiveMarketOpen == true) {
    final lastCheck = effectiveLastCheckedAt(rule);
    if (lastCheck != null &&
        now.difference(lastCheck) > kAlertStaleThreshold) {
      return AlertCardStatus.stale;
    }
    return AlertCardStatus.live;
  }
  return AlertCardStatus.unknown;
}

/// Small trust status indicator dot placed next to the symbol title.
///
/// Uses only [AppTokens] / [ThemeData] colors and [AppStrings] labels.
/// Tapping the dot in [AlertCardStatus.attention] state displays the server's
/// attention reason in a floating [SnackBar].
class AlertStatusDot extends StatelessWidget {
  final AlertRule rule;
  final String lang;
  final DateTime? now;
  final bool? marketOpen;

  const AlertStatusDot({
    super.key,
    required this.rule,
    required this.lang,
    this.now,
    this.marketOpen,
  });

  static Color colorFor(AlertCardStatus status, ThemeData theme) {
    switch (status) {
      case AlertCardStatus.attention:
        return AppTokens.negative;
      case AlertCardStatus.paused:
        return theme.colorScheme.onSurface.withValues(alpha: 0.45);
      case AlertCardStatus.stale:
        return AppTokens.warning;
      case AlertCardStatus.closed:
        return Color.lerp(
          theme.colorScheme.onSurface.withValues(alpha: 0.5),
          AppTokens.secondary,
          0.35,
        )!;
      case AlertCardStatus.live:
        return AppTokens.positive;
      case AlertCardStatus.unknown:
        return theme.colorScheme.onSurface.withValues(alpha: 0.35);
    }
  }

  static String labelFor(AlertCardStatus status, String lang) {
    switch (status) {
      case AlertCardStatus.attention:
        return AppStrings.get('alert_status_attention', lang);
      case AlertCardStatus.paused:
        return AppStrings.get('alert_status_paused', lang);
      case AlertCardStatus.stale:
        return AppStrings.get('alert_status_stale', lang);
      case AlertCardStatus.closed:
        return AppStrings.get('alert_status_closed', lang);
      case AlertCardStatus.live:
        return AppStrings.get('alert_status_live', lang);
      case AlertCardStatus.unknown:
        return AppStrings.get('alert_status_unknown', lang);
    }
  }

  static String attentionReasonMessage(AlertRule rule, String lang) {
    final raw = rule.serverNeedsAttentionReason?.trim();
    if (raw == null || raw.isEmpty) {
      return AppStrings.get('alert_status_attention_default', lang);
    }
    if (raw == 'unknown_symbol') {
      return AppStrings.get('alert_status_attention_unknown_symbol', lang);
    }
    return raw;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = statusFor(rule, now ?? DateTime.now(), marketOpen: marketOpen);
    final color = colorFor(status, theme);
    final label = labelFor(status, lang);
    final isAttention = status == AlertCardStatus.attention;
    final tooltipMessage =
        isAttention ? '$label: ${attentionReasonMessage(rule, lang)}' : label;

    final dotVisual = Container(
      key: Key('alert_status_dot_${status.name}'),
      width: 8,
      height: 8,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        boxShadow: isAttention
            ? [
                BoxShadow(
                  color: color.withValues(alpha: 0.45),
                  blurRadius: 4,
                  spreadRadius: 0.5,
                ),
              ]
            : null,
      ),
    );

    final widget = Semantics(
      label: tooltipMessage,
      button: isAttention,
      child: Tooltip(
        message: tooltipMessage,
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: dotVisual,
        ),
      ),
    );

    if (!isAttention) {
      return KeyedSubtree(
        key: const Key('alert_status_dot'),
        child: widget,
      );
    }

    return GestureDetector(
      key: const Key('alert_status_dot'),
      behavior: HitTestBehavior.opaque,
      onTap: () {
        final messenger = ScaffoldMessenger.maybeOf(context);
        if (messenger == null) return;
        messenger.hideCurrentSnackBar();
        messenger.showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text(attentionReasonMessage(rule, lang)),
            duration: const Duration(seconds: 4),
          ),
        );
      },
      child: widget,
    );
  }
}
