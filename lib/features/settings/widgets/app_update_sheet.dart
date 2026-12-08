import 'package:flutter/material.dart';
import '../../../core/config.dart';
import '../../../core/localization/app_strings.dart';
import '../../../core/services/app_update_service.dart';
import '../../../core/theme/tokens.dart';
import '../../subscription/models/subscription_tier.dart';

/// Compact, glowing AppBar pill badge that is ONLY visible when a newer version
/// is published on the user's active store (`AppUpdateState.hasUpdate == true`).
/// Renders `SizedBox.shrink()` when the app is up to date.
class AppUpdateHeaderBadge extends StatelessWidget {
  final String lang;

  const AppUpdateHeaderBadge({
    super.key,
    required this.lang,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return ValueListenableBuilder<AppUpdateState>(
      valueListenable: AppUpdateService.instance.state,
      builder: (context, updateState, _) {
        if (!updateState.hasUpdate) {
          return const SizedBox.shrink();
        }

        final isForce = updateState.isForceUpdate;
        final accent = isForce ? AppTokens.warning : AppTokens.positive;

        return Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                key: const Key('app_update_header_pill'),
                borderRadius: BorderRadius.circular(999),
                onTap: () {
                  AppUpdateBottomSheet.show(
                    context,
                    lang: lang,
                    isForceUpdate: isForce,
                  );
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        accent.withValues(alpha: isDark ? 0.24 : 0.16),
                        accent.withValues(alpha: isDark ? 0.12 : 0.08),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: accent.withValues(alpha: isDark ? 0.60 : 0.45),
                      width: 1.1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: accent.withValues(alpha: isDark ? 0.22 : 0.12),
                        blurRadius: 10,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.system_update_alt_rounded,
                        size: 14,
                        color: accent,
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          AppStrings.get('app_update_pill_label', lang),
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Luxury Material 3 Bottom Sheet presenting the available update, store channel badge,
/// version comparison (`current → latest`), optional release notes, and 1-tap store launch.
class AppUpdateBottomSheet extends StatelessWidget {
  final String lang;
  final AppUpdateState updateState;

  const AppUpdateBottomSheet({
    super.key,
    required this.lang,
    required this.updateState,
  });

  static Future<void> show(
    BuildContext context, {
    required String lang,
    bool isForceUpdate = false,
  }) {
    final theme = Theme.of(context);
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: theme.colorScheme.surface,
      isScrollControlled: true,
      isDismissible: !isForceUpdate,
      enableDrag: !isForceUpdate,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => PopScope(
        canPop: !isForceUpdate,
        child: ValueListenableBuilder<AppUpdateState>(
          valueListenable: AppUpdateService.instance.state,
          builder: (ctx, state, _) {
            return AppUpdateBottomSheet(
              lang: lang,
              updateState: state,
            );
          },
        ),
      ),
    );
  }

  IconData _storeIcon(StoreChannel channel) {
    switch (channel) {
      case StoreChannel.cafeBazaar:
      case StoreChannel.myket:
        return Icons.storefront_rounded;
      case StoreChannel.googlePlay:
        return Icons.shop_rounded;
      case StoreChannel.appStore:
        return Icons.apple_rounded;
      case StoreChannel.direct:
        return Icons.cloud_download_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isRtl = AppStrings.isRtl(lang);
    final isForce = updateState.isForceUpdate;
    final accent = isForce ? AppTokens.warning : AppTokens.positive;
    final storeName = AppUpdateService.storeDisplayName(
      updateState.channel,
      lang,
    );
    final releaseNotes = updateState.releaseNotesForLang(lang);

    return Directionality(
      textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
          child: Column(
            key: const Key('app_update_bottom_sheet'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Drag handle
              if (!isForce)
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: theme.dividerColor.withValues(alpha: 0.8),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),

              // Luxury Medallion + Header
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          accent,
                          isForce
                              ? const Color(0xFFD97706)
                              : const Color(0xFF059669),
                        ],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: accent.withValues(alpha: 0.30),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      isForce
                          ? Icons.security_update_warning_rounded
                          : Icons.rocket_launch_rounded,
                      color: Colors.white,
                      size: 25,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isForce
                              ? AppStrings.get('app_update_force_title', lang)
                              : AppStrings.get('app_update_sheet_title', lang),
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w800,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(
                              _storeIcon(updateState.channel),
                              size: 14,
                              color: accent,
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                storeName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: accent,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (!isForce)
                    IconButton(
                      key: const Key('app_update_sheet_close_icon'),
                      icon: Icon(
                        Icons.close_rounded,
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                ],
              ),
              const SizedBox(height: 16),

              // Version comparison pill box (Installed -> Latest)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: isDark ? 0.12 : 0.07),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: accent.withValues(alpha: isDark ? 0.32 : 0.22),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        AppStrings.tr('app_update_version_compare', lang, {
                          'current': AppConfig.appVersionBuild,
                          'latest': updateState.formattedLatestVersion,
                        }),
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: isDark ? 0.24 : 0.16),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        updateState.formattedLatestVersion,
                        textDirection: TextDirection.ltr,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          fontFamily: 'monospace',
                          color: accent,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Description body
              Text(
                isForce
                    ? AppStrings.get('app_update_force_desc', lang)
                    : AppStrings.get('app_update_sheet_desc', lang),
                style: TextStyle(
                  fontSize: 13,
                  height: 1.55,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.82),
                ),
              ),

              if (releaseNotes.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest
                        .withValues(alpha: isDark ? 0.45 : 0.65),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: theme.dividerColor.withValues(alpha: 0.7),
                    ),
                  ),
                  child: Text(
                    releaseNotes,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.88),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 20),

              // Primary Update CTA (Store-aware)
              FilledButton.icon(
                key: const Key('app_update_sheet_confirm_btn'),
                onPressed: () async {
                  await AppUpdateService.instance.openStoreForUpdate();
                  if (!isForce && context.mounted) {
                    Navigator.of(context).pop();
                  }
                },
                icon: Icon(_storeIcon(updateState.channel), size: 19),
                label: Text(
                  AppStrings.tr('app_update_now_store_btn', lang, {
                    'store': storeName,
                  }),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: isForce ? Colors.black : Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),

              if (!isForce) ...[
                const SizedBox(height: 8),
                TextButton(
                  key: const Key('app_update_sheet_later_btn'),
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(
                    AppStrings.get('app_update_later_btn', lang),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.62),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
