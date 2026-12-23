import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import '../../core/services/native_widget_sync_service.dart';
import '../alert_engine/models/alert_rule.dart';
import '../alert_engine/repositories/json_alert_rule_repository.dart';

/// 2-Theme (Obsidian Dark / Crisp Light) Home Screen Widget preview & in-app card for ANI PriceAlert.
/// Matches the Native Android AppWidget 1:1:
/// - Automatically switches between Dark and Light depending on the active app theme category
/// - Compact 2-Line Rich Financial Card (Symbol + inline source tag | Compact live price on Line 1,
///   Target condition | Unified distance/status badge on Line 2)
/// - State-Aware Gradient Target Proximity Bar + Micro Percentage Label (e.g. 78%)
/// - Zero redundant footer, smart live header with Quick Add (+) and Silent Refresh (⟳)
class AlertHomeWidgetView extends StatelessWidget {
  final JsonAlertRuleRepository repository;
  final String lang;
  final VoidCallback? onRefresh;
  final VoidCallback? onAddNew;
  final ValueChanged<AlertRule>? onToggleRule;
  final bool isCompact;
  final bool? isDarkOverride;
  final bool isLocked;
  final VoidCallback? onUpgradeTap;

  const AlertHomeWidgetView({
    super.key,
    required this.repository,
    required this.lang,
    this.onRefresh,
    this.onAddNew,
    this.onToggleRule,
    this.isCompact = false,
    this.isDarkOverride,
    this.isLocked = false,
    this.onUpgradeTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark =
        isDarkOverride ?? (Theme.of(context).brightness == Brightness.dark);

    final bgColor = isDark ? const Color(0xFF080D1A) : const Color(0xFFF8FAFC);
    final borderColor =
        isDark ? const Color(0xFF1E293B) : const Color(0xFFCBD5E1);
    final dividerColor =
        isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0);
    final titleColor =
        isDark ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A);
    final subtitleColor =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final liveColor =
        isDark ? const Color(0xFF10B981) : const Color(0xFF059669);
    final liveChipBg =
        isDark ? const Color(0xFF062E22) : const Color(0xFFECFDF5);
    final addBg = isDark ? const Color(0xFF111E34) : const Color(0xFFEFF6FF);
    final addColor =
        isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7);
    final refreshBg =
        isDark ? const Color(0xFF0F2922) : const Color(0xFFECFDF5);

    final allRules = repository.allRules;
    final activeCount =
        allRules.where((r) => r.isActive && !r.isTriggered).length;
    final hitCount =
        allRules.where((r) => r.isTriggered || !r.isActive).length;
    final timeNow = DateFormat('HH:mm').format(DateTime.now());
    final subtitleText = hitCount > 0
        ? '$activeCount فعال • $hitCount زده‌شده • $timeNow'
        : '$activeCount آلارم فعال • بروزرسانی $timeNow';

    return Container(
      key: Key(isDark ? 'alert_home_widget_dark' : 'alert_home_widget_light'),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: borderColor,
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.4 : 0.08),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(10, 9, 10, 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Smart Live Telemetry Header
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(5.5),
                decoration: BoxDecoration(
                  color: liveColor.withValues(alpha: isDark ? 0.14 : 0.10),
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    color: liveColor.withValues(alpha: 0.35),
                    width: 0.8,
                  ),
                ),
                child: Icon(
                  Icons.bolt_rounded,
                  color: liveColor,
                  size: 15,
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'ANI PriceAlert',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: titleColor,
                            letterSpacing: 0.2,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: liveChipBg,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            '● LIVE',
                            style: TextStyle(
                              fontSize: 8,
                              fontWeight: FontWeight.w800,
                              color: liveColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 1),
                    Text(
                      subtitleText,
                      style: TextStyle(
                        fontSize: 9,
                        color: subtitleColor,
                      ),
                    ),
                  ],
                ),
              ),
              if (!isLocked && onAddNew != null) ...[
                Material(
                  color: addBg,
                  borderRadius: BorderRadius.circular(9),
                  child: InkWell(
                    onTap: onAddNew,
                    borderRadius: BorderRadius.circular(9),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 4.5,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: addColor,
                          width: 0.9,
                        ),
                      ),
                      child: Icon(
                        Icons.add_rounded,
                        size: 14,
                        color: addColor,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 5),
              ],
              if (!isLocked)
                Material(
                  color: refreshBg,
                  borderRadius: BorderRadius.circular(9),
                  child: InkWell(
                    onTap: onRefresh,
                    borderRadius: BorderRadius.circular(9),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8.5,
                        vertical: 4.5,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: liveColor,
                          width: 0.9,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.refresh_rounded,
                            size: 12.5,
                            color: liveColor,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'بروزرسانی',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.bold,
                              color: liveColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),

          const SizedBox(height: 6),
          Divider(height: 1, color: dividerColor),
          const SizedBox(height: 5),

          if (isLocked)
            _buildLockedOverlay(
              isDark: isDark,
              titleColor: titleColor,
              subtitleColor: subtitleColor,
            )
          else if (allRules.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Center(
                child: Text(
                  'هیچ آلارم فعالی ثبت نشده است',
                  style: TextStyle(
                    fontSize: 10.5,
                    color: subtitleColor,
                  ),
                ),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: isCompact
                  ? allRules.take(4).length
                  : allRules.take(6).length,
              separatorBuilder: (_, __) => const SizedBox(height: 4.5),
              itemBuilder: (context, index) {
                final rule = allRules[index];
                return _buildCompactRichAlertCard(rule, isDark: isDark);
              },
            ),
        ],
      ),
    );
  }

  Widget _buildLockedOverlay({
    required bool isDark,
    required Color titleColor,
    required Color subtitleColor,
  }) {
    final isRtl = lang == 'fa' || lang == 'ar';
    final goldBg = isDark ? const Color(0xFF332409) : const Color(0xFFFEF3C7);
    final goldBorder =
        isDark ? const Color(0xFFF59E0B) : const Color(0xFFD97706);
    final goldText = isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309);
    return Padding(
      key: const Key('alert_home_widget_locked'),
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            isRtl
                ? '🔒 ویجت زنده ویژه Plus و Premium'
                : '🔒 Live Widget for Plus & Premium',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: titleColor,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            isRtl
                ? 'برای مشاهده لحظه‌ای آلارم‌ها روی صفحه اصلی، پلن خود را ارتقا دهید'
                : 'Upgrade your plan to view live alerts on your home screen',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 9.5,
              color: subtitleColor,
            ),
          ),
          const SizedBox(height: 8),
          Material(
            color: goldBg,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              key: const Key('alert_home_widget_upgrade_btn'),
              onTap: onUpgradeTap,
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: goldBorder, width: 0.9),
                ),
                child: Text(
                  isRtl ? 'ارتقای اشتراک' : 'Upgrade Plan',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: goldText,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompactRichAlertCard(AlertRule rule, {required bool isDark}) {
    final vm = NativeWidgetSyncService.computeRowViewModel(rule);
    final isGoldState =
        (vm.isDone && !vm.isNeutral) || vm.isNearTarget || vm.proximity >= 85;

    final Color accentColor;
    final Color badgeBgColor;
    final Color badgeBorderColor;
    final Color badgeTextColor;
    final List<Color> barGradient;

    if (isGoldState) {
      accentColor = const Color(0xFFF59E0B);
      badgeBgColor =
          isDark ? const Color(0xFF332409) : const Color(0xFFFEF3C7);
      badgeBorderColor =
          isDark ? const Color(0xFFF59E0B) : const Color(0xFFD97706);
      badgeTextColor =
          isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309);
      barGradient = isDark
          ? const [Color(0xFFD97706), Color(0xFFF59E0B), Color(0xFFFDE047)]
          : const [Color(0xFFB45309), Color(0xFFD97706), Color(0xFFF59E0B)];
    } else if (vm.isNeutral) {
      accentColor = isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8);
      badgeBgColor =
          isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9);
      badgeBorderColor =
          isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1);
      badgeTextColor =
          isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569);
      barGradient = isDark
          ? const [Color(0xFF475569), Color(0xFF64748B)]
          : const [Color(0xFF94A3B8), Color(0xFFCBD5E1)];
    } else if (vm.isPositive) {
      accentColor = const Color(0xFF10B981);
      badgeBgColor =
          isDark ? const Color(0xFF062E22) : const Color(0xFFDCFCE7);
      badgeBorderColor =
          isDark ? const Color(0xFF10B981) : const Color(0xFF16A34A);
      badgeTextColor =
          isDark ? const Color(0xFF10B981) : const Color(0xFF059669);
      barGradient =
          const [Color(0xFF059669), Color(0xFF10B981), Color(0xFF34D399)];
    } else {
      accentColor = const Color(0xFFF43F5E);
      badgeBgColor =
          isDark ? const Color(0xFF311019) : const Color(0xFFFEE2E2);
      badgeBorderColor =
          isDark ? const Color(0xFFF43F5E) : const Color(0xFFDC2626);
      badgeTextColor =
          isDark ? const Color(0xFFF43F5E) : const Color(0xFFDC2626);
      barGradient = isDark
          ? const [Color(0xFFBE123C), Color(0xFFF43F5E), Color(0xFFFB7185)]
          : const [Color(0xFFBE123C), Color(0xFFE11D48), Color(0xFFF43F5E)];
    }

    final cardBg = isDark
        ? (vm.isDone ? const Color(0xFF18160F) : const Color(0xFF111827))
        : (vm.isDone ? const Color(0xFFFFFBEB) : const Color(0xFFFFFFFF));
    final cardBorder = isDark
        ? (vm.isDone ? const Color(0xFFB45309) : const Color(0xFF1E293B))
        : (vm.isDone ? const Color(0xFFD97706) : const Color(0xFFE2E8F0));
    final symbolColor = isDark
        ? (vm.isDone ? const Color(0xFFFBBF24) : const Color(0xFFF8FAFC))
        : (vm.isDone ? const Color(0xFFB45309) : const Color(0xFF0F172A));
    final priceColor =
        isDark ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A);
    final targetColor =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569);
    final trackColor = isDark
        ? (isGoldState ? const Color(0xFF292112) : const Color(0xFF1E293B))
        : (isGoldState ? const Color(0xFFFDE68A) : const Color(0xFFE2E8F0));

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 5.5, 8, 5),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: cardBorder,
            width: 1,
          ),
        ),
        child: Row(
          children: [
            // Left Vertical Status Accent Strip
            Container(
              width: 3,
              height: 36,
              decoration: BoxDecoration(
                color: accentColor,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(width: 7),
            // Compact Main Column: Line 1 + Line 2 + Aligned Dynamic Proximity Bar
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Line 1: Symbol + Inline Source Tag | Compact Live Price
                  Row(
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Flexible(
                              child: Text(
                                vm.symbolTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.left,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: symbolColor,
                                ),
                              ),
                            ),
                            if (vm.sourceLabel.isNotEmpty) ...[
                              const SizedBox(width: 4),
                              Text(
                                '· ${vm.sourceLabel}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.left,
                                style: const TextStyle(
                                  fontSize: 9,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        vm.formattedPrice,
                        textDirection: TextDirection.ltr,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          fontFamily: 'monospace',
                          color: priceColor,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  // Line 2: Clean Target Condition | Unified Distance/Status Badge
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          vm.targetText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.left,
                          style: TextStyle(
                            fontSize: 9.5,
                            color: targetColor,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: badgeBgColor,
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(
                            color: badgeBorderColor,
                            width: 0.8,
                          ),
                        ),
                        child: Text(
                          vm.badgeText,
                          textDirection: TextDirection.ltr,
                          style: TextStyle(
                            fontSize: 8.5,
                            fontWeight: FontWeight.bold,
                            color: badgeTextColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  // Bottom Row: State-Aware Gradient Proximity Bar + Micro Percentage
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          height: 3,
                          decoration: BoxDecoration(
                            color: trackColor,
                            borderRadius: BorderRadius.circular(2),
                          ),
                          child: vm.proximity <= 0
                              ? const SizedBox.shrink()
                              : FractionallySizedBox(
                                  alignment: Alignment.centerLeft,
                                  widthFactor: (vm.proximity.clamp(0, 100)) / 100.0,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(colors: barGradient),
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                ),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        '${vm.proximity}%',
                        textDirection: TextDirection.ltr,
                        style: TextStyle(
                          fontSize: 8,
                          fontWeight: FontWeight.bold,
                          color: badgeTextColor,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
