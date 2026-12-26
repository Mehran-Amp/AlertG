import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/localization/app_strings.dart';
import '../../../core/services/app_update_service.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/app_lifecycle_helper.dart';
import '../../settings/services/settings_service.dart';
import 'app_update_banner_card.dart';

/// Dismissible, clickable in-app announcement banner fed by `GET /api/app-version`.
/// Renders compactly below [MarketEventBanner] and collapses smoothly when empty,
/// expired, language-filtered, or dismissed by the user.
class AnnouncementBannerCard extends StatelessWidget {
  const AnnouncementBannerCard({super.key});

  @override
  Widget build(BuildContext context) {
    final settingsService = context.watch<SettingsService>();
    final settings = settingsService.settings;
    final lang = settings.language;
    final isRtl = AppStrings.isRtl(lang);

    return ValueListenableBuilder<AppUpdateState>(
      valueListenable: AppUpdateService.instance.state,
      builder: (context, updateState, _) {
        final announcement = updateState.announcement;
        final isVisible = !AppUpdateBannerCard.isVisibleFor(updateState, settings) &&
            announcement != null &&
            announcement.isVisibleFor(
              lang: lang,
              dismissedIds: settings.dismissedAnnouncementIds,
            );

        return AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: !isVisible
              ? const SizedBox.shrink()
              : _AnnouncementCardBody(
                  announcement: announcement,
                  lang: lang,
                  isRtl: isRtl,
                  onDismiss: () =>
                      settingsService.dismissAnnouncement(announcement.id),
                ),
        );
      },
    );
  }
}

class _AnnouncementCardBody extends StatelessWidget {
  final AppAnnouncement announcement;
  final String lang;
  final bool isRtl;
  final VoidCallback onDismiss;

  const _AnnouncementCardBody({
    required this.announcement,
    required this.lang,
    required this.isRtl,
    required this.onDismiss,
  });

  Color _accentColor(ThemeData theme) {
    switch (announcement.severity) {
      case 'warning':
        return AppTokens.warning;
      case 'success':
        return AppTokens.positive;
      case 'promo':
        return theme.colorScheme.secondary;
      case 'info':
      default:
        return theme.colorScheme.primary;
    }
  }

  IconData _severityIcon() {
    switch (announcement.severity) {
      case 'warning':
        return Icons.warning_amber_rounded;
      case 'success':
        return Icons.check_circle_outline_rounded;
      case 'promo':
        return Icons.auto_awesome_rounded;
      case 'info':
      default:
        return Icons.campaign_rounded;
    }
  }

  void _handleOpenLink() {
    if (!announcement.hasValidActionUrl) return;
    AppLifecycleHelper.openExternalUrl(announcement.actionUrl);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final accent = _accentColor(theme);
    final title = announcement.titleForLang(lang);
    final body = announcement.bodyForLang(lang);
    final hasLink = announcement.hasValidActionUrl;
    final actionLabel = announcement.actionLabelForLang(lang);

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
          key: const Key('announcement_banner_card'),
          color: bgColor,
          shape: RoundedRectangleBorder(
            borderRadius: AppTokens.borderMedium,
            side: BorderSide(
              color: accent.withValues(alpha: 0.35),
              width: 1.0,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: hasLink ? _handleOpenLink : null,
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
                      _severityIcon(),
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
                        if (title.isNotEmpty)
                          Text(
                            title,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: theme.colorScheme.onSurface,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        if (title.isNotEmpty && body.isNotEmpty)
                          const SizedBox(height: AppTokens.space4),
                        if (body.isNotEmpty)
                          Text(
                            body,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurface
                                  .withValues(alpha: 0.82),
                              height: 1.35,
                            ),
                            maxLines: 4,
                            overflow: TextOverflow.ellipsis,
                          ),
                        if (hasLink) ...[
                          const SizedBox(height: AppTokens.space8),
                          InkWell(
                            key: const Key('announcement_action_btn'),
                            onTap: _handleOpenLink,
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
                                      actionLabel.isNotEmpty
                                          ? actionLabel
                                          : (isRtl ? 'مشاهده' : 'Open'),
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
                      ],
                    ),
                  ),
                  IconButton(
                    key: const Key('announcement_dismiss_btn'),
                    onPressed: onDismiss,
                    icon: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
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
