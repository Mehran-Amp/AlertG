import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import '../../core/services/native_widget_sync_service.dart';
import '../alert_engine/models/alert_rule.dart';
import '../alert_engine/repositories/json_alert_rule_repository.dart';

/// Modern 4×2 Bento Grid (2×2 Tiles) Home Screen Widget preview for AlertG.
///
/// Matches the native Android `AlarmerBentoWidgetProvider` 1:1:
/// - Automatically adapts to Obsidian Dark / Crisp Light 2-theme widget styling
/// - Ultra-slim live header with status dot, compact pager (`‹ 1/2 ›` when >4 rules),
///   Quick Add (`+`), and Silent Refresh (`⟳`)
/// - 4 independent state-tinted Bento cards (Emerald / Rose / Gold / Neutral)
/// - Bold hero live price, concise target condition, and sleek colored progress bar
///   with zero confusing `%` labels
/// - Dashed-style Empty Add slots whenever fewer than 4 tiles are filled on the current page
class AlertBentoHomeWidgetView extends StatefulWidget {
  final JsonAlertRuleRepository repository;
  final String lang;
  final VoidCallback? onRefresh;
  final VoidCallback? onAddNew;
  final ValueChanged<AlertRule>? onTapRule;
  final bool? isDarkOverride;
  final bool isLocked;
  final VoidCallback? onUpgradeTap;

  const AlertBentoHomeWidgetView({
    super.key,
    required this.repository,
    required this.lang,
    this.onRefresh,
    this.onAddNew,
    this.onTapRule,
    this.isDarkOverride,
    this.isLocked = false,
    this.onUpgradeTap,
  });

  @override
  State<AlertBentoHomeWidgetView> createState() =>
      _AlertBentoHomeWidgetViewState();
}

class _AlertBentoHomeWidgetViewState extends State<AlertBentoHomeWidgetView> {
  static const int _tilesPerPage = 4;
  int _page = 0;

  bool get _isRtlLang => widget.lang == 'fa' || widget.lang == 'ar';

  void _stepPage(int delta, int pageCount) {
    if (pageCount <= 1) return;
    setState(() {
      _page = (_page + delta) % pageCount;
      if (_page < 0) _page += pageCount;
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDarkOverride ??
        (Theme.of(context).brightness == Brightness.dark);

    final bgColor = isDark ? const Color(0xFF070C17) : const Color(0xFFF8FAFC);
    final borderColor =
        isDark ? const Color(0xFF1E293B) : const Color(0xFFCBD5E1);
    final brandColor =
        isDark ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A);
    final metaColor =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final liveColor =
        isDark ? const Color(0xFF10B981) : const Color(0xFF059669);
    final addBg = isDark ? const Color(0xFF111E34) : const Color(0xFFEFF6FF);
    final addColor =
        isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7);
    final refreshBg =
        isDark ? const Color(0xFF0F2922) : const Color(0xFFECFDF5);
    final pagerBg = isDark ? const Color(0xFF0F172A) : const Color(0xFFFFFFFF);
    final pagerBorder =
        isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);

    final allRules = widget.repository.allRules;
    final pageCount = math.max(1, (allRules.length + _tilesPerPage - 1) ~/ _tilesPerPage);
    final safePage = _page.clamp(0, pageCount - 1);
    final startIdx = safePage * _tilesPerPage;
    final pageRules = allRules.skip(startIdx).take(_tilesPerPage).toList();

    final activeCount =
        allRules.where((r) => r.isActive && !r.isTriggered).length;
    final hitCount = allRules.where((r) => r.isTriggered).length;
    final timeNow = DateFormat('HH:mm').format(DateTime.now());
    final metaText = _isRtlLang
        ? (hitCount > 0
            ? '$activeCount فعال • $hitCount زده‌شده • $timeNow'
            : '$activeCount فعال • $timeNow')
        : (hitCount > 0
            ? '$activeCount active • $hitCount hit • $timeNow'
            : '$activeCount active • $timeNow');

