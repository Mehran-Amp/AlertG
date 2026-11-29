import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/services/native_widget_sync_service.dart';
import '../alert_engine/models/alert_rule.dart';
import '../alert_engine/repositories/json_alert_rule_repository.dart';

/// Obsidian Dark Luxury Home Screen Widget preview & in-app card for Alarmer Pro.
/// Matches the upgraded Native Android AppWidget 1:1:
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

  const AlertHomeWidgetView({
    super.key,
    required this.repository,
    required this.lang,
    this.onRefresh,
    this.onAddNew,
    this.onToggleRule,
    this.isCompact = false,
  });

  @override
  Widget build(BuildContext context) {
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
      decoration: BoxDecoration(
        color: const Color(0xFF080D1A),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: const Color(0xFF1E293B),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.4),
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
                  color: const Color(0xFF10B981).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    color: const Color(0xFF10B981).withValues(alpha: 0.35),
                    width: 0.8,
                  ),
                ),
                child: const Icon(
                  Icons.bolt_rounded,
                  color: Color(0xFF10B981),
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
                        const Text(
                          'Alarmer Pro',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFFF8FAFC),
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
                            color: const Color(0xFF062E22),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: const Text(
                            '● LIVE',
                            style: TextStyle(
                              fontSize: 8,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF10B981),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 1),
                    Text(
                      subtitleText,
                      style: const TextStyle(
                        fontSize: 9,
                        color: Color(0xFF94A3B8),
                      ),
                    ),
                  ],
                ),
              ),
              if (onAddNew != null) ...[
                Material(
                  color: const Color(0xFF111E34),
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
                          color: const Color(0xFF38BDF8),
                          width: 0.9,
                        ),
                      ),
                      child: const Icon(
                        Icons.add_rounded,
                        size: 14,
                        color: Color(0xFF38BDF8),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 5),
              ],
              Material(
                color: const Color(0xFF0F2922),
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
                        color: const Color(0xFF10B981),
                        width: 0.9,
                      ),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.refresh_rounded,
                          size: 12.5,
                          color: Color(0xFF10B981),
                        ),
                        SizedBox(width: 4),
                        Text(
                          'بروزرسانی',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF10B981),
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
          const Divider(height: 1, color: Color(0xFF1E293B)),
          const SizedBox(height: 5),

          if (allRules.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Center(
                child: Text(
                  'هیچ آلارم فعالی ثبت نشده است',
                  style: TextStyle(
                    fontSize: 10.5,
                    color: Color(0xFF94A3B8),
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
                return _buildCompactRichAlertCard(rule);
              },
            ),
        ],
      ),
    );
  }

  Widget _buildCompactRichAlertCard(AlertRule rule) {
    final vm = NativeWidgetSyncService.computeRowViewModel(rule);
    final isGoldState = vm.isDone || vm.isNearTarget || vm.proximity >= 85;

    final Color accentColor;
    final Color badgeBgColor;
    final Color badgeBorderColor;
    final Color badgeTextColor;
    final List<Color> barGradient;

    if (isGoldState) {
      accentColor = const Color(0xFFF59E0B);
      badgeBgColor = const Color(0xFF332409);
      badgeBorderColor = const Color(0xFFF59E0B);
      badgeTextColor = const Color(0xFFFBBF24);
      barGradient = const [Color(0xFFD97706), Color(0xFFF59E0B), Color(0xFFFDE047)];
    } else if (vm.isPositive) {
      accentColor = const Color(0xFF10B981);
      badgeBgColor = const Color(0xFF062E22);
      badgeBorderColor = const Color(0xFF10B981);
      badgeTextColor = const Color(0xFF10B981);
      barGradient = const [Color(0xFF059669), Color(0xFF10B981), Color(0xFF34D399)];
    } else {
      accentColor = const Color(0xFFF43F5E);
      badgeBgColor = const Color(0xFF311019);
      badgeBorderColor = const Color(0xFFF43F5E);
      badgeTextColor = const Color(0xFFF43F5E);
      barGradient = const [Color(0xFFBE123C), Color(0xFFF43F5E), Color(0xFFFB7185)];
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(8, 5.5, 8, 5),
      decoration: BoxDecoration(
        color: vm.isDone ? const Color(0xFF18160F) : const Color(0xFF111827),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: vm.isDone ? const Color(0xFFB45309) : const Color(0xFF1E293B),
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
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: vm.isDone
                                    ? const Color(0xFFFBBF24)
                                    : const Color(0xFFF8FAFC),
                              ),
                            ),
                          ),
                          if (vm.sourceLabel.isNotEmpty) ...[
                            const SizedBox(width: 4),
                            Text(
                              '· ${vm.sourceLabel}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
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
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        fontFamily: 'monospace',
                        color: Color(0xFFF8FAFC),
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
                        style: const TextStyle(
                          fontSize: 9.5,
                          color: Color(0xFF94A3B8),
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
                          color: isGoldState
                              ? const Color(0xFF292112)
                              : const Color(0xFF1E293B),
                          borderRadius: BorderRadius.circular(2),
                        ),
                        child: FractionallySizedBox(
                          alignment: AlignmentDirectional.centerStart,
                          widthFactor: (vm.proximity.clamp(4, 100)) / 100.0,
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
    );
  }
}
