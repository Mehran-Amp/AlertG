import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'package:provider/provider.dart';

import '../../../core/config.dart';
import '../../../core/localization/app_strings.dart';
import '../../../core/utils/app_lifecycle_helper.dart';
import '../../settings/models/app_settings.dart';
import '../../settings/services/settings_service.dart';
import '../models/market_event.dart';
import '../services/event_reminder_service.dart';
import '../services/market_events_service.dart';
import '../utils/event_schedule_formatter.dart';

/// Full English 1:1 Square Branded Social Share Card for Market Events & Catalysts
/// Engineered with fixed 440x440 canvas and TextScaler.noScaling to guarantee ZERO pixel overflow.
class SocialEventCard1x1 extends StatelessWidget {
  final MarketEvent event;
  final GlobalKey? repaintKey;

  const SocialEventCard1x1({
    super.key,
    required this.event,
    this.repaintKey,
  });

  @override
  Widget build(BuildContext context) {
    final primaryAccent = event.categoryColor;

    final canvasWidget = MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.noScaling,
      ),
      child: Container(
        width: 440,
        height: 440,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF0F172A), // Slate Navy
              Color(0xFF0A0F1D), // Dark Blue Obsidian
              Color(0xFF030712), // Deepest Onyx Black
            ],
          ),
          border: Border.all(
            color: primaryAccent.withValues(alpha: 0.55),
            width: 2.0,
          ),
          boxShadow: [
            BoxShadow(
              color: primaryAccent.withValues(alpha: 0.25),
              blurRadius: 36,
              spreadRadius: 2,
            ),
            const BoxShadow(
              color: Colors.black,
              blurRadius: 24,
              offset: Offset(0, 12),
            ),
          ],
        ),
        child: Stack(
          children: [
            // Top right ambient radial glow
            Positioned(
              top: -60,
              right: -60,
              child: Container(
                width: 180,
                height: 180,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      primaryAccent.withValues(alpha: 0.22),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),

            // Content column
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 1. Top Header Bar
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: primaryAccent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: primaryAccent.withValues(alpha: 0.35),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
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
                            const Text(
                              'ANI PriceAlert',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 13,
                                letterSpacing: 0.5,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: const Text(
                                'EVENT RADAR',
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 8.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                          decoration: BoxDecoration(
                            color: primaryAccent,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Text(
                            'MARKET CATALYST',
                            style: TextStyle(
                              color: Colors.black,
                              fontSize: 9,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // 2. Event Category Badge & Market Scope
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: primaryAccent.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: primaryAccent.withValues(alpha: 0.6)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(event.categoryEmoji, style: const TextStyle(fontSize: 14)),
                            const SizedBox(width: 5),
                            Text(
                              event.categoryLabel,
                              style: TextStyle(
                                color: primaryAccent,
                                fontWeight: FontWeight.w900,
                                fontSize: 11,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          event.market,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEF4444).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.4)),
                        ),
                        child: const Text(
                          'HIGH IMPACT',
                          style: TextStyle(
                            color: Color(0xFFEF4444),
                            fontSize: 9,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                    ],
                  ),

                  // 3. Main Hero Card: Title & Scheduled Time
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E293B).withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: primaryAccent.withValues(alpha: 0.35),
                        width: 1.2,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          event.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                            height: 1.25,
                            letterSpacing: 0.2,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Icon(Icons.access_time_rounded, size: 14, color: primaryAccent),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                EventScheduleFormatter.formatLocalCardTime(event),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: primaryAccent,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  // 4. Summary Quote Callout
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: primaryAccent.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: primaryAccent.withValues(alpha: 0.25),
                        width: 0.8,
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.format_quote_rounded,
                          size: 16,
                          color: primaryAccent,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            event.summary,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontStyle: FontStyle.italic,
                              fontWeight: FontWeight.w500,
                              color: Colors.white.withValues(alpha: 0.95),
                              height: 1.3,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // 5. Store Badges (Google Play, App Store & Telegram Bot)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E293B).withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Track Market Events on ANI PriceAlert & Telegram Bot:',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white.withValues(alpha: 0.65),
                                  letterSpacing: 0.3,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),

                        Row(
                          children: [
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4.5),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.06),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: Colors.white12),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(Icons.play_arrow_rounded, size: 14, color: Colors.greenAccent[400]),
                                    const SizedBox(width: 3),
                                    const Flexible(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          'Google Play',
                                          maxLines: 1,
                                          style: TextStyle(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w800,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 5),

                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4.5),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.06),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: Colors.white12),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(Icons.apple_rounded, size: 14, color: Colors.white.withValues(alpha: 0.95)),
                                    const SizedBox(width: 3),
                                    const Flexible(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          'App Store',
                                          maxLines: 1,
                                          style: TextStyle(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w800,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 5),

                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4.5),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF38BDF8).withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: const Color(0xFF38BDF8).withValues(alpha: 0.35),
                                  ),
                                ),
                                child: const Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(Icons.send_rounded, size: 12, color: Color(0xFF38BDF8)),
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
                                            color: Color(0xFF38BDF8),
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
                        const SizedBox(height: 5),

                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Expanded(
                              child: Text(
                                'ANI PriceAlert Verified Market Radar',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 8.5,
                                  fontFamily: 'monospace',
                                  color: Colors.white54,
                                ),
                              ),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 4,
                                  height: 4,
                                  decoration: BoxDecoration(
                                    color: primaryAccent,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'Zero Delay Engine',
                                  style: TextStyle(
                                    fontSize: 8.5,
                                    fontWeight: FontWeight.bold,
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
    );

    if (repaintKey != null) {
      return RepaintBoundary(
        key: repaintKey,
        child: canvasWidget,
      );
    }
    return AspectRatio(
      aspectRatio: 1.0,
      child: FittedBox(
        fit: BoxFit.contain,
        alignment: Alignment.center,
        child: canvasWidget,
      ),
    );
  }
}

