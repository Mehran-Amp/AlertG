import 'package:flutter/material.dart';

import '../../../core/theme/tokens.dart';
import '../localization/bourse_strings.dart';
import '../models/bourse_quote.dart';
import '../theme/bourse_text.dart';
import '../utils/bourse_format.dart';

/// Compact mobile-first market snapshot embedded directly inside the alert workspace.
///
/// Features:
/// - 2-column responsive metric grid (`پایانی`, `دیروز`, `حجم امروز`, plus ETF `NAV` + bubble %)
///   so long Rial figures are always 100% legible without horizontal clipping.
/// - Top-of-book order strip (`سرخط خرید و فروش`: `best_bid` / `best_ask`) when provided.
/// - Tap-to-fill: tapping any price cell (close, prevClose, NAV, bestBid, bestAsk) populates
///   the alert target price directly via [onFillPrice].
/// - Collapsible, cleanly aligned «جزئیات بیشتر نماد» specification table (collapsed by default).
class BourseQuickBoard extends StatefulWidget {
  final BourseQuote quote;
  final ValueChanged<num>? onFillPrice;
  final bool persianDigits;

  const BourseQuickBoard({
    super.key,
    required this.quote,
    this.onFillPrice,
    this.persianDigits = false,
  });

  @override
  State<BourseQuickBoard> createState() => _BourseQuickBoardState();
}

class _BourseQuickBoardState extends State<BourseQuickBoard> {
  bool _expanded = false;

  bool get _hasOrderBook => widget.quote.bestBid != null || widget.quote.bestAsk != null;

  bool get _hasNav => widget.quote.nav != null && widget.quote.nav! > 0;

  bool get _hasSecondaryDetails {
    final q = widget.quote;
    return (q.lastTradeTime != null && q.lastTradeTime!.isNotEmpty) ||
        q.asOf != null ||
        (q.marketLabel != null && q.marketLabel!.isNotEmpty) ||
        (q.typeLabel != null && q.typeLabel!.isNotEmpty) ||
        (q.sector != null && q.sector!.isNotEmpty) ||
        (q.low != null && q.high != null) ||
        (q.volume != null && q.volume! > 0) ||
        _hasNav;
  }

  List<_MetricTileData> _buildMetrics() {
    final q = widget.quote;
    final d = widget.persianDigits;
    final items = <_MetricTileData>[];

    if (q.close != null && q.close! > 0) {
      final closePct = q.closeChangePct;
      items.add(_MetricTileData(
        key: const Key('bourse_quick_close'),
        label: BourseStrings.closeShort,
        value: BourseFormat.rial(q.close, persianDigits: d),
        valueDirection: TextDirection.rtl,
        subLabel: closePct != null ? BourseFormat.signedPercent(closePct, persianDigits: d) : null,
        subDirection: TextDirection.ltr,
        subColor: closePct == null
            ? null
            : (closePct > 0 ? AppTokens.positive : (closePct < 0 ? AppTokens.negative : null)),
        tapPrice: q.close,
      ));
    }

    if (q.prevClose != null && q.prevClose! > 0) {
      items.add(_MetricTileData(
        key: const Key('bourse_quick_prev_close'),
        label: BourseStrings.prevCloseShort,
        value: BourseFormat.rial(q.prevClose, persianDigits: d),
        valueDirection: TextDirection.rtl,
        tapPrice: q.prevClose,
      ));
    }

    if (q.volume != null && q.volume! > 0) {
      items.add(_MetricTileData(
        key: const Key('bourse_quick_volume'),
        label: BourseStrings.volumeShort,
        value: BourseFormat.compactVolume(q.volume, persianDigits: d),
        valueDirection: TextDirection.rtl,
      ));
    }

    if (_hasNav) {
      final bubble = q.navBubblePct;
      // Positive bubble = trading above NAV (premium/expensive -> crimson);
      // Negative bubble = trading below NAV (discount -> emerald).
      final Color? bubbleColor = bubble == null
          ? null
          : (bubble > 0.05 ? AppTokens.negative : (bubble < -0.05 ? AppTokens.positive : null));
      items.add(_MetricTileData(
        key: const Key('bourse_quick_nav'),
        label: BourseStrings.navShort,
        value: BourseFormat.rial(q.nav, persianDigits: d),
        valueDirection: TextDirection.rtl,
        subLabel: bubble != null
            ? BourseStrings.navBubble(BourseFormat.signedPercent(bubble, persianDigits: d))
            : null,
        subDirection: TextDirection.rtl,
        subColor: bubbleColor,
        tapPrice: q.nav,
      ));
    }

    return items;
  }

