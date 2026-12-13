import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/l10n/l10n.dart';
import '../../../../core/providers/providers.dart';
import '../../../../routing/app_routes.dart';
import '../../../../shared/widgets/brand_mark.dart';
import '../../../../shared/widgets/wave_page.dart';
import '../../../../constants/app_constants.dart';
import '../../../notifications/application/inbox_providers.dart';
import '../../../profile/presentation/profile_avatar.dart';

/// Logo, name and tagline on the left; the notifications bell and the account button on the right.
class HomeHeader extends ConsumerWidget {
  const HomeHeader({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final style = WaveStyle.of(context);
    final profile = ref.watch(authControllerProvider.select((s) => s.profile));
    final unread = ref.watch(inboxProvider.select((v) => v.value?.unreadCount ?? 0));

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
      child: Row(
        children: [
          const BrandMark(size: 46),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  AppConstants.appName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: style.navy,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                    height: 1.15,
                  ),
                ),
                Text(
                  '${l10n.authTagline} ✨',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: style.body, fontSize: 13),
                ),
              ],
            ),
          ),
          IconButton(
            key: const Key('home-notifications'),
            tooltip: l10n.settingsNotifications,
            onPressed: () => context.push(AppRoutes.notifications),
            icon: Badge(
              isLabelVisible: unread > 0,
              smallSize: 9,
              child: Icon(Icons.notifications_none_rounded, color: style.navy, size: 28),
            ),
          ),
          Tooltip(
            message: l10n.homeSettings,
            child: InkResponse(
              key: const Key('home-account'),
              onTap: () => context.push(AppRoutes.settings),
              radius: 28,
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: ProfileAvatar(profile: profile, radius: 20),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
