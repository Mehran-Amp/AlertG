import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:provider/provider.dart';
import '../../../core/localization/app_strings.dart';
import '../../../core/services/asset_naming_service.dart';
import '../../../core/services/server_alert_service.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/crypto_icons.dart';
import '../../../core/utils/format_utils.dart';
import '../../alert_engine/models/alert_rule.dart';
import '../../alert_engine/repositories/json_alert_rule_repository.dart';
import '../../alert_engine/scheduler/scheduler_service.dart';
import '../../alert_engine/widgets/alert_last_checked_helper.dart';
import '../../alert_engine/widgets/alert_status_dot.dart';
import '../../exchanges/registry/exchange_registry.dart';
import '../../iran_bourse/alerts/bourse_alert_draft.dart' show bourseExchangeId;
import '../../iran_bourse/alerts/bourse_alert_flow.dart';
import '../../settings/services/settings_service.dart';
import '../../widgets/server_status_button.dart';
import '../../market_events/widgets/market_event_banner.dart';
import 'create_alert_flow.dart';

/// The Main Screen of Alarmer: Personal Price Alerts.
/// Highlights the latest checked price prominently (large and bold).
/// Supports full tap-to-edit and a 100% reliable in-app floating undo toast.
class TargetProgressState {
  final double progressFactor; // 0.0 to 1.0
  final Color? color;          // TradingView Green (0xFF089981), TradingView Red (0xFFF23645), or null
  final int percentageInt;     // 0 to 100

  const TargetProgressState({
    required this.progressFactor,
    required this.color,
    required this.percentageInt,
  });
}

TargetProgressState computeTargetProgressState(AlertRule rule) {
  const Color tvGreen = Color(0xFF089981); // Official TradingView Bullish Green
  const Color tvRed = Color(0xFFF23645);   // Official TradingView Bearish Red

  if (rule.conditionType == AlertConditionType.volumeAbove) {
    final targetVol = rule.targetPrice;
    final curVol = rule.currentVolume;
    if (targetVol == null || targetVol <= 0 || curVol == null || curVol <= 0) {
      return const TargetProgressState(progressFactor: 0.0, color: null, percentageInt: 0);
    }
    final clamped = (curVol / targetVol).clamp(0.0, 1.0);
    return TargetProgressState(
      progressFactor: clamped,
      color: tvGreen,
      percentageInt: (clamped * 100).round(),
    );
  }

  final displayPrice = rule.currentDisplayPrice;
  final basePrice = rule.basePrice;

  if (displayPrice == null || displayPrice <= 0 || basePrice == null || basePrice <= 0) {
    return const TargetProgressState(progressFactor: 0.0, color: null, percentageInt: 0);
  }

  double progress = 0.0;
  Color? activeColor;

  switch (rule.conditionType) {
    case AlertConditionType.priceThreshold:
      if (rule.direction == AlertDirection.bothSides) {
        // Both-Way Channel / Resistance & Support
        final upper = rule.upperTargetPrice;
        final lower = rule.lowerTargetPrice;

        if (displayPrice > basePrice) {
          // Bullish movement towards upper resistance target
          activeColor = tvGreen;
          if (upper != null && upper > basePrice) {
            progress = (displayPrice - basePrice) / (upper - basePrice);
          } else if (upper != null && upper > 0) {
            progress = (displayPrice - basePrice) / upper;
          }
        } else if (displayPrice < basePrice) {
          // Bearish movement towards lower support target
          activeColor = tvRed;
          if (lower != null && lower < basePrice && basePrice > lower) {
            progress = (basePrice - displayPrice) / (basePrice - lower);
          } else if (lower != null && lower > 0) {
            progress = (basePrice - displayPrice) / basePrice;
          }
        } else {
          // No price movement -> Empty Layer 2
          progress = 0.0;
          activeColor = null;
        }
      } else if (rule.direction == AlertDirection.above) {
        // Single Target: Above
        final target = rule.targetPrice ?? 0.0;
        if (displayPrice > basePrice) {
          activeColor = tvGreen;
          if (target > basePrice) {
            progress = (displayPrice - basePrice) / (target - basePrice);
          } else if (target > 0) {
            progress = displayPrice / target;
          }
        } else {
          // Moving in opposite direction (downward) -> Empty Layer 2
          progress = 0.0;
          activeColor = null;
        }
      } else if (rule.direction == AlertDirection.below) {
        // Single Target: Below
        final target = rule.targetPrice ?? 0.0;
        if (displayPrice < basePrice) {
          activeColor = tvRed;
          if (basePrice > target && target > 0) {
            progress = (basePrice - displayPrice) / (basePrice - target);
          } else if (basePrice > 0) {
            progress = (basePrice - displayPrice) / basePrice;
          }
        } else {
          // Moving in opposite direction (upward) -> Empty Layer 2
          progress = 0.0;
          activeColor = null;
        }
      }
      break;

    case AlertConditionType.percentChange:
      final targetPct = rule.percent ?? 0.0;
      final actualPct = ((displayPrice - basePrice) / basePrice) * 100.0;

      if (rule.direction == AlertDirection.above) {
        if (actualPct > 0) {
          activeColor = tvGreen;
          progress = targetPct > 0 ? (actualPct / targetPct) : 0.0;
        } else {
          progress = 0.0;
          activeColor = null;
        }
      } else if (rule.direction == AlertDirection.below) {
        if (actualPct < 0) {
          activeColor = tvRed;
          progress = targetPct > 0 ? (actualPct.abs() / targetPct) : 0.0;
        } else {
          progress = 0.0;
          activeColor = null;
        }
      } else {
        // Both directions (% change)
        if (actualPct > 0) {
          activeColor = tvGreen;
          progress = targetPct > 0 ? (actualPct / targetPct) : 0.0;
        } else if (actualPct < 0) {
          activeColor = tvRed;
          progress = targetPct > 0 ? (actualPct.abs() / targetPct) : 0.0;
        } else {
          progress = 0.0;
          activeColor = null;
        }
      }
      break;

    case AlertConditionType.absolutePriceChange:
      final delta = rule.deltaAbsolute ?? 0.0;
      final diff = displayPrice - basePrice;

      if (rule.direction == AlertDirection.above) {
        if (diff > 0) {
          activeColor = tvGreen;
          progress = delta > 0 ? (diff / delta) : 0.0;
        } else {
          progress = 0.0;
          activeColor = null;
        }
      } else if (rule.direction == AlertDirection.below) {
        if (diff < 0) {
          activeColor = tvRed;
          progress = delta > 0 ? (diff.abs() / delta) : 0.0;
        } else {
          progress = 0.0;
          activeColor = null;
        }
      } else {
        if (diff > 0) {
          activeColor = tvGreen;
          progress = delta > 0 ? (diff / delta) : 0.0;
        } else if (diff < 0) {
          activeColor = tvRed;
          progress = delta > 0 ? (diff.abs() / delta) : 0.0;
        } else {
          progress = 0.0;
          activeColor = null;
        }
      }
      break;

    case AlertConditionType.volumeChange:
      activeColor = tvGreen;
      progress = 0.5;
      break;

    case AlertConditionType.volumeAbove:
      // Handled above before the price guard using currentVolume / targetPrice.
      activeColor = null;
      progress = 0.0;
      break;

    case AlertConditionType.queueBuy:
      activeColor = tvGreen;
      progress = 0.0;
      break;

    case AlertConditionType.queueSell:
      activeColor = tvRed;
      progress = 0.0;
      break;
  }

  final clampedProgress = progress.clamp(0.0, 1.0);
  final pctInt = (clampedProgress * 100).round();

  return TargetProgressState(
    progressFactor: clampedProgress,
    color: activeColor,
    percentageInt: pctInt,
  );
}

