import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../core/localization/app_strings.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/crypto_icons.dart';
import '../../../core/utils/format_utils.dart';
import '../../market_events/widgets/market_event_banner.dart';
import '../../settings/services/settings_service.dart';
import '../models/notification_log.dart';
import '../repositories/notification_repository.dart';
import '../utils/history_log_presenter.dart';
import '../widgets/history_group_header.dart';
import '../widgets/social_alert_card.dart';

enum HistoryFilter { all, triggered, suppressed }

class NotificationHistoryPage extends StatefulWidget {
  const NotificationHistoryPage({super.key});

  @override
  State<NotificationHistoryPage> createState() => _NotificationHistoryPageState();
}

class _NotificationHistoryPageState extends State<NotificationHistoryPage>
    with WidgetsBindingObserver {
  HistoryFilter _currentFilter = HistoryFilter.all;
  List<NotificationLog> _logs = [];
  bool _isLoading = true;
  bool _showSearch = false;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  StreamSubscription<List<NotificationLog>>? _logsSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initLogs();
  }

  Future<void> _initLogs() async {
    final repo = context.read<NotificationRepository>();
    _logsSub = repo.watchNotificationLogs().listen((logs) {
      if (mounted) {
        setState(() {
          _logs = logs;
          _isLoading = false;
        });
      }
    });
    await _loadLogs(forceReload: false);
  }

  Future<void> _loadLogs({bool forceReload = true}) async {
    if (!mounted) return;
    if (_logs.isEmpty) {
      setState(() => _isLoading = true);
    }
    final repo = context.read<NotificationRepository>();
    final logs = await repo.getAllLogs(forceReload: forceReload);
    if (mounted) {
      setState(() {
        _logs = logs;
        _isLoading = false;
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadLogs(forceReload: true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _logsSub?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _confirmClearAll(String lang) async {
    final repo = context.read<NotificationRepository>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppStrings.get('confirm_clear_history_title', lang)),
        content: Text(AppStrings.get('confirm_clear_history_body', lang)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(AppStrings.get('cancel', lang)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTokens.negative,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(AppStrings.get('clear_history_btn', lang)),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await repo.clearAllLogs();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppStrings.get('clear_history_success', lang)),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _deleteSingleLog(NotificationLog log, String lang) async {
    final repo = context.read<NotificationRepository>();
    await repo.deleteLog(log.uuid);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppStrings.get('history_deleted_snack', lang)),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final settingsService = context.watch<SettingsService>();
    final settings = settingsService.settings;
    final lang = settings.language;
    final calendarPref = settings.notificationCalendar;
    final hijriOffsetDays = settings.hijriOffsetDays;

    // Present all logs once so search, today summary, and cards share normalized data.
    final presentedLogs = _logs
        .map(
          (log) => HistoryLogPresenter.present(
            log,
            lang: lang,
            persianDigits: settings.usePersianPriceDigits,
          ),
        )
        .toList();

    final now = DateTime.now();
    final todayKey = DateTime(now.year, now.month, now.day);
    final todayCount = presentedLogs.where((vm) {
      final local = vm.log.timestamp.toLocal();
      return DateTime(local.year, local.month, local.day) == todayKey;
    }).length;

    final query = _searchQuery.trim().toLowerCase();
    final filteredVms = presentedLogs.where((vm) {
      if (_currentFilter == HistoryFilter.triggered && vm.isSuppressed) {
        return false;
      }
      if (_currentFilter == HistoryFilter.suppressed && !vm.isSuppressed) {
        return false;
      }
      if (query.isEmpty) return true;
      final haystack = [
        vm.primarySymbol,
        vm.secondaryName,
        vm.exchangeLabel,
        vm.conditionBadge,
        vm.conditionHeadline,
        vm.cleanedNote ?? '',
        vm.log.marketSymbol,
        vm.log.exchangeId,
      ].join(' ').toLowerCase();
      return haystack.contains(query);
    }).toList();

    final groupedLogs = _groupLogsByDay(filteredVms);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: theme.colorScheme.surface,
        elevation: 0,
        title: Row(
          children: [
            Flexible(
              child: Text(
                AppStrings.get('history', lang),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
            if (_logs.isNotEmpty) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  AppStrings.tr('history_summary_today', lang, {
                    'count': lang == 'fa'
                        ? FormatUtils.toPersianDigits(todayCount.toString())
                        : todayCount.toString(),
                  }),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
            ],
          ],
        ),
        actions: [
          IconButton(
            key: const Key('history_search_toggle'),
            tooltip: AppStrings.get('history_search_hint', lang),
            icon: Icon(
              _showSearch ? Icons.search_off_rounded : Icons.search_rounded,
              color: theme.colorScheme.onSurface,
            ),
            onPressed: () {
              setState(() {
                _showSearch = !_showSearch;
                if (!_showSearch) {
                  _searchController.clear();
                  _searchQuery = '';
                }
              });
            },
          ),
          if (_logs.isNotEmpty)
            IconButton(
              key: const Key('history_clear_all_btn'),
              tooltip: AppStrings.get('clear_history_btn', lang),
              icon: Icon(
                Icons.delete_sweep_outlined,
                color: AppTokens.negative.withValues(alpha: 0.85),
              ),
              onPressed: () => _confirmClearAll(lang),
            ),
        ],
      ),
      body: Column(
        children: [
          const MarketEventBanner(),

          if (_showSearch || _searchQuery.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppTokens.space16,
                AppTokens.space8,
                AppTokens.space16,
                0,
              ),
              child: TextField(
                key: const Key('history_search_field'),
                controller: _searchController,
                onChanged: (val) => setState(() => _searchQuery = val),
                decoration: InputDecoration(
                  hintText: AppStrings.get('history_search_hint', lang),
                  prefixIcon: const Icon(Icons.search_rounded, size: 19),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
              ),
            ),

          // Filter Chips at Top
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppTokens.space16,
              vertical: AppTokens.space12,
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildFilterChip(
                    HistoryFilter.all,
                    AppStrings.get('filter_all', lang),
                    presentedLogs.length,
                    lang,
                    theme,
                  ),
                  const SizedBox(width: AppTokens.space8),
                  _buildFilterChip(
                    HistoryFilter.triggered,
                    AppStrings.get('filter_triggered', lang),
                    presentedLogs.where((v) => !v.isSuppressed).length,
                    lang,
                    theme,
                  ),
                  const SizedBox(width: AppTokens.space8),
                  _buildFilterChip(
                    HistoryFilter.suppressed,
                    AppStrings.get('filter_suppressed', lang),
                    presentedLogs.where((v) => v.isSuppressed).length,
                    lang,
                    theme,
                  ),
                ],
              ),
            ),
          ),

          // Log Entries List
          Expanded(
            child: _isLoading
                ? Center(child: CircularProgressIndicator(color: theme.colorScheme.primary))
                : filteredVms.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(AppTokens.space32),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(AppTokens.space24),
                                decoration: BoxDecoration(
                                  color: theme.cardColor,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: theme.dividerColor),
                                ),
                                child: Icon(
                                  Icons.history_toggle_off_rounded,
                                  size: 48,
                                  color: theme.colorScheme.onSurface.withValues(alpha: 0.4),
                                ),
                              ),
                              const SizedBox(height: AppTokens.space16),
                              Text(
                                AppStrings.get('no_history_title', lang),
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  color: theme.colorScheme.onSurface,
                                ),
                              ),
                              const SizedBox(height: AppTokens.space8),
                              Text(
                                AppStrings.get('no_history_desc', lang),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: () => _loadLogs(forceReload: true),
                        color: theme.colorScheme.primary,
                        backgroundColor: theme.colorScheme.surface,
                        child: ListView.builder(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.only(bottom: AppTokens.space24),
                          itemCount: groupedLogs.length,
                          itemBuilder: (context, index) {
                            final group = groupedLogs[index];
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                HistoryGroupHeader(
                                  date: group.date,
                                  lang: lang,
                                  calendarPref: calendarPref,
                                  hijriOffsetDays: hijriOffsetDays,
                                  itemCount: group.items.length,
                                ),
                                ...group.items.map(
                                  (vm) => _buildLogCard(
                                    vm,
                                    theme,
                                    isDark,
                                    lang,
                                    calendarPref,
                                    hijriOffsetDays,
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(
    HistoryFilter filter,
    String label,
    int count,
    String lang,
    ThemeData theme,
  ) {
    final isSelected = _currentFilter == filter;
    final countStr = lang == 'fa' ? FormatUtils.toPersianDigits(count.toString()) : '$count';
    return ChoiceChip(
      key: Key('history_filter_${filter.name}'),
      label: Text('$label ($countStr)'),
      selected: isSelected,
      onSelected: (_) => setState(() => _currentFilter = filter),
      selectedColor: theme.colorScheme.primary.withValues(alpha: 0.15),
      backgroundColor: theme.colorScheme.surfaceContainerHighest,
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: isSelected
            ? theme.colorScheme.primary
            : theme.colorScheme.onSurface.withValues(alpha: 0.72),
      ),
      side: BorderSide(
        color: isSelected ? theme.colorScheme.primary : theme.dividerColor,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    );
  }

  Widget _buildAssetAvatar(HistoryLogViewModel vm, Color statusColor, ThemeData theme) {
    Widget avatar;
    if (vm.isBourse) {
      final shortTicker = vm.primarySymbol.length > 4
          ? vm.primarySymbol.substring(0, 4)
          : vm.primarySymbol;
      avatar = Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              statusColor.withValues(alpha: 0.24),
              theme.colorScheme.primary.withValues(alpha: 0.15),
            ],
          ),
        ),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(3),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            shortTicker,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 11,
              color: theme.colorScheme.onSurface,
            ),
          ),
        ),
      );
    } else {
      avatar = CryptoIcons.buildLogo(vm.logoLookupSymbol, size: 34);
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: statusColor.withValues(alpha: 0.45),
          width: 1.3,
        ),
      ),
      child: avatar,
    );
  }

  String? _resolveLogCurrency(NotificationLog log) {
    final sym = log.marketSymbol.toUpperCase();
    final baseSym = sym.contains('/') ? sym.split('/')[0].trim() : sym;
    if (baseSym == 'TOTAL' ||
        baseSym == 'TOTAL2' ||
        baseSym == 'TOTAL3' ||
        sym.contains('B USD') ||
        sym.contains('/B USD')) {
      return 'B USD';
    }
    if (sym.contains('M USD') || sym.contains('/M USD')) {
      return 'M USD';
    }
    if (baseSym == 'BTC.D' ||
        baseSym == 'USDT.D' ||
        baseSym == 'ETH.D' ||
        baseSym.endsWith('.D') ||
        sym.contains('%')) {
      return '%';
    }
    if (sym.contains('/')) {
      final parts = sym.split('/');
      if (parts.length > 1) return parts[1];
    }
    return null;
  }

  Widget _buildLogCard(
    HistoryLogViewModel vm,
    ThemeData theme,
    bool isDark,
    String lang,
    String calendarPref,
    int hijriOffsetDays,
  ) {
    final log = vm.log;
    final Color statusColor = vm.isSuppressed
        ? AppTokens.warning
        : (vm.isUpward
            ? AppTokens.positive
            : (vm.isDownward ? AppTokens.negative : theme.colorScheme.primary));

    final clockTime = HistoryLogPresenter.formatClockTime(log.timestamp, lang: lang);
    final timeAgo = HistoryLogPresenter.formatTimeAgo(log.timestamp, lang: lang);
    final hasSecondaryVolume = vm.formattedVolumeText != null &&
        vm.formattedVolumeText != vm.formattedTriggeredValue;
    final fallbackScaleCurrency = _resolveLogCurrency(log);
    final usePersianDigits =
        context.read<SettingsService>().settings.usePersianPriceDigits;
    final displayHeroValue = (!vm.isBourse &&
            !vm.isIranDomestic &&
            (log.counterCurrency == null || log.counterCurrency!.isEmpty) &&
            fallbackScaleCurrency != null &&
            !(vm.conditionKind == 'volumeAbove' && log.triggeredPrice <= 0))
        ? FormatUtils.formatPrice(
            log.triggeredPrice,
            currencySymbol: _resolveLogCurrency(log),
            lang: lang,
            persianDigits: usePersianDigits,
          )
        : vm.formattedTriggeredValue;

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.space16,
        vertical: 5,
      ),
      child: Dismissible(
        key: Key('history_dismiss_${log.uuid}'),
        direction: DismissDirection.endToStart,
        background: Container(
          alignment: AlignmentDirectional.centerEnd,
          padding: const EdgeInsets.symmetric(horizontal: AppTokens.space20),
          decoration: BoxDecoration(
            color: AppTokens.negative,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                AppStrings.get('history_delete_log', lang),
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 12.5,
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.delete_outline_rounded, color: Colors.white, size: 22),
            ],
          ),
        ),
        onDismissed: (_) => _deleteSingleLog(log, lang),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            onTap: () => showSocialShareSheet(context, log),
            borderRadius: BorderRadius.circular(16),
            child: Container(
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: statusColor.withValues(alpha: isDark ? 0.30 : 0.22),
                  width: 1.0,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.16 : 0.04),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Side Directional Accent Bar (Bento Timeline signature)
                    Container(
                      width: 4,
                      decoration: BoxDecoration(
                        color: statusColor,
                        borderRadius: const BorderRadiusDirectional.only(
                          topStart: Radius.circular(16),
                          bottomStart: Radius.circular(16),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 11, 12, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // 1. Two-Sided Hero Row: Avatar + Symbol/Market on Start | Triggered Price + Move % Pill on End
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                _buildAssetAvatar(vm, statusColor, theme),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        spacing: 5,
                                        runSpacing: 3,
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            vm.primarySymbol,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 14.5,
                                              color: theme.colorScheme.onSurface,
                                            ),
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                            decoration: BoxDecoration(
                                              color: theme.colorScheme.surfaceContainerHighest,
                                              borderRadius: BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              vm.exchangeLabel,
                                              style: TextStyle(
                                                color: theme.colorScheme.primary,
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                            decoration: BoxDecoration(
                                              color: statusColor.withValues(alpha: 0.12),
                                              borderRadius: BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              vm.conditionBadge,
                                              style: TextStyle(
                                                color: statusColor,
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (vm.secondaryName.isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          vm.secondaryName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w500,
                                            color: theme.colorScheme.onSurface.withValues(alpha: 0.56),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        displayHeroValue,
                                        style: TextStyle(
                                          fontSize: 15.5,
                                          fontFamily: 'monospace',
                                          fontWeight: FontWeight.w900,
                                          color: statusColor,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    if (vm.formattedMovePercent != null)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: statusColor.withValues(alpha: 0.13),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          vm.formattedMovePercent!,
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                            fontFamily: 'monospace',
                                            color: statusColor,
                                          ),
                                        ),
                                      )
                                    else
                                      Text(
                                        '$clockTime · $timeAgo',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontFamily: 'monospace',
                                          color: theme.colorScheme.onSurface.withValues(alpha: 0.52),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),

                            const SizedBox(height: 8),

                            // 2. Clean Flat Condition & Metrics Line (no nested gray box clutter)
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(top: 1.5),
                                  child: Icon(
                                    vm.isSuppressed
                                        ? Icons.shield_outlined
                                        : (vm.isUpward
                                            ? Icons.trending_up_rounded
                                            : (vm.isDownward
                                                ? Icons.trending_down_rounded
                                                : Icons.notifications_active_rounded)),
                                    size: 13.5,
                                    color: statusColor,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    vm.conditionHeadline,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: theme.colorScheme.onSurface.withValues(alpha: 0.84),
                                    ),
                                  ),
                                ),
                              ],
                            ),

                            if (vm.formattedPreviousPrice != null ||
                                vm.formattedTargetText != null ||
                                hasSecondaryVolume) ...[
                              const SizedBox(height: 5),
                              Wrap(
                                spacing: 12,
                                runSpacing: 3,
                                children: [
                                  if (vm.formattedTargetText != null)
                                    _buildMetricRef(
                                      AppStrings.get('history_target_label', lang),
                                      vm.formattedTargetText!,
                                      theme,
                                    ),
                                  if (vm.formattedPreviousPrice != null)
                                    _buildMetricRef(
                                      AppStrings.get('history_previous_price', lang),
                                      vm.formattedPreviousPrice!,
                                      theme,
                                    ),
                                  if (hasSecondaryVolume)
                                    _buildMetricRef(
                                      AppStrings.get('history_volume_label', lang),
                                      vm.formattedVolumeText!,
                                      theme,
                                    ),
                                ],
                              ),
                            ],

                            // 3. Pinned Strategy Note Chip (only when present)
                            if (vm.hasNote) ...[
                              const SizedBox(height: 7),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.primary.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.edit_note_rounded,
                                      size: 15,
                                      color: theme.colorScheme.primary,
                                    ),
                                    const SizedBox(width: 5),
                                    Expanded(
                                      child: Text(
                                        vm.cleanedNote!,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: theme.colorScheme.primary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],

                            // 4. Compact Action Footer: Timestamp + Status on Start | Share Card + Copy + Delete on End
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 6,
                                        height: 6,
                                        decoration: BoxDecoration(
                                          color: statusColor,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 5),
                                      Flexible(
                                        child: Text(
                                          '${vm.isSuppressed ? AppStrings.get('filter_suppressed', lang) : AppStrings.get('filter_triggered', lang)} · $clockTime ($timeAgo)',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                            color: theme.colorScheme.onSurface.withValues(alpha: 0.50),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    InkWell(
                                      onTap: () => showSocialShareSheet(context, log),
                                      borderRadius: BorderRadius.circular(8),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: theme.colorScheme.primary.withValues(alpha: 0.11),
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.image_outlined,
                                              size: 13,
                                              color: theme.colorScheme.primary,
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              AppStrings.get('history_share_card', lang),
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w700,
                                                color: theme.colorScheme.primary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    InkWell(
                                      onTap: () {
                                        final textToCopy = HistoryLogPresenter.buildShareCaption(
                                          vm,
                                          cardLang: lang,
                                          calendarPref: calendarPref,
                                          hijriOffsetDays: hijriOffsetDays,
                                        );
                                        Clipboard.setData(ClipboardData(text: textToCopy));
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(
                                            content: Text(AppStrings.get('history_copied', lang)),
                                            duration: const Duration(seconds: 2),
                                            behavior: SnackBarBehavior.floating,
                                          ),
                                        );
                                      },
                                      borderRadius: BorderRadius.circular(8),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.copy_rounded,
                                              size: 12.5,
                                              color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
                                            ),
                                            const SizedBox(width: 3),
                                            Text(
                                              AppStrings.get('history_copy', lang),
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w600,
                                                color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 2),
                                    InkWell(
                                      onTap: () => _deleteSingleLog(log, lang),
                                      borderRadius: BorderRadius.circular(8),
                                      child: Padding(
                                        padding: const EdgeInsets.all(4),
                                        child: Icon(
                                          Icons.delete_outline_rounded,
                                          size: 15,
                                          color: theme.colorScheme.onSurface.withValues(alpha: 0.4),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMetricRef(String label, String value, ThemeData theme) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label: ',
          style: TextStyle(
            fontSize: 10.5,
            color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 10.5,
            fontFamily: 'monospace',
            fontWeight: FontWeight.w700,
            color: theme.colorScheme.onSurface.withValues(alpha: 0.8),
          ),
        ),
      ],
    );
  }

  List<_GroupedLogItem> _groupLogsByDay(List<HistoryLogViewModel> vms) {
    final Map<String, List<HistoryLogViewModel>> map = {};
    for (final vm in vms) {
      final local = vm.log.timestamp.toLocal();
      final key = '${local.year}-${local.month}-${local.day}';
      map.putIfAbsent(key, () => []).add(vm);
    }

    final groups = <_GroupedLogItem>[];
    for (final entry in map.entries) {
      final firstLocal = entry.value.first.log.timestamp.toLocal();
      groups.add(_GroupedLogItem(
        date: DateTime(firstLocal.year, firstLocal.month, firstLocal.day),
        items: entry.value,
      ));
    }
    return groups;
  }
}

class _GroupedLogItem {
  final DateTime date;
  final List<HistoryLogViewModel> items;

  _GroupedLogItem({required this.date, required this.items});
}