/// Bottom sheet modal to preview 1:1 event image card and invoke native Share Image
void showEventSocialShareSheet(BuildContext context, MarketEvent event) {
  final GlobalKey repaintKey = GlobalKey();
  final lang = Provider.of<SettingsService?>(context, listen: false)?.settings.language ?? 'en';
  final isRtl = AppStrings.isRtl(lang);

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF0F172A),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) {
      return Directionality(
        textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          const Icon(Icons.share_rounded, color: Color(0xFF38BDF8), size: 20),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              AppStrings.get('events_share_card_title', lang),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: Colors.grey, size: 22),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                Center(
                  child: SizedBox(
                    width: 320,
                    height: 320,
                    child: AspectRatio(
                      aspectRatio: 1.0,
                      child: FittedBox(
                        fit: BoxFit.contain,
                        child: SocialEventCard1x1(
                          event: event,
                          repaintKey: repaintKey,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF38BDF8),
                      foregroundColor: const Color(0xFF0F172A),
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 3,
                    ),
                    icon: const Icon(Icons.share_rounded, size: 18),
                    label: Text(
                      AppStrings.get('events_share_image_btn', lang),
                      style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 14,
                        letterSpacing: 0.3,
                      ),
                    ),
                    onPressed: () async {
                      try {
                        final boundary =
                            repaintKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
                        if (boundary == null) return;
                        final image = await boundary.toImage(pixelRatio: 2.5);
                        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
                        if (byteData == null) return;
                        final bytes = byteData.buffer.asUint8List();

                        final dir = await getTemporaryDirectory();
                        final file = File('${dir.path}/event_${event.id}.png');
                        await file.writeAsBytes(bytes, flush: true);

                        final shareText =
                            '🚨 [MARKET CATALYST] ${event.title}\n'
                            'Category: ${event.category.toUpperCase()} (${event.market})\n'
                            'Time: ${EventScheduleFormatter.formatLocalCardTime(event)}\n'
                            '${event.summary}\n'
                            '⚡ Real-time alerts on Telegram: ${AppConfig.telegramBotUsername}';

                        final shared = await AppLifecycleHelper.shareAlertImage(file.path, shareText);
                        if (!shared) {
                          Clipboard.setData(ClipboardData(text: shareText));
                        }

                        if (context.mounted) {
                          Navigator.pop(ctx);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('🚀 ${AppStrings.get('events_sharing_snack', lang)}'),
                              backgroundColor: const Color(0xFF10B981),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        }
                      } catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Error: $e'),
                              backgroundColor: Colors.redAccent,
                            ),
                          );
                        }
                      }
                    },
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// Displays full chronological modal sheet containing upcoming live market events
/// formatted in the user's selected calendar, with live refresh, category filters,
/// Forecast/Previous metrics, Remind Me, and Share Image buttons.
void showMarketEventsListModalSheet(BuildContext context, [List<MarketEvent>? initialEvents]) {
  EventReminderService.instance.init();
  final settingsService = Provider.of<SettingsService?>(context, listen: false);
  final initialSettings = settingsService?.settings ?? const AppSettings();
  MarketEventsService.instance.ensureFreshForLanguage(
    initialSettings.language,
    includeIran: initialSettings.showIranMarkets,
  );

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _MarketEventsListSheetBody(
      initialEvents: initialEvents,
      settingsService: settingsService,
    ),
  );
}

