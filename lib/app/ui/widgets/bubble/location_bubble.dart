import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../config/app_config.dart';
import '../../../models/message_receive.dart';
import '../../pages/map/location_viewer_page.dart';
import 'bubble_frame.dart';

/// 位置消息气泡（messageContentType=300，仿微信）：
/// 标题 + 地址 + 静态地图缩略图（服务端代理；供应商无静态图时占位图钉）。
/// 点击进入全屏地图详情（可导航）。
class LocationBubble extends StatelessWidget {
  const LocationBubble({
    super.key,
    required this.message,
    required this.isMe,
    required this.name,
    required this.avatar,
  });

  final IMessage message;
  final bool isMe;
  final String name;
  final String avatar;

  @override
  Widget build(BuildContext context) {
    final body = message.messageBody is LocationMessageBody
        ? message.messageBody as LocationMessageBody
        : null;
    final lat = body?.latitude;
    final lng = body?.longitude;

    return BubbleFrame(
      isMe: isMe,
      name: name,
      avatar: avatar,
      senderId: message.fromId,
      messageTime: message.messageTime,
      sendStatus: message.sendStatus,
      child: GestureDetector(
        onTap: () {
          if (lat != null && lng != null) {
            Get.to(() => LocationViewerPage(
                  title: body?.title ?? '',
                  address: body?.address ?? '',
                  latitude: lat,
                  longitude: lng,
                ));
          }
        },
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Container(
            width: 220,
            color: Theme.of(context).cardColor,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 2),
                  child: Text(
                    body?.title ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
                  child: Text(
                    body?.address ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 11, color: Theme.of(context).hintColor),
                  ),
                ),
                SizedBox(
                  height: 100,
                  width: double.infinity,
                  child: (lat != null && lng != null)
                      ? CachedNetworkImage(
                          // 换 CachedNetworkImage：磁盘缓存(避免 rebuild 重新发网络请求) + 降采样解码
                          imageUrl: AppConfig.lbsStaticMapUrl(lat, lng),
                          fit: BoxFit.cover,
                          memCacheWidth:
                              (220 * MediaQuery.of(context).devicePixelRatio)
                                  .round(),
                          // 供应商无静态图能力(404)时的占位图钉
                          errorWidget: (_, __, ___) => _pinPlaceholder(context),
                        )
                      : _pinPlaceholder(context),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _pinPlaceholder(BuildContext context) => Container(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        alignment: Alignment.center,
        child: Icon(Icons.location_on_outlined,
            size: 34, color: Theme.of(context).colorScheme.primary),
      );
}
