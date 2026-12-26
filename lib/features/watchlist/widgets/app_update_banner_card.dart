import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/config.dart';
import '../../../core/localization/app_strings.dart';
import '../../../core/services/app_update_service.dart';
import '../../../core/theme/tokens.dart';
import '../../settings/models/app_settings.dart';
import '../../settings/services/settings_service.dart';
import '../../settings/widgets/app_update_sheet.dart';

/// Dismissible, once-per-build app update banner shown at the top of Watchlist.
/// Re-appears automatically when the server publishes a newer build number than
/// [AppSettings.dismissedUpdateBuild], and stays non-dismissible when
/// [AppUpdateState.isForceUpdate] is true.
class AppUpdateBannerCard extends StatelessWidget {
  const AppUpdateBannerCard({super.key});

  /// Single source of truth for whether the update banner should be visible.
  /// Also used by `AnnouncementBannerCard` so the two banners never stack.
  static bool isVisibleFor(AppUpdateState updateState, AppSettings settings) {
    if (!updateState.hasUpdate) return false;
    if (updateState.isForceUpdate) return true;
    return updateState.latestBuild > settings.dismissedUpdateBuild;
  }

  @override
  Widget build(BuildContext context) {
    final settingsService = context.watch<SettingsService>();
    final settings = settingsService.settings;
    final lang = settings.language;
    final isRtl = AppStrings.isRtl(lang);

    return ValueListenableBuilder<AppUpdateState>(
      valueListenable: AppUpdateService.instance.state,
      builder: (context, updateState, _) {
        final visible = isVisibleFor(updateState, settings);
        return AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: !visible
              ? const SizedBox.shrink()
              : _AppUpdateBannerBody(
                  updateState: updateState,
                  lang: lang,
                  isRtl: isRtl,
                  onOpenSheet: () => AppUpdateBottomSheet.show(
                    context,
                    lang: lang,
                    isForceUpdate: updateState.isForceUpdate,
                  ),
                  onDismiss: () => settingsService.dismissUpdateBanner(
                    updateState.latestBuild,
                  ),
                ),
        );
      },
    );
  }
}

class _AppUpdateBannerBody extends StatelessWidget {
  final AppUpdateState updateState;
  final String lang;
  final bool isRtl;
  final VoidCallback onOpenSheet;
  final VoidCallback onDismiss;

  const _AppUpdateBannerBody({
    required this.updateState,
    required this.lang,
    required this.isRtl,
    required this.onOpenSheet,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isForce = updateState.isForceUpdate;
    final accent = isForce ? AppTokens.warning : AppTokens.positive;

    final title = AppStrings.get(
      isForce ? 'app_update_force_title' : 'app_update_sheet_title',
      lang,
    );
    final versionCompare = AppStrings.tr('app_update_version_compare', lang, {
      'current': AppConfig.appVersionBuild,
      'latest': updateState.formattedLatestVersion,
    });
    final releaseNotes = updateState.releaseNotesForLang(lang);
    final actionLabel = AppStrings.get('app_update_pill_label', lang);

    final bgColor = Color.alphaBlend(
      accent.withValues(alpha: isDark ? 0.14 : 0.08),
      theme.colorScheme.surface,
    );

    return Directionality(
      textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.space16,
          AppTokens.space8,
          AppTokens.space16,
          0,
        ),
        child: Material(
          key: const Key('app_update_banner_card'),
          color: bgColor,
          shape: RoundedRectangleBorder(
            borderRadius: AppTokens.borderMedium,
            side: BorderSide(
              color: accent.withValues(alpha: 0.40),
              width: 1.0,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onOpenSheet,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppTokens.space12,
                AppTokens.space12,
                AppTokens.space8,
                AppTokens.space12,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: isDark ? 0.22 : 0.14),
                      borderRadius: AppTokens.borderSmall,
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      isForce
                          ? Icons.security_update_warning_rounded
                          : Icons.system_update_alt_rounded,
                      size: 18,
                      color: accent,
                    ),
                  ),
                  const SizedBox(width: AppTokens.space12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: theme.colorScheme.onSurface,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: AppTokens.space4),
                        Text(
                          versionCompare,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: theme.colorScheme.onSurface
                                .withValues(alpha: 0.85),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (releaseNotes.isNotEmpty) ...[
                          const SizedBox(height: AppTokens.space4),
                          Text(
                            releaseNotes,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurface
                                  .withValues(alpha: 0.78),
                              height: 1.35,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                        const SizedBox(height: AppTokens.space8),
                        InkWell(
                          key: const Key('app_update_banner_action_btn'),
                          onTap: onOpenSheet,
                          borderRadius: AppTokens.borderSmall,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: AppTokens.space2,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    actionLabel,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: accent,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: AppTokens.space4),
                                Icon(
                                  isRtl
                                      ? Icons.arrow_back_rounded
                                      : Icons.arrow_forward_rounded,
                                  size: 14,
                                  color: accent,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!isForce)
                    IconButton(
                      key: const Key('app_update_banner_dismiss_btn'),
                      onPressed: onDismiss,
                      icon: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color:
                            theme.colorScheme.onSurface.withValues(alpha: 0.55),
                      ),
                      tooltip: isRtl ? 'بستن' : 'Dismiss',
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      padding: EdgeInsets.zero,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
