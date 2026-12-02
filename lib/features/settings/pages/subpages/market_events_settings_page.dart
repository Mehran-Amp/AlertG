import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../../core/localization/app_strings.dart';
import '../../services/settings_service.dart';
import '../../widgets/settings_group_widgets.dart';

/// Dedicated sub-page for Market Catalysts Radar banner, notifications, and target markets.
class MarketEventsSettingsPage extends StatelessWidget {
  const MarketEventsSettingsPage({super.key});

  static const Color _accent = Color(0xFF6366F1);
  static const Color _iranAccent = Color(0xFFD97706);

  Widget _buildCategoryChip({
    Key? chipKey,
    required String label,
    required IconData icon,
    required bool isSelected,
    required ThemeData theme,
    required VoidCallback onTap,
    Color accentColor = _accent,
  }) {
    return InkWell(
      key: chipKey,
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: isSelected
              ? accentColor.withValues(alpha: 0.16)
              : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? accentColor : theme.dividerColor,
            width: isSelected ? 1.3 : 0.9,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isSelected ? Icons.check_circle_rounded : icon,
              size: 15,
              color: isSelected ? accentColor : theme.colorScheme.onSurface.withValues(alpha: 0.5),
            ),
            const SizedBox(width: 7),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected
                    ? theme.colorScheme.onSurface
                    : theme.colorScheme.onSurface.withValues(alpha: 0.72),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settingsService = context.watch<SettingsService>();
    final settings = settingsService.settings;
    final lang = settings.language;
    final theme = Theme.of(context);

    return SettingsSubPageScaffold(
      title: AppStrings.get('radar_page_title', lang),
      lang: lang,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
        children: [
          SettingsSectionTitle(title: AppStrings.get('settings_display_notif_section', lang)),
          SettingsCardGroup(
            children: [
              SettingsSwitchRow(
                switchKey: const Key('radar_banner_switch'),
                icon: Icons.view_stream_rounded,
                iconColor: _accent,
                title: AppStrings.get('radar_banner_title', lang),
                subtitle: AppStrings.get('radar_banner_desc', lang),
                value: settings.showMarketEventsBanner,
                onChanged: (val) => settingsService.updateSettings(
                  settings.copyWith(showMarketEventsBanner: val),
                ),
              ),
              SettingsSwitchRow(
                switchKey: const Key('radar_notif_switch'),
                icon: Icons.notifications_active_rounded,
                iconColor: _accent,
                title: AppStrings.get('radar_push_title', lang),
                subtitle: AppStrings.get('radar_push_desc', lang),
                value: settings.eventsNotificationEnabled,
                onChanged: (val) async {
                  await settingsService.updateSettings(
                    settings.copyWith(eventsNotificationEnabled: val),
                  );
                  settingsService.syncMarketEventsPreferencesToServer();
                },
              ),
            ],
          ),

          const SizedBox(height: 22),
          SettingsSectionTitle(title: AppStrings.get('radar_categories_section', lang)),
          Material(
            color: theme.colorScheme.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: theme.dividerColor.withValues(alpha: 0.85)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _buildCategoryChip(
                    label: AppStrings.get('radar_cat_crypto_title', lang),
                    icon: Icons.currency_bitcoin_rounded,
                    isSelected: settings.eventsCryptoEnabled,
                    theme: theme,
                    onTap: () async {
                      await settingsService.updateSettings(
                        settings.copyWith(eventsCryptoEnabled: !settings.eventsCryptoEnabled),
                      );
                      settingsService.syncMarketEventsPreferencesToServer();
                    },
                  ),
                  _buildCategoryChip(
                    label: AppStrings.get('radar_cat_macro_title', lang),
                    icon: Icons.public_rounded,
                    isSelected: settings.eventsMacroEnabled,
                    theme: theme,
                    onTap: () async {
                      await settingsService.updateSettings(
                        settings.copyWith(eventsMacroEnabled: !settings.eventsMacroEnabled),
                      );
                      settingsService.syncMarketEventsPreferencesToServer();
                    },
                  ),
                  _buildCategoryChip(
                    label: AppStrings.get('radar_cat_energy_title', lang),
                    icon: Icons.local_gas_station_rounded,
                    isSelected: settings.eventsEnergyEnabled,
                    theme: theme,
                    onTap: () async {
                      await settingsService.updateSettings(
                        settings.copyWith(eventsEnergyEnabled: !settings.eventsEnergyEnabled),
                      );
                      settingsService.syncMarketEventsPreferencesToServer();
                    },
                  ),
                  _buildCategoryChip(
                    label: AppStrings.get('radar_cat_stocks_title', lang),
                    icon: Icons.show_chart_rounded,
                    isSelected: settings.eventsStocksEnabled,
                    theme: theme,
                    onTap: () async {
                      await settingsService.updateSettings(
                        settings.copyWith(eventsStocksEnabled: !settings.eventsStocksEnabled),
                      );
                      settingsService.syncMarketEventsPreferencesToServer();
                    },
                  ),
                  if (settings.showIranMarkets)
                    _buildCategoryChip(
                      chipKey: const Key('radar_cat_iran_chip'),
                      label: AppStrings.get('radar_cat_iran_title', lang),
                      icon: Icons.account_balance_rounded,
                      accentColor: _iranAccent,
                      isSelected: settings.eventsIranEnabled,
                      theme: theme,
                      onTap: () async {
                        await settingsService.updateSettings(
                          settings.copyWith(eventsIranEnabled: !settings.eventsIranEnabled),
                        );
                        settingsService.syncMarketEventsPreferencesToServer();
                      },
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
