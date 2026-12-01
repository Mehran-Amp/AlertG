import 'package:flutter/material.dart';

import '../../../core/theme/tokens.dart';
import '../localization/bourse_strings.dart';
import '../models/bourse_board.dart';
import '../theme/bourse_text.dart';
import '../utils/bourse_format.dart';

/// Structured two-tier symbol card for the Iranian Bourse & FaraBourse browse list (IB-16c).
///
/// Layout (RTL):
/// - Leading vertical accent bar colored by live momentum / queue direction (green / red / neutral).
/// - Right column:
///   - Top row: prominent Ticker (`15px Bold`) + subtle type/group chip + queue badge (`صف خرید`/`صف فروش`) + active alert count badge.
///   - Bottom row: full company/fund name (`name`) + optional sector tag when distinct.
/// - Left column:
///   - Top row: Rial price (`monospace 14px Bold`) + signed percent change pill (`+2.50%`).
///   - Bottom row: compact share volume (`حجم 12.5 میلیون`) when available, plus non-live status tag (`آخرین قیمت` / `امروز معامله نشده`).
class BourseBoardRow extends StatelessWidget {
  final BourseBoardItem item;
  final BourseSession session;
  final VoidCallback? onTap;
  final bool persianDigits;
  final int alertCount;

  const BourseBoardRow({
    super.key,
    required this.item,
    required this.session,
    this.onTap,
    this.persianDigits = false,
    this.alertCount = 0,
  });

  /// The small tag under the price, or null when the price is live and fresh.
  static String? tagFor(BourseBoardItem item, BourseSession session) {
    if (item.price == null) return null;
    if (!session.isLive) return BourseStrings.tagLastPrice;
    if (!item.traded) return BourseStrings.tagNotTradedToday;
    return null;
  }

  String _resolveTypeChipLabel() {
    final t = item.type?.trim();
    if (t != null && t.isNotEmpty) return t;
    return BourseStrings.groupLabel(item.group);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final d = persianDigits;
    final pct = item.changePct;
    final queueLabel =
        item.traded ? BourseStrings.queueBadgeLabel(item.queueLabel) : null;
    final isBuyQueue = BourseStrings.isBuyQueueLabel(queueLabel);

    final Color statusColor;
    if (queueLabel != null) {
      statusColor = isBuyQueue ? AppTokens.positive : AppTokens.negative;
    } else if (pct != null && pct > 0) {
      statusColor = AppTokens.positive;
    } else if (pct != null && pct < 0) {
      statusColor = AppTokens.negative;
    } else {
      statusColor = BourseText.secondaryColor(context);
    }

    final pctColor = (pct == null || pct == 0)
        ? BourseText.secondaryColor(context)
        : (pct > 0 ? AppTokens.positive : AppTokens.negative);

    final tag = tagFor(item, session);
    final hasDistinctName =
        item.name.trim().isNotEmpty && item.name.trim() != item.displayTicker.trim();
    final typeChipLabel = _resolveTypeChipLabel();
    final hasVolume = item.volume != null && item.volume! > 0;
    final volumeLabel = hasVolume
        ? '${BourseStrings.volumeShort}: ${BourseFormat.compactVolume(item.volume, persianDigits: d)}'
        : null;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey('bourse_board_row_${item.id}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(BourseText.cardRadius),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            color: BourseText.cardColor(context),
            borderRadius: BorderRadius.circular(BourseText.cardRadius),
            border: Border.all(
              color: queueLabel != null
                  ? statusColor.withValues(alpha: 0.42)
                  : BourseText.borderColor(context),
            ),
          ),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Leading vertical momentum / queue bar
                Container(
                  width: 3.5,
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: (pct == null || pct == 0) && queueLabel == null ? 0.35 : 0.85),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(width: 10),

                // Right column: Ticker + badges (Row 1), Full Name (Row 2)
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            item.displayTicker,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 14.5,
                              color: BourseText.primaryColor(context),
                            ),
                          ),
                          if (typeChipLabel.isNotEmpty)
                            Container(
                              key: const Key('bourse_row_type_chip'),
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.onSurface.withValues(alpha: 0.06),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                typeChipLabel,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: BourseText.secondaryColor(context),
                                ),
                              ),
                            ),
                          if (queueLabel != null)
                            Container(
                              key: const Key('bourse_row_queue_badge'),
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                              decoration: BoxDecoration(
                                color: (isBuyQueue ? AppTokens.positive : AppTokens.negative)
                                    .withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: (isBuyQueue ? AppTokens.positive : AppTokens.negative)
                                      .withValues(alpha: 0.4),
                                ),
                              ),
                              child: Text(
                                queueLabel,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: isBuyQueue ? AppTokens.positive : AppTokens.negative,
                                ),
                              ),
                            ),
                          if (alertCount > 0)
                            Container(
                              key: const Key('bourse_row_alert_badge'),
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.primary.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: theme.colorScheme.primary.withValues(alpha: 0.35),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.notifications_active_rounded,
                                    size: 11,
                                    color: BourseText.primaryColor(context),
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    BourseStrings.rowAlertBadge(
                                      BourseFormat.number(alertCount, persianDigits: d),
                                    ),
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: BourseText.primaryColor(context),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                      if (hasDistinctName) ...[
                        const SizedBox(height: 4),
                        Text(
                          item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: BourseText.secondaryColor(context),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),

                // Left column: Price + Change % pill (Row 1), Volume / Status Tag (Row 2)
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: pctColor.withValues(alpha: 0.13),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            BourseFormat.signedPercent(pct, persianDigits: d),
                            textDirection: TextDirection.ltr,
                            style: TextStyle(
                              color: pctColor,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          BourseFormat.rial(item.price, persianDigits: d),
                          textDirection: TextDirection.ltr,
                          style: BourseText.rowPrice(context).copyWith(fontSize: 13.5),
                        ),
                      ],
                    ),
                    if (volumeLabel != null || tag != null) ...[
                      const SizedBox(height: 5),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (tag != null)
                            Text(
                              tag,
                              key: const Key('bourse_row_tag'),
                              style: TextStyle(
                                color: BourseText.mutedColor(context),
                                fontSize: 10,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          if (tag != null && volumeLabel != null)
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              child: Text(
                                '·',
                                style: TextStyle(
                                  color: BourseText.mutedColor(context),
                                  fontSize: 10,
                                ),
                              ),
                            ),
                          if (volumeLabel != null)
                            Text(
                              volumeLabel,
                              key: const Key('bourse_row_volume'),
                              style: TextStyle(
                                color: BourseText.secondaryColor(context),
                                fontSize: 10.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
