import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../../core/localization/app_strings.dart';
import '../../models/app_settings.dart';
import '../../services/settings_service.dart';
import '../../widgets/settings_group_widgets.dart';

/// Shared catalog of all 10 app themes (5 Dark + 5 Light).
const List<SettingsThemeOption> kSettingsThemeOptions = [
  SettingsThemeOption(
    palette: AppThemePalette.darkGold,
    titleFa: 'تیتانیوم طلایی (دارک)',
    titleEn: 'Titanium Gold (Dark)',
    bgPreview: Color(0xFF09090B),
    accent: Color(0xFFF59E0B),
    isDark: true,
  ),
  SettingsThemeOption(
    palette: AppThemePalette.darkSapphire,
    titleFa: 'یاقوتی رویال (دارک)',
    titleEn: 'Royal Sapphire (Dark)',
    bgPreview: Color(0xFF030712),
    accent: Color(0xFF38BDF8),
    isDark: true,
  ),
  SettingsThemeOption(
    palette: AppThemePalette.darkGreen,
    titleFa: 'زمردی تیره (دارک)',
    titleEn: 'Emerald Night (Dark)',
    bgPreview: Color(0xFF090D16),
    accent: Color(0xFF10B981),
    isDark: true,
  ),
  SettingsThemeOption(
    palette: AppThemePalette.darkOrange,
    titleFa: 'نارنجی شبانه (دارک)',
    titleEn: 'Amber Dusk (Dark)',
    bgPreview: Color(0xFF0C0A09),
    accent: Color(0xFFF97316),
    isDark: true,
  ),
  SettingsThemeOption(
    palette: AppThemePalette.darkPurpleBlue,
    titleFa: 'بنفش کیهانی (دارک)',
    titleEn: 'Cosmic Violet (Dark)',
    bgPreview: Color(0xFF0B0D1B),
    accent: Color(0xFF8B5CF6),
    isDark: true,
  ),
  SettingsThemeOption(
    palette: AppThemePalette.lightGold,
    titleFa: 'تیتانیوم طلایی (لایت)',
    titleEn: 'Titanium Gold (Light)',
    bgPreview: Color(0xFFFAF9F5),
    accent: Color(0xFFD97706),
    isDark: false,
  ),
  SettingsThemeOption(
    palette: AppThemePalette.lightSapphire,
    titleFa: 'یاقوتی رویال (لایت)',
    titleEn: 'Royal Sapphire (Light)',
    bgPreview: Color(0xFFF0F7FF),
    accent: Color(0xFF0284C7),
    isDark: false,
  ),
  SettingsThemeOption(
    palette: AppThemePalette.lightGreen,
    titleFa: 'زمردی روشن (لایت)',
    titleEn: 'Emerald Crisp (Light)',
    bgPreview: Color(0xFFF3F4F6),
    accent: Color(0xFF059669),
    isDark: false,
  ),
  SettingsThemeOption(
    palette: AppThemePalette.lightOrange,
    titleFa: 'نارنجی روشن (لایت)',
    titleEn: 'Warm Sunset (Light)',
    bgPreview: Color(0xFFFAF8F5),
    accent: Color(0xFFEA580C),
    isDark: false,
  ),
  SettingsThemeOption(
    palette: AppThemePalette.lightPurpleBlue,
    titleFa: 'بنفش روشن (لایت)',
    titleEn: 'Soft Indigo (Light)',
    bgPreview: Color(0xFFF5F6FF),
    accent: Color(0xFF7C3AED),
    isDark: false,
  ),
];

SettingsThemeOption findSettingsThemeOption(AppThemePalette palette) {
  return kSettingsThemeOptions.firstWhere(
    (opt) => opt.palette == palette,
    orElse: () => kSettingsThemeOptions.first,
  );
}

/// Dedicated sub-page for selecting Dark & Light visual themes.
class AppearanceSettingsPage extends StatelessWidget {
  const AppearanceSettingsPage({super.key});

  Widget _buildGrid(
    List<SettingsThemeOption> options,
    AppThemePalette currentPalette,
    SettingsService settingsService,
    String lang,
  ) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: options.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 2.05,
      ),
      itemBuilder: (context, index) {
        final opt = options[index];
        final isSelected = opt.palette == currentPalette;
        final textColor = opt.bgPreview.computeLuminance() > 0.5
            ? const Color(0xFF111827)
            : Colors.white;

        return Material(
          color: opt.bgPreview,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            key: Key('theme_option_${opt.palette.name}'),
            onTap: () => settingsService.setPalette(opt.palette),
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isSelected ? opt.accent : Colors.grey.withValues(alpha: 0.28),
                  width: isSelected ? 2.0 : 1.0,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: opt.accent,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: opt.accent.withValues(alpha: 0.35),
                          blurRadius: 6,
                        ),
                      ],
                    ),
                    child: isSelected
                        ? const Icon(Icons.check_rounded, size: 13, color: Colors.white)
                        : null,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      opt.label(lang),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.25,
                        fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                        color: textColor,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final settingsService = context.watch<SettingsService>();
    final settings = settingsService.settings;
    final lang = settings.language;
    final isFa = lang == 'fa' || lang == 'ar' || lang == 'ckb';

    final darkThemes = kSettingsThemeOptions.where((o) => o.isDark).toList();
    final lightThemes = kSettingsThemeOptions.where((o) => !o.isDark).toList();

    return SettingsSubPageScaffold(
      title: AppStrings.get('theme_and_colors', lang),
      lang: lang,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
        children: [
          SettingsSectionTitle(title: isFa ? 'تم‌های تیره (Dark)' : 'Dark Themes'),
          _buildGrid(darkThemes, settings.themePalette, settingsService, lang),
          const SizedBox(height: 22),
          SettingsSectionTitle(title: isFa ? 'تم‌های روشن (Light)' : 'Light Themes'),
          _buildGrid(lightThemes, settings.themePalette, settingsService, lang),
        ],
      ),
    );
  }
}