  Widget _buildMetricTile(BuildContext context, _MetricTileData item) {
    final theme = Theme.of(context);
    final tappable = item.tapPrice != null && widget.onFillPrice != null;
    final accent = BourseText.accentColor(context);

    final content = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: tappable ? accent.withValues(alpha: 0.24) : BourseText.borderColor(context),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: BourseText.caption(context).copyWith(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (tappable)
                Icon(
                  Icons.touch_app_rounded,
                  size: 12,
                  color: accent.withValues(alpha: 0.78),
                ),
            ],
          ),
          const SizedBox(height: 5),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              item.value,
              maxLines: 1,
              textDirection: item.valueDirection,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: BourseText.primaryColor(context),
              ),
            ),
          ),
          if (item.subLabel != null) ...[
            const SizedBox(height: 3),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
              decoration: BoxDecoration(
                color: (item.subColor ?? BourseText.secondaryColor(context)).withValues(alpha: 0.11),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                item.subLabel!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textDirection: item.subDirection,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: item.subColor ?? BourseText.secondaryColor(context),
                ),
              ),
            ),
          ],
        ],
      ),
    );

    if (!tappable) {
      return KeyedSubtree(key: item.key, child: content);
    }
    return InkWell(
      key: item.key,
      borderRadius: BorderRadius.circular(11),
      onTap: () => widget.onFillPrice!(item.tapPrice!),
      child: content,
    );
  }

  /// Renders metrics in clean 2-column rows so prices, volumes, and ETF NAVs
  /// always have ample horizontal space and never clip on mobile viewports.
  Widget _buildMetricsGrid(BuildContext context, List<_MetricTileData> metrics) {
    final rows = <Widget>[];
    for (int i = 0; i < metrics.length; i += 2) {
      if (i > 0) rows.add(const SizedBox(height: 8));
      final hasSecond = i + 1 < metrics.length;
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _buildMetricTile(context, metrics[i])),
              if (hasSecond) ...[
                const SizedBox(width: 8),
                Expanded(child: _buildMetricTile(context, metrics[i + 1])),
              ],
            ],
          ),
        ),
      );
    }
    return Column(
      key: const Key('bourse_quick_metrics_grid'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }

  Widget _buildOrderSide(
    BuildContext context, {
    required Key key,
    required String title,
    required String emptyLabel,
    required BourseOrderLevel? level,
    required Color tone,
  }) {
    final d = widget.persianDigits;
    final tappable = level != null && widget.onFillPrice != null;

    final box = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: tone.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: tone),
                ),
              ),
              if (tappable) Icon(Icons.touch_app_rounded, size: 12, color: tone),
            ],
          ),
          const SizedBox(height: 4),
          if (level != null) ...[
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                BourseFormat.rial(level.price, persianDigits: d),
                maxLines: 1,
                textDirection: TextDirection.rtl,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: tone,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              level.orders != null && level.orders! > 0
                  ? '${BourseFormat.compactVolume(level.volume, persianDigits: d)} · ${BourseStrings.ordersCount(BourseFormat.number(level.orders, persianDigits: d))}'
                  : BourseFormat.compactVolume(level.volume, persianDigits: d),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: BourseText.caption(context).copyWith(fontSize: 10.5),
            ),
          ] else
            Text(
              emptyLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: BourseText.caption(context).copyWith(fontSize: 11),
            ),
        ],
      ),
    );

    if (!tappable) return KeyedSubtree(key: key, child: box);
    return InkWell(
      key: key,
      borderRadius: BorderRadius.circular(11),
      onTap: () => widget.onFillPrice!(level.price),
      child: box,
    );
  }

  Widget _detailRow(
    BuildContext context,
    _DetailSpecItem spec,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Flexible(
            flex: 5,
            fit: FlexFit.tight,
            child: Text(
              spec.label,
              style: BourseText.caption(context).copyWith(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            flex: 6,
            fit: FlexFit.tight,
            child: Text(
              spec.value,
              // Always flush-left in RTL regardless of value textDirection so every
              // number, time, Rial amount, and Persian label aligns on one crisp rail.
              textAlign: TextAlign.left,
              textDirection: spec.valueDirection,
              style: BourseText.body(context).copyWith(
                fontFamily: spec.monospace ? 'monospace' : null,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExpandedDetails(BuildContext context) {
    final theme = Theme.of(context);
    final q = widget.quote;
    final d = widget.persianDigits;
    final dayRange = BourseFormat.range(q.low, q.high, persianDigits: d);
    final updatedAt = BourseFormat.tehranTime(q.asOf, persianDigits: d);

    final rows = <_DetailSpecItem>[
      if (dayRange != BourseFormat.dash)
        _DetailSpecItem(
          label: BourseStrings.dayRange,
          value: '$dayRange ${BourseFormat.rialWord}',
          valueDirection: TextDirection.rtl,
          monospace: true,
        ),
      if (q.upperLimit != null && q.upperLimit! > 0)
        _DetailSpecItem(
          label: BourseStrings.upperLimit,
          value: BourseFormat.rial(q.upperLimit, persianDigits: d),
          valueDirection: TextDirection.rtl,
          monospace: true,
        ),
      if (q.lowerLimit != null && q.lowerLimit! > 0)
        _DetailSpecItem(
          label: BourseStrings.lowerLimit,
          value: BourseFormat.rial(q.lowerLimit, persianDigits: d),
          valueDirection: TextDirection.rtl,
          monospace: true,
        ),
      if (q.volume != null && q.volume! > 0)
        _DetailSpecItem(
          label: BourseStrings.volume,
          value: BourseFormat.number(q.volume, persianDigits: d),
          valueDirection: TextDirection.ltr,
          monospace: true,
        ),
      if (_hasNav)
        _DetailSpecItem(
          label: BourseStrings.nav,
          value: BourseFormat.rial(q.nav, persianDigits: d),
          valueDirection: TextDirection.rtl,
          monospace: true,
        ),
      if (q.lastTradeTime != null && q.lastTradeTime!.isNotEmpty)
        _DetailSpecItem(
          label: BourseStrings.lastTradeTime,
          value: d ? BourseFormat.toPersianDigits(q.lastTradeTime!) : q.lastTradeTime!,
          valueDirection: TextDirection.ltr,
          monospace: true,
        ),
      if (updatedAt != BourseFormat.dash)
        _DetailSpecItem(
          label: BourseStrings.updatedAt,
          value: updatedAt,
          valueDirection: TextDirection.ltr,
          monospace: true,
        ),
      if (q.marketLabel != null && q.marketLabel!.isNotEmpty)
        _DetailSpecItem(
          label: BourseStrings.market,
          value: q.marketLabel!,
          valueDirection: TextDirection.rtl,
        ),
      if (q.typeLabel != null && q.typeLabel!.isNotEmpty)
        _DetailSpecItem(
          label: BourseStrings.type,
          value: q.typeLabel!,
          valueDirection: TextDirection.rtl,
        ),
      if (q.sector != null && q.sector!.isNotEmpty)
        _DetailSpecItem(
          label: BourseStrings.sector,
          value: q.sector!,
          valueDirection: TextDirection.rtl,
        ),
    ];

    return Padding(
      key: const Key('bourse_quick_board_details'),
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            decoration: BoxDecoration(
              color: theme.scaffoldBackgroundColor,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: BourseText.borderColor(context)),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (int i = 0; i < rows.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      thickness: 0.7,
                      indent: 12,
                      endIndent: 12,
                      color: BourseText.borderColor(context).withValues(alpha: 0.7),
                    ),
                  _detailRow(context, rows[i]),
                ],
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(
                Icons.info_outline_rounded,
                size: 13,
                color: BourseText.secondaryColor(context),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  BourseStrings.unitNote,
                  style: BourseText.caption(context).copyWith(fontSize: 10.5),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final metrics = _buildMetrics();
    final hasOrderBook = _hasOrderBook;
    final hasSecondary = _hasSecondaryDetails;
    if (metrics.isEmpty && !hasOrderBook && !hasSecondary) {
      return const SizedBox.shrink();
    }

    final hasTappable = widget.onFillPrice != null &&
        (hasOrderBook || metrics.any((m) => m.tapPrice != null));

    return Material(
      key: const Key('bourse_quick_board'),
      color: BourseText.cardColor(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BourseText.cardRadius),
        side: BorderSide(color: BourseText.borderColor(context)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 11, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            // 2-column responsive grid of key metrics (zero clipping on mobile)
            if (metrics.isNotEmpty) _buildMetricsGrid(context, metrics),

            // Top-of-book Buy / Sell strip
            if (hasOrderBook) ...[
              if (metrics.isNotEmpty) const SizedBox(height: 8),
              IntrinsicHeight(
                child: Row(
                  key: const Key('bourse_quick_order_book'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _buildOrderSide(
                        context,
                        key: const Key('bourse_quick_best_bid'),
                        title: BourseStrings.bestBidLabel,
                        emptyLabel: BourseStrings.noBuyer,
                        level: widget.quote.bestBid,
                        tone: AppTokens.positive,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildOrderSide(
                        context,
                        key: const Key('bourse_quick_best_ask'),
                        title: BourseStrings.bestAskLabel,
                        emptyLabel: BourseStrings.noSeller,
                        level: widget.quote.bestAsk,
                        tone: AppTokens.negative,
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // Compact footer row: tap-to-fill hint + expandable "more details" toggle
            if (hasTappable || hasSecondary) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  if (hasTappable)
                    Expanded(
                      child: Text(
                        BourseStrings.tapToFillHint,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: BourseText.caption(context).copyWith(fontSize: 10),
                      ),
                    )
                  else
                    const Spacer(),
                  if (hasSecondary)
                    InkWell(
                      key: const Key('bourse_quick_board_more_toggle'),
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => setState(() => _expanded = !_expanded),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _expanded ? BourseStrings.lessDetails : BourseStrings.moreDetails,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: BourseText.accentColor(context),
                              ),
                            ),
                            const SizedBox(width: 2),
                            Icon(
                              _expanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                              size: 16,
                              color: BourseText.accentColor(context),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],

            if (_expanded && hasSecondary) _buildExpandedDetails(context),
          ],
        ),
      ),
    );
  }
}

class _MetricTileData {
  final Key key;
  final String label;
  final String value;
  final TextDirection valueDirection;
  final String? subLabel;
  final TextDirection subDirection;
  final Color? subColor;
  final num? tapPrice;

  const _MetricTileData({
    required this.key,
    required this.label,
    required this.value,
    this.valueDirection = TextDirection.rtl,
    this.subLabel,
    this.subDirection = TextDirection.ltr,
    this.subColor,
    this.tapPrice,
  });
}

class _DetailSpecItem {
  final String label;
  final String value;
  final TextDirection valueDirection;
  final bool monospace;

  const _DetailSpecItem({
    required this.label,
    required this.value,
    this.valueDirection = TextDirection.rtl,
    this.monospace = false,
  });
}
