import 'package:flutter/material.dart';

import '../../../models/user_profile.dart';

/// The user's profile photo, or their initials when there is none (or it cannot load).
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({super.key, required this.profile, this.radius = 44});

  final UserProfile? profile;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final url = profile?.photoUrl;
    return CircleAvatar(
      radius: radius,
      backgroundColor: theme.colorScheme.primaryContainer,
      foregroundImage: url == null ? null : NetworkImage(url),
      // A photo that fails to load simply leaves the initials showing.
      onForegroundImageError: url == null ? null : (_, _) {},
      child: Text(
        profile?.initials ?? '',
        style: (radius >= 36 ? theme.textTheme.headlineMedium : theme.textTheme.titleMedium)
            ?.copyWith(color: theme.colorScheme.onPrimaryContainer),
      ),
    );
  }
}
