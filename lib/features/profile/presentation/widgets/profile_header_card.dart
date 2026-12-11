import 'package:flutter/material.dart';

import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/valinor_colors.dart';

class ProfileHeaderCard extends StatelessWidget {
  const ProfileHeaderCard({
    required this.displayName,
    required this.avatar,
    this.username,
    this.compact = false,
    this.city = '',
    this.bio = '',
    this.coverImage,
    this.coverKey,
    this.coverAlignment = Alignment.center,
    this.onCoverTap,
    this.profileAction,
    super.key,
  });
  final bool compact;
  final String displayName;
  final Widget avatar;
  final String? username;
  final String city;
  final String bio;
  final ImageProvider? coverImage;
  final Key? coverKey;
  final Alignment coverAlignment;
  final VoidCallback? onCoverTap;
  final Widget? profileAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cover = ClipRRect(
      borderRadius: compact ? BorderRadius.circular(16) : BorderRadius.zero,
      child: Semantics(
        button: onCoverTap != null,
        label: onCoverTap == null ? null : 'Cover photo options',
        child: InkWell(
          onTap: onCoverTap,
          child: LayoutBuilder(
            builder: (context, constraints) => SizedBox(
              height: (constraints.maxWidth / (compact ? 3.4 : 3)).clamp(
                96,
                144,
              ),
              width: double.infinity,
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      ValinorColors.surfaceLow,
                      ValinorColors.blueGray,
                      ValinorColors.blue,
                    ],
                    stops: [0, .64, 1],
                  ),
                ),
                child: coverImage != null
                    ? Image(
                        image: coverImage!,
                        key: coverKey,
                        fit: BoxFit.cover,
                        alignment: coverAlignment,
                        excludeFromSemantics: true,
                        errorBuilder: (_, _, _) => const SizedBox.expand(),
                      )
                    : const SizedBox.expand(),
              ),
            ),
          ),
        ),
      ),
    );
    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          cover,
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              avatar,
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(displayName, style: theme.textTheme.titleLarge),
                    Text(
                      'Make every moment count.',
                      style: theme.textTheme.bodySmall,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              ?profileAction,
            ],
          ),
        ],
      );
    }
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.xxxl),
                child: cover,
              ),
              PositionedDirectional(
                start: AppSpacing.lg,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: avatar,
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.xs,
              AppSpacing.lg,
              AppSpacing.sm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpacing.sm,
                    children: [
                      Text(displayName, style: theme.textTheme.titleLarge),
                      ?profileAction,
                    ],
                  ),
                ),
                if (username != null) Text('@$username'),
                if (city.isNotEmpty)
                  Text(
                    city,
                    style: theme.textTheme.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                if (bio.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    bio,
                    style: theme.textTheme.bodyMedium,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