class _MarketEventsListSheetBody extends StatefulWidget {
  final List<MarketEvent>? initialEvents;
  final SettingsService? settingsService;

  const _MarketEventsListSheetBody({
    required this.initialEvents,
    required this.settingsService,
  });

  @override
  State<_MarketEventsListSheetBody> createState() => _MarketEventsListSheetBodyState();
}

class _MarketEventsListSheetBodyState extends State<_MarketEventsListSheetBody> {
  String _selectedCategory = 'all';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final settings = widget.settingsService?.settings ?? const AppSettings();
    final lang = settings.language;
    final isRtl = AppStrings.isRtl(lang);

    return Directionality(
      textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
      child: AnimatedBuilder(
        animation: MarketEventsService.instance,
        builder: (context, _) {
          final service = MarketEventsService.instance;
          final showIran = settings.showIranEvents;
          final activeCategory = (!showIran && _selectedCategory == 'iran')
              ? 'all'
              : _selectedCategory;
          final liveList = service.getFilteredEvents(settings);
          final rawFallback = (widget.initialEvents ?? const <MarketEvent>[])
              .where((e) => e.category != 'iran' || showIran)
              .toList();
          final allEvents = liveList.isNotEmpty ? liveList : rawFallback;
          final visibleEvents = activeCategory == 'all'
              ? allEvents
              : allEvents.where((e) => e.category == activeCategory).toList();

          final categories = <(String, String)>[
            ('all', AppStrings.get('events_cat_all', lang)),
            ('macro', AppStrings.get('events_cat_macro', lang)),
            ('crypto', AppStrings.get('events_cat_crypto', lang)),
            if (showIran)
              ('iran', AppStrings.get('events_cat_iran', lang)),
            ('energy', AppStrings.get('events_cat_energy', lang)),
            ('stocks', AppStrings.get('events_cat_stocks', lang)),
          ];

          return Container(
            height: MediaQuery.of(context).size.height * 0.80,
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF0F172A) : Colors.white,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border.all(
                color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                width: 1.4,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.35),
                  blurRadius: 24,
                  offset: const Offset(0, -6),
                ),
              ],
            ),
            child: Column(
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 38,
                  height: 4.5,
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(height: 12),

                // Header Row
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: const Color(0xFF6366F1).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        alignment: Alignment.center,
                        child: const Icon(Icons.event_note_rounded, color: Color(0xFF6366F1), size: 21),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              AppStrings.get('events_sheet_title', lang),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: isDark ? Colors.white : const Color(0xFF0F172A),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              service.hasLiveEvents
                                  ? AppStrings.get('events_live_subtitle', lang)
                                  : AppStrings.get('events_ordered_subtitle', lang),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (service.isLoading)
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 10),
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      else
                        IconButton(
                          key: const Key('market_events_refresh_btn'),
                          tooltip: AppStrings.get('events_refresh_tooltip', lang),
                          icon: Icon(
                            Icons.refresh_rounded,
                            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569),
                            size: 21,
                          ),
                          onPressed: () => service.fetchEvents(
                            lang: lang,
                            includeIran: showIran,
                            forceRefresh: true,
                          ),
                        ),
                      IconButton(
                        icon: Icon(
                          Icons.close_rounded,
                          color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                          size: 22,
                        ),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                ),

                // Category filter chips
                const SizedBox(height: 10),
                SizedBox(
                  height: 34,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    scrollDirection: Axis.horizontal,
                    itemCount: categories.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (context, idx) {
                      final (code, label) = categories[idx];
                      final isSelected = activeCategory == code;
                      final chipColor = code == 'iran'
                          ? const Color(0xFFD97706)
                          : const Color(0xFF6366F1);
                      return InkWell(
                        key: Key('events_filter_chip_$code'),
                        onTap: () {
                          setState(() => _selectedCategory = code);
                          if (code == 'iran' && service.loadedIncludeIran != true) {
                            service.ensureFreshForLanguage(lang, includeIran: true);
                          }
                        },
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? chipColor
                                : (isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9)),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isSelected
                                  ? chipColor
                                  : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            label,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                              color: isSelected
                                  ? Colors.white
                                  : (isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155)),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),
                Divider(height: 1, color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),

                // Chronological Events List
                Expanded(
                  child: visibleEvents.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              AppStrings.get('events_empty_category', lang),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                              ),
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.all(16),
                          itemCount: visibleEvents.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 12),
                          itemBuilder: (context, index) {
                            final ev = visibleEvents[index];
                            final accent = ev.categoryColor;
                            final formattedSchedule = EventScheduleFormatter.formatFullDateTime(ev, settings);
                            final countdown = EventScheduleFormatter.formatCountdown(ev, settings);

                            return Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: accent.withValues(alpha: 0.35),
                                  width: 1.1,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // Top Row: Category + Countdown Pill
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: accent.withValues(alpha: 0.15),
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(color: accent.withValues(alpha: 0.4), width: 0.8),
                                        ),
                                        child: Text(
                                          '${ev.categoryEmoji} ${ev.categoryLabel}',
                                          style: TextStyle(
                                            color: accent,
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                      if (ev.symbol.isNotEmpty) ...[
                                        const SizedBox(width: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: isDark ? const Color(0xFF0F172A) : const Color(0xFFE2E8F0),
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            ev.symbol,
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w700,
                                              color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155),
                                            ),
                                          ),
                                        ),
                                      ],
                                      if (countdown != null) ...[
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Align(
                                            alignment: AlignmentDirectional.centerEnd,
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                              decoration: BoxDecoration(
                                                color: accent.withValues(alpha: 0.14),
                                                borderRadius: BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                countdown,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w700,
                                                  color: accent,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 8),

                                  // Calendar-formatted Date & Local Time Row + optional Source label
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.access_time_rounded,
                                        size: 13,
                                        color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                                      ),
                                      const SizedBox(width: 5),
                                      Expanded(
                                        child: Text(
                                          formattedSchedule,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155),
                                          ),
                                        ),
                                      ),
                                      if (ev.source != null && ev.source!.isNotEmpty) ...[
                                        const SizedBox(width: 8),
                                        Text(
                                          (ev.source == 'Roshdeto' && lang == 'fa')
                                              ? 'رشدتو'
                                              : ev.source!,
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                            color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 8),

                                  // Title & Summary (Iran economic calendar stays original Persian with RTL direction)
                                  if (ev.category == 'iran')
                                    Directionality(
                                      textDirection: TextDirection.rtl,
                                      child: SizedBox(
                                        width: double.infinity,
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              ev.title,
                                              textAlign: TextAlign.start,
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.bold,
                                                color: isDark ? Colors.white : const Color(0xFF0F172A),
                                                height: 1.35,
                                              ),
                                            ),
                                            const SizedBox(height: 5),
                                            Text(
                                              ev.summary,
                                              textAlign: TextAlign.start,
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569),
                                                height: 1.45,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    )
                                  else ...[
                                    Text(
                                      ev.title,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.bold,
                                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                                        height: 1.35,
                                      ),
                                    ),
                                    const SizedBox(height: 5),
                                    Text(
                                      ev.summary,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569),
                                        height: 1.45,
                                      ),
                                    ),
                                  ],

                                  // Forecast & Previous metrics (when available from live feeds)
                                  if (ev.forecast != null || ev.previous != null) ...[
                                    const SizedBox(height: 10),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      children: [
                                        if (ev.forecast != null)
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: isDark ? const Color(0xFF0F172A) : const Color(0xFFE2E8F0),
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              AppStrings.tr('events_forecast_label', lang, {'val': ev.forecast!}),
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w700,
                                                color: isDark ? const Color(0xFF38BDF8) : const Color(0xFF0369A1),
                                              ),
                                            ),
                                          ),
                                        if (ev.previous != null)
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: isDark ? const Color(0xFF0F172A) : const Color(0xFFE2E8F0),
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              AppStrings.tr('events_previous_label', lang, {'val': ev.previous!}),
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w600,
                                                color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                  const SizedBox(height: 12),

                                  // Action Buttons: Remind Me & Share
                                  ValueListenableBuilder<Set<String>>(
                                    valueListenable: EventReminderService.instance.activeRemindersNotifier,
                                    builder: (context, activeIds, _) {
                                      final isReminded = activeIds.contains(ev.id);
                                      return Row(
                                        children: [
                                          Expanded(
                                            child: ElevatedButton.icon(
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor: isReminded
                                                    ? const Color(0xFF10B981).withValues(alpha: 0.18)
                                                    : const Color(0xFF0284C7).withValues(alpha: 0.15),
                                                foregroundColor: isReminded
                                                    ? const Color(0xFF10B981)
                                                    : const Color(0xFF38BDF8),
                                                elevation: 0,
                                                padding: const EdgeInsets.symmetric(vertical: 8),
                                                shape: RoundedRectangleBorder(
                                                  borderRadius: BorderRadius.circular(10),
                                                  side: BorderSide(
                                                    color: isReminded
                                                        ? const Color(0xFF10B981)
                                                        : const Color(0xFF0284C7),
                                                    width: 0.8,
                                                  ),
                                                ),
                                              ),
                                              icon: Icon(
                                                isReminded
                                                    ? Icons.check_circle_rounded
                                                    : Icons.notifications_active_rounded,
                                                size: 15,
                                              ),
                                              label: Text(
                                                isReminded
                                                    ? AppStrings.get('events_reminder_active', lang)
                                                    : AppStrings.get('events_remind_30m', lang),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                              onPressed: () {
                                                EventReminderService.instance.toggleReminder(context, ev);
                                              },
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: ElevatedButton.icon(
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor: accent.withValues(alpha: 0.15),
                                                foregroundColor: accent,
                                                elevation: 0,
                                                padding: const EdgeInsets.symmetric(vertical: 8),
                                                shape: RoundedRectangleBorder(
                                                  borderRadius: BorderRadius.circular(10),
                                                  side: BorderSide(color: accent.withValues(alpha: 0.4), width: 0.8),
                                                ),
                                              ),
                                              icon: const Icon(Icons.image_rounded, size: 15),
                                              label: Text(
                                                AppStrings.get('events_share_btn', lang),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                              onPressed: () {
                                                Navigator.pop(context);
                                                showEventSocialShareSheet(context, ev);
                                              },
                                            ),
                                          ),
                                        ],
                                      );
                                    },
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
