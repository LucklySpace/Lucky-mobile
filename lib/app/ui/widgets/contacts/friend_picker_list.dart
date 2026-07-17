import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../models/friend.dart';
import '../icon/icon_font.dart';

/// 好友多选列表（创建群 / 邀请入群共用）
class FriendPickerList extends StatelessWidget {
  final List<Friend> friends;
  final Set<String> selectedIds;
  final ValueChanged<Friend> onToggle;

  const FriendPickerList({
    super.key,
    required this.friends,
    required this.selectedIds,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    if (friends.isEmpty) {
      return Center(
        child: Text('contacts.no_selectable'.tr,
            style: TextStyle(color: AppColors.themed.textHint)),
      );
    }

    return ListView.separated(
      itemCount: friends.length,
      separatorBuilder: (_, __) =>
          Divider(height: 1, indent: 72, color: AppColors.themed.divider),
      itemBuilder: (_, index) {
        final friend = friends[index];
        final selected = selectedIds.contains(friend.friendId);
        return Material(
          color: AppColors.themed.cardSurface,
          child: InkWell(
            onTap: () => onToggle(friend),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSizes.spacing16,
                vertical: AppSizes.spacing10,
              ),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppSizes.radius8),
                    child: friend.fullAvatar.isNotEmpty
                        ? CachedNetworkImage(
                            imageUrl: friend.fullAvatar,
                            width: 44,
                            height: 44,
                            fit: BoxFit.cover,
                            errorWidget: (_, __, ___) => _avatar(),
                          )
                        : _avatar(),
                  ),
                  const SizedBox(width: AppSizes.spacing12),
                  Expanded(
                    child: Text(
                      friend.displayName,
                      style: TextStyle(
                        fontSize: AppSizes.font16,
                        color: AppColors.themed.textPrimary,
                      ),
                    ),
                  ),
                  Checkbox(
                    value: selected,
                    activeColor: AppColors.primary,
                    onChanged: (_) => onToggle(friend),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _avatar() {
    return Container(
      width: 44,
      height: 44,
      color: AppColors.themed.pageBackground,
      alignment: Alignment.center,
      child: Icon(Iconfont.person, size: 22, color: AppColors.themed.textHint),
    );
  }
}
