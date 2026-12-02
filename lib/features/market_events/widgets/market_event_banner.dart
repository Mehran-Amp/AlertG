import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:provider/provider.dart';

import '../../settings/models/app_settings.dart';
import '../../settings/services/settings_service.dart';
import '../models/market_event.dart';
import '../services/market_events_service.dart';
import '../utils/event_schedule_formatter.dart';
import 'social_event_card.dart';

/// Full-Width TV Breaking News Continuous Marquee Ticker Banner.
/// Features:
/// - Automatically syncs live events from backend for the active user language
/// - Constant, smooth pixel-per-second scrolling regardless of event count
/// - Tapping anywhere on the banner opens the full Market Catalysts & Events modal sheet
class MarketEventBanner extends StatefulWidget {
  const MarketEventBanner({super.key});

  @override
  State<MarketEventBanner> createState() => _MarketEventBannerState();
}

class _MarketEventBannerState extends State<MarketEventBanner> {
  String? _lastRequestedLang;
  bool? _lastRequestedIncludeIran;

  void _ensureEventsLoadedFor(String lang, bool includeIran) {
    final effectiveIran = includeIran || lang == 'fa';
    if (_lastRequestedLang == lang &&
        _lastRequestedIncludeIran == effectiveIran &&
        MarketEventsService.instance.loadedLang == lang &&
        MarketEventsService.instance.loadedIncludeIran == effectiveIran) {
      return;
    }
    _lastRequestedLang = lang;
    _lastRequestedIncludeIran = effectiveIran;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      MarketEventsService.instance.ensureFreshForLanguage(
        lang,
        includeIran: effectiveIran,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final settingsService = context.watch<SettingsService>();
    final settings = settingsService.settings;

    if (!settings.showMarketEventsBanner) {
      return const SizedBox.shrink();
    }

    _ensureEventsLoadedFor(settings.language, settings.showIranMarkets);

    return AnimatedBuilder(
      animation: MarketEventsService.instance,
      builder: (context, _) {
        final filtered = MarketEventsService.instance.getFilteredEvents(settings);
        if (filtered.isEmpty) {
          return const SizedBox.shrink();
        }

        final theme = Theme.of(context);
        final primaryAccent = filtered.first.categoryColor;

        return Material(
          color: theme.colorScheme.surface,
          child: InkWell(
            key: const Key('market_event_banner_open_sheet'),
            onTap: () => showMarketEventsListModalSheet(context, filtered),
            child: Container(
              height: 36,
              width: double.infinity,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: primaryAccent.withValues(alpha: 0.35),
                    width: 1.0,
                  ),
                ),
              ),
              child: IgnorePointer(
                child: _ContinuousMarqueeStream(
                  events: filtered,
                  settings: settings,
                  theme: theme,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Frame-driven marquee that advances at a strictly constant logical pixel speed
/// and loops seamlessly without pauses or speed spikes when the event count changes.
class _ContinuousMarqueeStream extends StatefulWidget {
  final List<MarketEvent> events;
  final AppSettings settings;
  final ThemeData theme;

  const _ContinuousMarqueeStream({
    required this.events,
    required this.settings,
    required this.theme,
  });

  @override
  State<_ContinuousMarqueeStream> createState() => _ContinuousMarqueeStreamState();
}

class _ContinuousMarqueeStreamState extends State<_ContinuousMarqueeStream>
    with SingleTickerProviderStateMixin {
  /// Constant calm reading velocity in logical pixels per second.
  static const double _pixelsPerSecond = 34.0;

  late final ScrollController _scrollController;
  late final Ticker _ticker;
  final GlobalKey _firstCycleKey = GlobalKey();
  Duration? _lastElapsed;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    _ticker = createTicker(_onTick)..start();
  }

  void _onTick(Duration elapsed) {
    if (!mounted || !_scrollController.hasClients) {
      _lastElapsed = elapsed;
      return;
    }

    final prev = _lastElapsed;
    _lastElapsed = elapsed;
    if (prev == null) return;

    final dtSec = (elapsed - prev).inMicroseconds / 1000000.0;
    if (dtSec <= 0) return;

    // Cap per-frame delta so app resume or transient jank never causes a sudden jump.
    final safeDt = dtSec > 0.05 ? 0.05 : dtSec;

    final position = _scrollController.position;
    final maxScroll = position.maxScrollExtent;
    if (maxScroll <= 0) return;

    double next = position.pixels + (_pixelsPerSecond * safeDt);

    final cycleBox = _firstCycleKey.currentContext?.findRenderObject() as RenderBox?;
    final cycleWidth = (cycleBox != null && cycleBox.hasSize) ? cycleBox.size.width : 0.0;

    if (cycleWidth > 0 && cycleWidth <= maxScroll) {
      while (next >= cycleWidth) {
        next -= cycleWidth;
      }
    } else if (next >= maxScroll) {
      next = 0.0;
    }

    _scrollController.jumpTo(next.clamp(0.0, maxScroll));
  }

  @override
  void dispose() {
    _ticker.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Widget _buildCycleRow({Key? key}) {
    return Row(
      key: key,
      mainAxisSize: MainAxisSize.min,
      children: widget.events.map((event) {
        final accent = event.categoryColor;
        final timeLabel = EventScheduleFormatter.formatCompactBanner(event, widget.settings);
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('🔴 ', style: TextStyle(fontSize: 8)),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(3),
                  border: Border.all(color: accent.withValues(alpha: 0.4), width: 0.6),
                ),
                child: Text(
                  '${event.categoryEmoji} ${event.categoryLabel}',
                  style: TextStyle(
                    color: accent,
                    fontSize: 9,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '${event.title} • $timeLabel',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: widget.theme.colorScheme.onSurface.withValues(alpha: 0.95),
                ),
              ),
              const SizedBox(width: 14),
              Text(
                '❖',
                style: TextStyle(
                  fontSize: 10,
                  color: widget.theme.colorScheme.onSurface.withValues(alpha: 0.3),
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repeatCount = widget.events.length == 1
        ? 6
        : (widget.events.length == 2 ? 4 : 2);

    return SingleChildScrollView(
      controller: _scrollController,
      scrollDirection: Axis.horizontal,
      physics: const NeverScrollableScrollPhysics(),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (int i = 0; i < repeatCount; i++)
            _buildCycleRow(key: i == 0 ? _firstCycleKey : null),
        ],
      ),
    );
  }
}
