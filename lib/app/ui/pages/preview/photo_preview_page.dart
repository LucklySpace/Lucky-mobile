import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:photo_view/photo_view.dart';
import 'package:photo_view/photo_view_gallery.dart';

/// 图片预览页面
/// 支持多图预览、缩放、保存
class PhotoPreviewPage extends StatefulWidget {
  const PhotoPreviewPage({Key? key}) : super(key: key);

  @override
  State<PhotoPreviewPage> createState() => _PhotoPreviewPageState();
}

class _PhotoPreviewPageState extends State<PhotoPreviewPage> {
  late int currentIndex;
  late List<String> galleryItems;

  /// 与 [galleryItems] 一一对应的 Hero tag。
  ///
  /// 不能直接拿 URL 当 tag：同一张图被发送多次时会出现多个同 tag 的 Hero，
  /// 一旦它们同时可见，Flutter 会抛「multiple heroes share the same tag」。
  /// 由消息列表侧按 messageId 生成唯一 tag 后透传进来，两侧必须用同一个值才能接上转场动画。
  late List<String> heroTags;

  late PageController pageController;

  @override
  void initState() {
    super.initState();
    // 隐藏状态栏和虚拟按键
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: []);

    // 获取传递的参数
    final args = Get.arguments as Map<String, dynamic>;
    galleryItems = List<String>.from(args['images'] ?? []);
    heroTags = List<String>.from(args['heroTags'] ?? galleryItems);
    currentIndex = args['index'] ?? 0;
    pageController = PageController(initialPage: currentIndex);
  }

  @override
  void dispose() {
    // 彻底恢复状态栏和导航栏
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual,
        overlays: SystemUiOverlay.values);
    pageController.dispose();
    super.dispose();
  }

  void _onPageChanged(int index) {
    setState(() {
      currentIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      extendBodyBehindAppBar: true,
      // 让图片延伸到状态栏
      // appBar: AppBar(
      //   backgroundColor: Colors.transparent,
      //   elevation: 0,
      //   iconTheme: const IconThemeData(color: Colors.white),
      //   leading: IconButton(
      //     icon: const Icon(Icons.arrow_back_ios_new),
      //     onPressed: () => Get.back(),
      //   ),
      //   centerTitle: true,
      //   // title: Text(
      //   //   '${currentIndex + 1} / ${galleryItems.length}',
      //   //   style: const TextStyle(color: Colors.white, fontSize: AppSizes.font16),
      //   // ),
      //   // actions: [
      //   //   IconButton(
      //   //     icon: const Icon(Icons.download_rounded),
      //   //     onPressed: _saveImage,
      //   //     tooltip: '保存图片',
      //   //   ),
      //   // ],
      // ),
      body: Container(
        constraints: BoxConstraints.expand(
          height: MediaQuery.of(context).size.height,
        ),
        child: PhotoViewGallery.builder(
          scrollPhysics: const BouncingScrollPhysics(),
          builder: _buildItem,
          itemCount: galleryItems.length,
          loadingBuilder: (context, event) => Center(
            child: SizedBox(
              width: 20.0,
              height: 20.0,
              child: CircularProgressIndicator(
                value: event == null
                    ? 0
                    : event.cumulativeBytesLoaded /
                        (event.expectedTotalBytes ?? 1),
                color: Colors.white,
                strokeWidth: 2,
              ),
            ),
          ),
          backgroundDecoration: const BoxDecoration(color: Colors.black),
          pageController: pageController,
          onPageChanged: _onPageChanged,
          enableRotation: false, // 禁用旋转
        ),
      ),
    );
  }

  PhotoViewGalleryPageOptions _buildItem(BuildContext context, int index) {
    final String item = galleryItems[index];
    return PhotoViewGalleryPageOptions(
      imageProvider: CachedNetworkImageProvider(item),
      initialScale: PhotoViewComputedScale.contained,
      minScale: PhotoViewComputedScale.contained,
      maxScale: PhotoViewComputedScale.covered * 2.5,
      heroAttributes: PhotoViewHeroAttributes(tag: heroTags[index]),
      onTapUp: (context, details, controllerValue) async {
        // 退出预览时，先恢复状态栏和导航栏，再进行路由跳转
        // 这样可以避免返回后的页面在系统 UI 弹出时产生布局跳动
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual,
            overlays: SystemUiOverlay.values);
        Get.back();
      },
    );
  }

}