class WatchlistPage extends StatefulWidget {
  final DateTime Function()? clock;

  const WatchlistPage({super.key, this.clock});

  @override
  State<WatchlistPage> createState() => _WatchlistPageState();
}

class _WatchlistPageState extends State<WatchlistPage>
    with WidgetsBindingObserver {
  final Set<String> _checkingRuleUuids = {};
  AlertRule? _recentlyDeletedRule;
  Timer? _undoToastTimer;
  Timer? _countdownTimer;
  bool _isRefreshingAll = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        final repo = context.read<JsonAlertRuleRepository>();
        final removedCount = repo.consumeRemovedCoinExNoticeCount();
        if (removedCount > 0) {
          final lang = context.read<SettingsService>().settings.language;
          final isFa = AppStrings.isRtl(lang);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              content: Text(
                isFa
                    ? 'صرافی CoinEx دیگر پشتیبانی نمی‌شود و $removedCount هشدار قدیمی آن حذف شد.'
                    : 'CoinEx is no longer supported; $removedCount legacy CoinEx alert(s) were removed.',
              ),
              duration: const Duration(seconds: 5),
            ),
          );
        }
      } catch (_) {}
      unawaited(_refreshServerStatusesIfActive());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _countdownTimer?.cancel();
    _undoToastTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshServerStatusesIfActive());
    }
  }

  Future<void> _refreshServerStatusesIfActive([
    JsonAlertRuleRepository? repositoryOverride,
  ]) async {
    if (!mounted) return;
    try {
      final repo =
          repositoryOverride ?? context.read<JsonAlertRuleRepository>();
      final hasActiveRule = repo.allRules.any((r) => r.isActive);
      if (!hasActiveRule) return;
      await ServerAlertService.refreshServerAlertStatuses(
        repo,
        now: ServerAlertService.clockForTesting ?? widget.clock,
      );
      if (mounted) {
        setState(() {});
      }
    } catch (_) {
      // Silent failure by design (Phase 31f).
    }
  }

  Future<void> _refreshAllAlerts(
    BuildContext context,
    JsonAlertRuleRepository repository,
    SchedulerService scheduler,
    String lang,
  ) async {
    if (_isRefreshingAll) return;
    setState(() => _isRefreshingAll = true);
    final theme = Theme.of(context);
    final isFa = lang == 'fa' || lang == 'ar' || lang == 'ckb';

    try {
      final activeRules = repository.allRules.where((r) => r.isActive).toList();
      if (activeRules.isEmpty) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              content: Text(isFa ? 'هیچ هشدار فعالی برای بروزرسانی وجود ندارد.' : 'No active alerts to refresh.'),
              backgroundColor: theme.colorScheme.surfaceContainerHighest,
              duration: const Duration(seconds: 2),
            ),
          );
        }
        return;
      }

      if (context.mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            content: Row(
              children: [
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2, color: theme.colorScheme.primary),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    isFa
                        ? 'در حال استعلام هوشمند قیمت‌ها (با سرور پشتیبان)... لطفا شکیبا باشید.'
                        : 'Smart fetching live prices via exchange & server proxy...',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
            backgroundColor: theme.colorScheme.surfaceContainerHighest,
            duration: const Duration(seconds: 4),
          ),
        );
      }

      int successCount = 0;
      for (final rule in activeRules) {
        final outcome = await scheduler.checkRuleNow(rule);
        if (outcome == CheckOutcome.ok) successCount++;
      }
      final serverUpdated =
          await ServerAlertService.refreshServerAlertStatuses(repository);
      if (serverUpdated > 0) {
        successCount = (successCount + serverUpdated).clamp(0, activeRules.length);
      }

      if (context.mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            content: Text(
              isFa
                  ? 'بروزرسانی دقیق نرخ‌ها انجام شد ($successCount از ${activeRules.length} نماد با موفقیت به‌روزرسانی شدند)'
                  : 'Successfully verified $successCount of ${activeRules.length} symbols.',
            ),
            backgroundColor: theme.colorScheme.primary,
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (_) {
    } finally {
      if (mounted) {
        setState(() => _isRefreshingAll = false);
      }
    }
  }

  Future<void> _openCreateFlow() async {
    // AUTH-OFF-1: cloud account is disabled until server-side token
    // verification is in place. Do NOT block alert creation on sign-in —
    // guests can create alerts normally.

    if (!mounted) return;
    final registry = context.read<ExchangeRegistry>();
    final repository = context.read<JsonAlertRuleRepository>();

    CreateAlertFlow.open(
      context,
      registry: registry,
      repository: repository,
    );
  }

  void _openEditFlow(AlertRule rule) {
    final repository = context.read<JsonAlertRuleRepository>();
    if (rule.exchangeId.trim().toLowerCase() == bourseExchangeId) {
      BourseAlertFlow.openEdit(
        context,
        rule: rule,
        saveRule: (updated) => repository.saveRule(updated, syncToServer: false),
      );
      return;
    }

    final registry = context.read<ExchangeRegistry>();
    CreateAlertFlow.open(
      context,
      registry: registry,
      repository: repository,
      initialRule: rule,
    );
  }

  void _onRuleDismissed(AlertRule rule, JsonAlertRuleRepository repository) {
    _undoToastTimer?.cancel();
    repository.deleteRule(rule.uuid);
    setState(() {
      _recentlyDeletedRule = rule;
    });

    _undoToastTimer = Timer(const Duration(milliseconds: 3800), () {
      if (mounted) {
        setState(() {
          _recentlyDeletedRule = null;
        });
      }
    });
  }

  void _undoDelete(JsonAlertRuleRepository repository) {
    if (_recentlyDeletedRule != null) {
      _undoToastTimer?.cancel();
      repository.saveRule(_recentlyDeletedRule!);
      setState(() {
        _recentlyDeletedRule = null;
      });
    }
  }

  void _dismissUndoToast() {
    _undoToastTimer?.cancel();
    setState(() {
      _recentlyDeletedRule = null;
    });
  }

  Future<void> _manualCheck(AlertRule rule, SchedulerService scheduler, String lang) async {
    setState(() => _checkingRuleUuids.add(rule.uuid));
    try {
      final outcome = await scheduler.checkRuleNow(rule);
      if (mounted) {
        final theme = Theme.of(context);
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        final String message;
        final Duration duration;
        switch (outcome) {
          case CheckOutcome.ok:
            message = '${AppStrings.get('check_price_done', lang)}${rule.pair.displayName}';
            duration = const Duration(seconds: 2);
            break;
          case CheckOutcome.marketClosed:
            final baseClosed = AppStrings.get('check_now_market_closed', lang);
            final nextOpenFa = rule.serverMarketNextOpenFa?.trim();
            message = (nextOpenFa != null && nextOpenFa.isNotEmpty)
                ? '$baseClosed ($nextOpenFa)'
                : baseClosed;
            duration = const Duration(seconds: 3);
            break;
          case CheckOutcome.serverManaged:
            message = AppStrings.get('check_now_server_managed', lang);
            duration = const Duration(seconds: 3);
            break;
          case CheckOutcome.unavailable:
            message = AppStrings.get('check_now_price_unavailable', lang);
            duration = const Duration(seconds: 3);
            break;
          case CheckOutcome.offline:
            message = AppStrings.get('offline_error', lang);
            duration = const Duration(seconds: 3);
            break;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            content: Text(message),
            backgroundColor: theme.colorScheme.surfaceContainerHighest,
            duration: duration,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _checkingRuleUuids.remove(rule.uuid));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final repository = context.read<JsonAlertRuleRepository>();
    final scheduler = context.read<SchedulerService>();
    final settingsService = context.watch<SettingsService>();
    final lang = settingsService.settings.language;
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: theme.colorScheme.surface,
        elevation: 0,
        titleSpacing: 16,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(AppTokens.space6),
              decoration: BoxDecoration(
                color: theme.colorScheme.primary.withValues(alpha: 0.15),
                borderRadius: AppTokens.borderSmall,
              ),
              child: Icon(Icons.alarm_on_rounded, color: theme.colorScheme.primary, size: 20),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    AppStrings.get('my_alerts', lang),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.onSurface,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    AppStrings.get('smart_alerts_desc', lang),
                    style: TextStyle(
                      fontSize: 10,
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          ServerStatusButton(lang: lang),
          IconButton(
            icon: _isRefreshingAll
                ? SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: theme.colorScheme.primary,
                    ),
                  )
                : Icon(
                    Icons.sync_rounded,
                    size: 24,
                    color: theme.colorScheme.primary,
                  ),
            tooltip: lang == 'fa' ? 'به‌روزرسانی آنی تمامی نمادها' : 'Refresh All Symbols',
            onPressed: _isRefreshingAll
                ? null
                : () => _refreshAllAlerts(context, repository, scheduler, lang),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: ElevatedButton.icon(
              onPressed: _openCreateFlow,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: Text(
                AppStrings.get('new_alert', lang),
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: theme.colorScheme.primary,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 0),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          const MarketEventBanner(),
          Expanded(
            child: Stack(
              children: [
                StreamBuilder<List<AlertRule>>(
            stream: repository.watchAllRules(),
            builder: (context, snapshot) {
              final rules = repository.allRules.isNotEmpty
                  ? repository.allRules
                  : (snapshot.data ?? repository.allRules);

              if (rules.isEmpty) {
                return _buildEmptyState(lang, theme);
              }

              return RefreshIndicator(
                onRefresh: () => _refreshServerStatusesIfActive(repository),
                child: ReorderableListView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(
                    AppTokens.space16,
                    AppTokens.space12,
                    AppTokens.space16,
                    80.0,
                  ),
                  itemCount: rules.length,
                  onReorderItem: (oldIndex, newIndex) {
                    final adjustedNewIndex = newIndex >= oldIndex ? newIndex + 1 : newIndex;
                    repository.reorderRules(oldIndex, adjustedNewIndex);
                  },
                  itemBuilder: (context, index) {
                    final rule = rules[index];
                    return Padding(
                      key: ValueKey(rule.uuid),
                      padding: const EdgeInsets.symmetric(vertical: 3.5),
                      child: _buildAlertCard(rule, repository, scheduler, lang),
                    );
                  },
                ),
              );
            },
          ),

          // 100% Reliable In-App Floating Undo Toast
          AnimatedPositioned(
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            left: 16,
            right: 16,
            bottom: _recentlyDeletedRule != null ? 20 : -100,
            child: _buildUndoToast(lang, theme, repository),
          ),
        ],
      ),
    ),
  ],
),
);
}

  Widget _buildUndoToast(String lang, ThemeData theme, JsonAlertRuleRepository repository) {
    if (_recentlyDeletedRule == null) return const SizedBox.shrink();

    final ruleName = _recentlyDeletedRule!.pair.displayName;

    return Material(
      elevation: 10,
      borderRadius: BorderRadius.circular(14),
      color: theme.colorScheme.surfaceContainerHighest,
      shadowColor: Colors.black.withValues(alpha: 0.35),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: theme.dividerColor),
        ),
        child: Row(
          children: [
            const Icon(Icons.delete_outline_rounded, color: AppTokens.negative, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '${AppStrings.get('alert_deleted_msg', lang)}$ruleName',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurface,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            TextButton.icon(
              onPressed: () => _undoDelete(repository),
              icon: Icon(Icons.undo_rounded, size: 16, color: theme.colorScheme.primary),
              label: Text(
                AppStrings.get('undo_action', lang),
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: theme.colorScheme.primary,
                ),
              ),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                backgroundColor: theme.colorScheme.primary.withValues(alpha: 0.12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
            ),
            const SizedBox(width: 4),
            IconButton(
              icon: Icon(Icons.close_rounded, size: 18, color: theme.colorScheme.onSurface.withValues(alpha: 0.5)),
              onPressed: _dismissUndoToast,
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAlertCard(
    AlertRule rule,
    JsonAlertRuleRepository repository,
    SchedulerService scheduler,
    String lang,
  ) {
    final theme = Theme.of(context);
    final isTriggeredOneShot = rule.isTriggered && rule.triggerMode == TriggerMode.oneShot;
    final isChecking = _checkingRuleUuids.contains(rule.uuid);
    final textMuted = theme.colorScheme.onSurface.withValues(alpha: 0.45);

    final displayPrice = rule.currentDisplayPrice;
    final basePrice = rule.basePrice;

    double? changePercent;
    if (displayPrice != null && basePrice != null && basePrice > 0) {
      changePercent = ((displayPrice - basePrice) / basePrice) * 100.0;
    }

    // Compute Target Progress State (TradingView Green/Red two-layer bar)
    final progState = computeTargetProgressState(rule);
    final now = (widget.clock ?? DateTime.now)();
    final lastCheckedLabel = formatAlertLastCheckedLine(
      rule,
      lang: lang,
      now: now,
    );

    return Dismissible(
      key: Key(rule.uuid),
      direction: DismissDirection.horizontal,
      // Swipe Right (Start to End) -> Toggle Active / Inactive
      background: Container(
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.only(left: AppTokens.space20),
        decoration: BoxDecoration(
          color: rule.isActive ? const Color(0xFFF59E0B) : const Color(0xFF10B981),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              rule.isActive ? Icons.pause_circle_filled_rounded : Icons.play_circle_filled_rounded,
              color: Colors.white,
              size: 26,
            ),
            const SizedBox(width: 8),
            Text(
              rule.isActive
                  ? (lang == 'fa' ? 'غیرفعال‌سازی' : 'Deactivate')
                  : (lang == 'fa' ? 'فعال‌سازی' : 'Activate'),
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
      // Swipe Left (End to Start) -> Delete Alert
      secondaryBackground: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: AppTokens.space20),
        decoration: BoxDecoration(
          color: AppTokens.negative,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Text(
              lang == 'fa' ? 'حذف آلارم' : 'Delete',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
            const SizedBox(width: 8),
            const Icon(Icons.delete_sweep_rounded, color: Colors.white, size: 26),
          ],
        ),
      ),
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.startToEnd) {
          HapticFeedback.mediumImpact();
          repository.saveRule(rule.copyWith(isActive: !rule.isActive));
          return false; // Snap back smoothly to reflect toggled state
        } else if (direction == DismissDirection.endToStart) {
          HapticFeedback.heavyImpact();
          return true; // Dismiss and trigger delete
        }
        return false;
      },
      onDismissed: (direction) {
        if (direction == DismissDirection.endToStart) {
          _onRuleDismissed(rule, repository);
        }
      },
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: () => _openEditFlow(rule),
          borderRadius: BorderRadius.circular(18),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 123),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7.0),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      theme.colorScheme.surface,
                      theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: isTriggeredOneShot
                        ? AppTokens.warning.withValues(alpha: 0.75)
                        : (rule.isActive
                            ? theme.colorScheme.primary.withValues(alpha: 0.25)
                            : theme.dividerColor),
                    width: isTriggeredOneShot ? 1.5 : 1.1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.12),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Builder(
                  builder: (context) {
                    const cardLang = 'en';
                    final prevPrice = rule.previousPrice ?? basePrice;
                    final showPrevious = prevPrice != null &&
                        displayPrice != null &&
                        (prevPrice - displayPrice).abs() > 1e-8;

                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.start,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // === ROW 1: Hero Asset + Symbol & Full Name on Left | Price & Percent on Right ===
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: theme.colorScheme.primary.withValues(alpha: 0.3),
                                  width: 1.2,
                                ),
                              ),
                              child: CryptoIcons.buildLogo(rule.baseCurrency, size: 34),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(
                                    children: [
                                      AlertStatusDot(
                                        rule: rule,
                                        lang: lang,
                                        now: now,
                                      ),
                                      const SizedBox(width: AppTokens.space4),
                                      Flexible(
                                        child: Text(
                                          rule.pair.displayName,
                                          strutStyle: const StrutStyle(
                                            fontSize: 14.0,
                                            height: 1.15,
                                            forceStrutHeight: true,
                                          ),
                                          style: TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 14.0,
                                            height: 1.15,
                                            color: rule.isActive ? theme.colorScheme.onSurface : textMuted,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      if (rule.customNote != null && rule.customNote!.trim().isNotEmpty) ...[
                                        const SizedBox(width: 4),
                                        Icon(Icons.edit_note_rounded, size: 14, color: theme.colorScheme.primary),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  // Full English Name (No Exchange Badge!)
                                  Text(
                                    _resolveFullEnglishName(rule.baseCurrency, counterCurrency: rule.counterCurrency),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    strutStyle: const StrutStyle(
                                      fontSize: 10.5,
                                      height: 1.15,
                                      forceStrutHeight: true,
                                    ),
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w500,
                                      height: 1.15,
                                      color: rule.isActive
                                          ? theme.colorScheme.onSurface.withValues(alpha: 0.6)
                                          : textMuted.withValues(alpha: 0.6),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            // Price in front of symbol, and percentage badge directly UNDER price!
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  height: 11,
                                  child: showPrevious
                                      ? FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment: Alignment.centerRight,
                                          child: Text(
                                            FormatUtils.formatPrice(prevPrice, currencySymbol: rule.counterCurrency, lang: cardLang),
                                            maxLines: 1,
                                            style: TextStyle(
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w600,
                                              fontFamily: 'monospace',
                                              decoration: TextDecoration.lineThrough,
                                              height: 1.0,
                                              color: textMuted,
                                            ),
                                          ),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                                _buildPriceWidget(rule, displayPrice, theme, lang, textMuted),
                                const SizedBox(height: 2.5),
                                if (isTriggeredOneShot)
                                  Container(
                                    height: 15,
                                    padding: const EdgeInsets.symmetric(horizontal: 7),
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: AppTokens.warning.withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(5),
                                      border: Border.all(color: AppTokens.warning.withValues(alpha: 0.3)),
                                    ),
                                    child: const Text(
                                      '✅ Done',
                                      maxLines: 1,
                                      style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, height: 1.0, color: AppTokens.warning),
                                    ),
                                  )
                                else if (changePercent != null)
                                  Builder(builder: (context) {
                                    final cp = changePercent!;
                                    final isZero = cp.abs() < 0.005;
                                    final isPositive = cp > 0.005;
                                    final badgeColor = isZero ? textMuted : (isPositive ? AppTokens.positive : AppTokens.negative);
                                    final badgeBg = isZero
                                        ? theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6)
                                        : badgeColor.withValues(alpha: 0.12);
                                    final prefix = isZero ? '• ' : (isPositive ? '▲ +' : '▼ ');

                                    return Container(
                                      height: 15,
                                      padding: const EdgeInsets.symmetric(horizontal: 6),
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: badgeBg,
                                        borderRadius: BorderRadius.circular(5),
                                      ),
                                      child: Text(
                                        '$prefix${cp.abs().toStringAsFixed(2)}%',
                                        maxLines: 1,
                                        style: TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.bold,
                                          fontFamily: 'monospace',
                                          height: 1.0,
                                          color: badgeColor,
                                        ),
                                      ),
                                    );
                                  })
                                else
                                  const SizedBox(height: 15),
                              ],
                            ),
                          ],
                        ),

                        // === ROW 3: Target Proximity Progress Strip (Embedded Background Progress) ===
                        const SizedBox(height: 5.5),
                        SizedBox(
                          height: 24,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Stack(
                            children: [
                              Positioned.fill(
                                child: Container(
                                  color: isTriggeredOneShot
                                      ? AppTokens.warning.withValues(alpha: 0.08)
                                      : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                                ),
                              ),
                              if (progState.color != null && progState.progressFactor > 0)
                                Positioned.fill(
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: FractionallySizedBox(
                                      widthFactor: progState.progressFactor.clamp(0.0, 1.0),
                                      child: Container(
                                        color: isTriggeredOneShot
                                            ? AppTokens.warning.withValues(alpha: 0.22)
                                            : progState.color!.withValues(alpha: 0.20),
                                      ),
                                    ),
                                  ),
                                ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: isTriggeredOneShot
                                        ? AppTokens.warning.withValues(alpha: 0.25)
                                        : (progState.color != null && progState.percentageInt >= 85
                                            ? progState.color!.withValues(alpha: 0.35)
                                            : theme.colorScheme.primary.withValues(alpha: 0.12)),
                                    width: 1,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      rule.conditionType == AlertConditionType.priceThreshold
                                          ? Icons.gps_fixed_rounded
                                          : Icons.trending_up_rounded,
                                      size: 11.5,
                                      color: isTriggeredOneShot
                                          ? AppTokens.warning
                                          : (progState.color ?? theme.colorScheme.primary),
                                    ),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: Text(
                                        _buildConditionSummary(rule, cardLang),
                                        style: TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.bold,
                                          color: rule.isActive ? theme.colorScheme.onSurface : textMuted,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      isTriggeredOneShot ? 'Done' : '${progState.percentageInt}%',
                                      style: TextStyle(
                                        fontSize: 9,
                                        fontWeight: FontWeight.bold,
                                        fontFamily: 'monospace',
                                        color: isTriggeredOneShot ? AppTokens.warning : (progState.color ?? textMuted),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 5.5),

                        // === ROW 4: Footer Utilities & Check Action (Strictly Aligned in a Straight Horizontal Axis) ===
                        SizedBox(
                          height: 22,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              // 1. Timer Chip
                              Container(
                                height: 22,
                                padding: const EdgeInsets.symmetric(horizontal: 6.5),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.7),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Icon(Icons.timer_outlined, size: 11, color: theme.colorScheme.primary),
                                    const SizedBox(width: 3),
                                    Text(
                                      _formatInterval(rule.checkIntervalSeconds, cardLang),
                                      style: TextStyle(
                                        fontSize: 9,
                                        fontWeight: FontWeight.w600,
                                        height: 1.1,
                                        color: theme.colorScheme.primary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              // 2. Feedback Status Chips (Voice TTS, Sound, Vibration)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  if (rule.ttsEnabled)
                                    Padding(
                                      padding: const EdgeInsets.only(right: 4),
                                      child: Icon(Icons.record_voice_over_rounded, size: 12.5, color: theme.colorScheme.primary.withValues(alpha: 0.75)),
                                    ),
                                  if (rule.soundEnabled)
                                    Padding(
                                      padding: const EdgeInsets.only(right: 4),
                                      child: Icon(Icons.volume_up_rounded, size: 12.5, color: theme.colorScheme.onSurface.withValues(alpha: 0.55)),
                                    ),
                                  if (rule.vibrationEnabled)
                                    Padding(
                                      padding: const EdgeInsets.only(right: 2),
                                      child: Icon(Icons.vibration_rounded, size: 12.5, color: theme.colorScheme.onSurface.withValues(alpha: 0.55)),
                                    ),
                                ],
                              ),
                              const Spacer(),
                              // 3. Hourglass & Next Check Time
                              Container(
                                height: 22,
                                alignment: Alignment.center,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.hourglass_bottom_rounded,
                                      size: 11,
                                      color: rule.isActive ? theme.colorScheme.primary : textMuted,
                                    ),
                                    const SizedBox(width: 3),
                                    Text(
                                      _formatNextCheckTime(rule, cardLang, now: now),
                                      style: TextStyle(
                                        fontSize: 9,
                                        fontWeight: FontWeight.w500,
                                        height: 1.1,
                                        color: rule.isActive ? theme.colorScheme.onSurface.withValues(alpha: 0.7) : textMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              // 4. Check Now Button
                              InkWell(
                                onTap: isChecking ? null : () => _manualCheck(rule, scheduler, lang),
                                borderRadius: BorderRadius.circular(6),
                                child: Container(
                                  height: 22,
                                  padding: const EdgeInsets.symmetric(horizontal: 7.5),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.primary.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: theme.colorScheme.primary.withValues(alpha: 0.28)),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.center,
                                    children: [
                                      if (isChecking)
                                        SizedBox(
                                          width: 9,
                                          height: 9,
                                          child: CircularProgressIndicator(strokeWidth: 1.5, color: theme.colorScheme.primary),
                                        )
                                      else
                                        Icon(Icons.sync_rounded, size: 11, color: theme.colorScheme.primary),
                                      const SizedBox(width: 3),
                                      Text(
                                        AppStrings.get('check_now', cardLang),
                                        style: TextStyle(
                                          fontSize: 9,
                                          fontWeight: FontWeight.bold,
                                          height: 1.1,
                                          color: theme.colorScheme.primary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (lastCheckedLabel != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 6, bottom: 2),
                            child: Text(
                              lastCheckedLabel,
                              key: const Key('watchlist_card_last_checked'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              strutStyle: const StrutStyle(
                                fontSize: 10.0,
                                height: 1.2,
                                forceStrutHeight: true,
                              ),
                              style: TextStyle(
                                fontSize: 10.0,
                                fontWeight: FontWeight.w500,
                                height: 1.2,
                                color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Builds prominent live price with compact font size for Toman / IRT unit
  Widget _buildPriceWidget(
    AlertRule rule,
    double? displayPrice,
    ThemeData theme,
    String lang,
    Color textMuted,
  ) {
    if (displayPrice == null) {
      return Text(
        '---',
        strutStyle: const StrutStyle(
          fontSize: 18.5,
          height: 1.1,
          forceStrutHeight: true,
        ),
        style: TextStyle(
          fontSize: 18.5,
          fontWeight: FontWeight.w900,
          fontFamily: 'monospace',
          letterSpacing: -0.2,
          height: 1.1,
          color: textMuted,
        ),
      );
    }

    final counter = rule.counterCurrency.trim();
    final upper = counter.toUpperCase();
    final isToman = upper == 'TMN' || upper == 'IRT' || upper == 'TOMAN' || counter == 'تومان' || counter == 'ت';
    final isRial = upper == 'IRR' || upper == 'RLS' || counter == 'ریال';

    if (isToman || isRial) {
      final numStr = displayPrice >= 1000
          ? NumberFormat('#,###', 'en_US').format(displayPrice)
          : (displayPrice == displayPrice.roundToDouble()
              ? displayPrice.toInt().toString()
              : displayPrice.toStringAsFixed(2));
      final displayNum = (lang == 'fa') ? FormatUtils.toPersianDigits(numStr) : numStr;
      final displayUnit = FormatUtils.resolveCurrencyDisplayName(counter, lang: lang);

      return RichText(
        textAlign: TextAlign.end,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        strutStyle: const StrutStyle(
          fontSize: 18.5,
          height: 1.1,
          forceStrutHeight: true,
        ),
        text: TextSpan(
          children: [
            TextSpan(
              text: displayNum,
              style: TextStyle(
                fontWeight: FontWeight.w900,
                fontSize: 18.5, // Large prominent price number
                fontFamily: 'monospace',
                letterSpacing: -0.2,
                height: 1.1,
                color: rule.isActive ? theme.colorScheme.onSurface : textMuted,
              ),
            ),
            const TextSpan(text: ' '),
            TextSpan(
              text: displayUnit,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 10, // Small unit font size for Toman / IRT only!
                height: 1.1,
                color: rule.isActive ? theme.colorScheme.primary : textMuted,
              ),
            ),
          ],
        ),
      );
    }

    final scaled = FormatUtils.formatScaledCurrencyPrice(displayPrice, counter);
    final formatted = scaled ?? FormatUtils.formatPrice(displayPrice, currencySymbol: counter, lang: lang);

    return Text(
      formatted,
      textAlign: TextAlign.end,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      strutStyle: const StrutStyle(
        fontSize: 18.5,
        height: 1.1,
        forceStrutHeight: true,
      ),
      style: TextStyle(
        fontSize: 18.5, // Large prominent price!
        fontWeight: FontWeight.w900,
        fontFamily: 'monospace',
        letterSpacing: -0.2,
        height: 1.1,
        color: rule.isActive ? theme.colorScheme.onSurface : textMuted,
      ),
    );
  }

  /// Resolves full English asset name for all markets (Stocks, HK equities, Crypto, Forex, Commodities, Bonds)
  String _resolveFullEnglishName(String baseCurrency, {String? counterCurrency}) {
    return AssetNamingService.resolveFullName(
      baseCurrency,
      baseCurrency: baseCurrency,
      counterCurrency: counterCurrency,
    );
  }

  Widget _buildEmptyState(String lang, ThemeData theme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.space32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(AppTokens.space24),
              decoration: BoxDecoration(
                color: theme.colorScheme.primary.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.add_alert_rounded,
                size: 56,
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: AppTokens.space20),
            Text(
              AppStrings.get('empty_alerts_title', lang),
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: theme.colorScheme.onSurface,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppTokens.space8),
            Text(
              AppStrings.get('empty_alerts_desc', lang),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                height: 1.5,
              ),
            ),
            const SizedBox(height: AppTokens.space24),
            ElevatedButton.icon(
              onPressed: _openCreateFlow,
              icon: const Icon(Icons.add_rounded, size: 20),
              label: Text(
                AppStrings.get('create_first_alert', lang),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: theme.colorScheme.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatNextCheckTime(AlertRule rule, String lang, {DateTime? now}) {
    if (!rule.isActive) {
      return AppStrings.get('status_inactive', lang);
    }

    final isFa = AppStrings.isRtl(lang);
    final currentNow = now ?? DateTime.now();
    final lastTime = rule.lastCheckedAt ?? rule.createdAt;
    
    // Smooth cyclic interval calculation matching central server scheduler
    final rawElapsed = currentNow.difference(lastTime).inSeconds;
    final elapsedSecs = rawElapsed < 0 ? 0 : rawElapsed;
    final interval = rule.checkIntervalSeconds > 0 ? rule.checkIntervalSeconds : 10;
    
    final mod = elapsedSecs % interval;
    final remainingSecs = mod == 0 ? 0 : (interval - mod);

    if (remainingSecs == 0) {
      return '⚡';
    }

    final diff = Duration(seconds: remainingSecs);
    final days = diff.inDays;
    final hours = diff.inHours % 24;
    final mins = diff.inMinutes % 60;

    // Show ONLY days, hours, and minutes. Never show seconds!
    if (days >= 1) {
      if (hours > 0 && mins > 0) {
        return isFa ? '$days روز و $hours ساعت و $mins دقیقه تا پایش' : 'In ${days}d ${hours}h ${mins}m';
      } else if (hours > 0) {
        return isFa ? '$days روز و $hours ساعت تا پایش' : 'In ${days}d ${hours}h';
      } else if (mins > 0) {
        return isFa ? '$days روز و $mins دقیقه تا پایش' : 'In ${days}d ${mins}m';
      }
      return isFa ? '$days روز تا پایش' : 'In ${days}d';
    } else if (diff.inHours >= 1) {
      final h = diff.inHours;
      if (mins == 0) {
        return isFa ? '$h ساعت تا پایش' : 'In ${h}h';
      }
      return isFa ? '$h ساعت و $mins دقیقه تا پایش' : 'In ${h}h ${mins}m';
    } else if (diff.inMinutes >= 1) {
      return isFa ? '$mins دقیقه تا پایش' : 'In ${mins}m';
    } else {
      // Remaining time is under 1 minute (less than 60s): never show seconds
      return isFa ? '< ۱ دقیقه تا پایش' : 'In < 1m';
    }
  }

  String _formatInterval(int seconds, String lang) {
    if (seconds < 60) {
      return '$seconds s';
    } else if (seconds < 3600) {
      final m = seconds ~/ 60;
      return '$m ${AppStrings.get('minutes', lang)}';
    } else {
      final h = seconds ~/ 3600;
      return '$h ${AppStrings.get('hours', lang)}';
    }
  }

  String _buildConditionSummary(AlertRule rule, String lang) {
    final isFa = AppStrings.isRtl(lang);
    switch (rule.conditionType) {
      case AlertConditionType.priceThreshold:
        if (rule.direction == AlertDirection.bothSides) {
          final up = FormatUtils.formatPrice(rule.upperTargetPrice ?? 0, currencySymbol: rule.counterCurrency, lang: lang);
          final down = FormatUtils.formatPrice(rule.lowerTargetPrice ?? 0, currencySymbol: rule.counterCurrency, lang: lang);
          return isFa ? '▲ بالا: $up | ▼ پایین: $down' : '▲ Up: $up | ▼ Down: $down';
        }
        final String dirStr;
        if (rule.direction == AlertDirection.above) {
          dirStr = AppStrings.get('price_cross_above', lang);
        } else if (rule.direction == AlertDirection.below) {
          dirStr = AppStrings.get('price_cross_below', lang);
        } else {
          dirStr = AppStrings.get('target_price_summary', lang);
        }
        return '$dirStr ${FormatUtils.formatPrice(rule.targetPrice ?? 0, currencySymbol: rule.counterCurrency, lang: lang)}';

      case AlertConditionType.percentChange:
        final p = rule.percent ?? 0;
        final String dirStr;
        if (rule.direction == AlertDirection.above) {
          dirStr = AppStrings.get('price_surge', lang);
        } else if (rule.direction == AlertDirection.below) {
          dirStr = AppStrings.get('price_drop', lang);
        } else {
          dirStr = AppStrings.get('price_fluctuation', lang);
        }
        return '$dirStr ${p.toStringAsFixed(1)}%';

      case AlertConditionType.absolutePriceChange:
        return '${AppStrings.get('price_delta_summary', lang)} ${FormatUtils.formatPrice(rule.deltaAbsolute ?? 0, currencySymbol: rule.counterCurrency, lang: lang)}';

      case AlertConditionType.volumeChange:
        return '${AppStrings.get('volume_surge_summary', lang)} ${(rule.volumePercent ?? 0).toStringAsFixed(1)}%';

      case AlertConditionType.queueBuy:
        return isFa ? 'صف خرید' : 'Buy queue';

      case AlertConditionType.queueSell:
        return isFa ? 'صف فروش' : 'Sell queue';

      case AlertConditionType.volumeAbove:
        final target = (rule.targetPrice ?? 0).round();
        final fmt = NumberFormat('#,###');
        final targetStr = fmt.format(target);
        final cur = rule.currentVolume;
        if (cur != null && cur >= 0) {
          final curStr = fmt.format(cur.round());
          return isFa ? 'حجم $curStr / $targetStr سهم' : 'Vol $curStr / $targetStr';
        }
        return isFa ? 'حجم ≥ $targetStr سهم' : 'Volume >= $targetStr';
    }
  }
}