    return Container(
      key: Key(
        isDark ? 'alert_bento_widget_dark' : 'alert_bento_widget_light',
      ),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: borderColor, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.08),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Ultra-Slim Live Bento Header
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: liveColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                'AlertG',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: brandColor,
                  letterSpacing: 0.2,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  metaText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 9.5,
                    color: metaColor,
                  ),
                ),
              ),
              if (!widget.isLocked && pageCount > 1) ...[
                const SizedBox(width: 5),
                Container(
                  decoration: BoxDecoration(
                    color: pagerBg,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: pagerBorder, width: 0.9),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      InkWell(
                        key: const Key('bento_prev_page_btn'),
                        onTap: () => _stepPage(-1, pageCount),
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 2,
                          ),
                          child: Text(
                            '‹',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: metaColor,
                            ),
                          ),
                        ),
                      ),
                      Text(
                        '${safePage + 1}/$pageCount',
                        key: const Key('bento_page_indicator'),
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          color: brandColor,
                        ),
                      ),
                      InkWell(
                        key: const Key('bento_next_page_btn'),
                        onTap: () => _stepPage(1, pageCount),
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 2,
                          ),
                          child: Text(
                            '›',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: metaColor,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (!widget.isLocked && widget.onAddNew != null) ...[
                const SizedBox(width: 5),
                Material(
                  color: addBg,
                  borderRadius: BorderRadius.circular(8),
                  child: InkWell(
                    key: const Key('bento_add_btn'),
                    onTap: widget.onAddNew,
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.all(4.5),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: addColor, width: 0.9),
                      ),
                      child: Icon(
                        Icons.add_rounded,
                        size: 13.5,
                        color: addColor,
                      ),
                    ),
                  ),
                ),
              ],
              if (!widget.isLocked) ...[
                const SizedBox(width: 5),
                Material(
                  color: refreshBg,
                  borderRadius: BorderRadius.circular(8),
                  child: InkWell(
                    key: const Key('bento_refresh_btn'),
                    onTap: widget.onRefresh,
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.all(4.5),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: liveColor, width: 0.9),
                      ),
                      child: Icon(
                        Icons.refresh_rounded,
                        size: 13.5,
                        color: liveColor,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),

          const SizedBox(height: 8),

          if (widget.isLocked)
            _buildLockedState(
              isDark: isDark,
              titleColor: brandColor,
              subtitleColor: metaColor,
            )
          else ...[
            // Row 1: Slots 0 & 1
            Row(
              children: [
                Expanded(
                  child: _buildSlot(
                    slotIndex: 0,
                    rule: pageRules.isNotEmpty ? pageRules[0] : null,
                    isDark: isDark,
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: _buildSlot(
                    slotIndex: 1,
                    rule: pageRules.length > 1 ? pageRules[1] : null,
                    isDark: isDark,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 7),

            // Row 2: Slots 2 & 3
            Row(
              children: [
                Expanded(
                  child: _buildSlot(
                    slotIndex: 2,
                    rule: pageRules.length > 2 ? pageRules[2] : null,
                    isDark: isDark,
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: _buildSlot(
                    slotIndex: 3,
                    rule: pageRules.length > 3 ? pageRules[3] : null,
                    isDark: isDark,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLockedState({
    required bool isDark,
    required Color titleColor,
    required Color subtitleColor,
  }) {
    final goldBg = isDark ? const Color(0xFF332409) : const Color(0xFFFEF3C7);
    final goldBorder =
        isDark ? const Color(0xFFF59E0B) : const Color(0xFFD97706);
    final goldText = isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309);
    return Container(
      key: const Key('bento_widget_locked'),
      height: 171,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _isRtlLang
                ? '🔒 ویجت زنده ویژه Plus و Premium'
                : '🔒 Live Widget for Plus & Premium',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: titleColor,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            _isRtlLang
                ? 'برای مشاهده لحظه‌ای کاشی‌ها روی صفحه اصلی، پلن خود را ارتقا دهید'
                : 'Upgrade your plan to view live Bento tiles on your home screen',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 9.5,
              color: subtitleColor,
            ),
          ),
          const SizedBox(height: 10),
          Material(
            color: goldBg,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              key: const Key('bento_widget_upgrade_btn'),
              onTap: widget.onUpgradeTap,
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: goldBorder, width: 0.9),
                ),
                child: Text(
                  _isRtlLang ? 'ارتقای اشتراک' : 'Upgrade Plan',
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

  Widget _buildSlot({
    required int slotIndex,
    required AlertRule? rule,
    required bool isDark,
  }) {
    if (rule == null) {
      return _buildEmptyTile(slotIndex: slotIndex, isDark: isDark);
    }
    return _buildAlertTile(slotIndex: slotIndex, rule: rule, isDark: isDark);
  }

  Widget _buildEmptyTile({required int slotIndex, required bool isDark}) {
    final bgColor = isDark ? const Color(0xFF0C1322) : const Color(0xFFF1F5F9);
    final borderColor =
        isDark ? const Color(0xFF1E293B) : const Color(0xFFCBD5E1);
    final accentColor =
        isDark ? const Color(0xFF64748B) : const Color(0xFF64748B);
    final addLabel = _isRtlLang ? 'افزودن آلارم' : 'Add Alert';

    return Material(
      color: bgColor,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        key: Key('bento_empty_tile_$slotIndex'),
        onTap: widget.onAddNew,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          height: 82,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: borderColor, width: 1),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.add_rounded, size: 18, color: accentColor),
              const SizedBox(height: 2),
              Text(
                addLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w600,
                  color: accentColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAlertTile({
    required int slotIndex,
    required AlertRule rule,
    required bool isDark,
  }) {
    final vm = NativeWidgetSyncService.computeRowViewModel(rule);
    final isGoldState =
        (vm.isDone && !vm.isNeutral) || vm.isNearTarget || vm.proximity >= 85;

    final Color tileBg;
    final Color tileBorder;
    final Color badgeBg;
    final Color badgeBorder;
    final Color badgeText;
    final Color trackColor;
    final List<Color> barGradient;

    if (isGoldState) {
      tileBg = isDark ? const Color(0xFF1A1508) : const Color(0xFFFFFBEB);
      tileBorder = isDark ? const Color(0xFFB45309) : const Color(0xFFF59E0B);
      badgeBg = isDark ? const Color(0xFF332409) : const Color(0xFFFEF3C7);
      badgeBorder = isDark ? const Color(0xFFF59E0B) : const Color(0xFFD97706);
      badgeText = isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309);
      trackColor = isDark ? const Color(0xFF2D220D) : const Color(0xFFFDE68A);
      barGradient = isDark
          ? const [Color(0xFFD97706), Color(0xFFF59E0B), Color(0xFFFDE047)]
          : const [Color(0xFFB45309), Color(0xFFD97706), Color(0xFFF59E0B)];
    } else if (vm.isNeutral) {
      tileBg = isDark ? const Color(0xFF111827) : const Color(0xFFFFFFFF);
      tileBorder = isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
      badgeBg = isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9);
      badgeBorder = isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1);
      badgeText = isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569);
      trackColor = isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0);
      barGradient = isDark
          ? const [Color(0xFF475569), Color(0xFF64748B)]
          : const [Color(0xFF94A3B8), Color(0xFFCBD5E1)];
    } else if (vm.isPositive) {
      tileBg = isDark ? const Color(0xFF071F18) : const Color(0xFFECFDF5);
      tileBorder = isDark ? const Color(0xFF065F46) : const Color(0xFF6EE7B7);
      badgeBg = isDark ? const Color(0xFF062E22) : const Color(0xFFDCFCE7);
      badgeBorder = isDark ? const Color(0xFF10B981) : const Color(0xFF16A34A);
      badgeText = isDark ? const Color(0xFF34D399) : const Color(0xFF047857);
      trackColor = isDark ? const Color(0xFF0D2E24) : const Color(0xFFD1FAE5);
      barGradient =
          const [Color(0xFF059669), Color(0xFF10B981), Color(0xFF34D399)];
    } else {
      tileBg = isDark ? const Color(0xFF220D14) : const Color(0xFFFFF1F2);
      tileBorder = isDark ? const Color(0xFF881337) : const Color(0xFFFDA4AF);
      badgeBg = isDark ? const Color(0xFF311019) : const Color(0xFFFEE2E2);
      badgeBorder = isDark ? const Color(0xFFF43F5E) : const Color(0xFFDC2626);
      badgeText = isDark ? const Color(0xFFFB7185) : const Color(0xFFBE123C);
      trackColor = isDark ? const Color(0xFF35131E) : const Color(0xFFFFE4E6);
      barGradient = isDark
          ? const [Color(0xFFBE123C), Color(0xFFF43F5E), Color(0xFFFB7185)]
          : const [Color(0xFFBE123C), Color(0xFFE11D48), Color(0xFFF43F5E)];
    }

    final symbolColor = isDark
        ? (isGoldState ? const Color(0xFFFBBF24) : const Color(0xFFF8FAFC))
        : (isGoldState ? const Color(0xFFB45309) : const Color(0xFF0F172A));
    final priceColor =
        isDark ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A);
    final targetColor =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569);

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Material(
        color: tileBg,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          key: Key('bento_tile_$slotIndex'),
          onTap: widget.onTapRule == null ? null : () => widget.onTapRule!(rule),
          borderRadius: BorderRadius.circular(14),
          child: Container(
            height: 82,
            padding: const EdgeInsets.fromLTRB(9, 7, 9, 7),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: tileBorder, width: 1),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Top: Symbol + Compact State Badge
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        vm.symbolTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.left,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: symbolColor,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      flex: 0,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: badgeBg,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: badgeBorder, width: 0.75),
                        ),
                        child: Text(
                          vm.badgeText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textDirection: TextDirection.ltr,
                          style: TextStyle(
                            fontSize: 8,
                            fontWeight: FontWeight.w700,
                            color: badgeText,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),

                // Center: Bold Hero Price + Concise Target Condition
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        vm.formattedPrice,
                        maxLines: 1,
                        textAlign: TextAlign.left,
                        textDirection: TextDirection.ltr,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          fontFamily: 'monospace',
                          color: priceColor,
                        ),
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      vm.targetText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.left,
                      style: TextStyle(
                        fontSize: 8.5,
                        color: targetColor,
                      ),
                    ),
                  ],
                ),

                // Bottom: Clean Progress Bar (NO confusing percentage label)
                Container(
                  key: Key('bento_progress_bar_$slotIndex'),
                  height: 3.5,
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
              ],
            ),
          ),
        ),
      ),
    );
  }
}
