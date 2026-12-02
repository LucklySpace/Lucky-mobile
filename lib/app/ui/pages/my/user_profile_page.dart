import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:photo_view/photo_view.dart';

import '../../../../config/app_config.dart';
import '../../../../constants/app_colors.dart';
import '../../../../constants/app_sizes.dart';
import '../../../controller/user_controller.dart';
import '../../../models/user.dart';
import '../../widgets/crop/crop_image.dart';
import '../../widgets/icon/icon_font.dart';

/// 用户资料页面
/// 支持查看和编辑个人信息
class UserProfilePage extends GetView<UserController> {
  UserProfilePage({super.key});

  @override
  Widget build(BuildContext context) {
    // 使用局部变量保持输入状态
    final usernameController = TextEditingController();
    final birthdayController = TextEditingController();
    final locationController = TextEditingController();
    final signatureController = TextEditingController();
    final gender = RxInt(-1);
    // 注意：页面**不再**为头像建影子状态（此前的 avatarUrl RxString 在 Obx 里边读边写，
    // 是「头像不刷新」的根因）。头像唯一权威 = controller.userInfo；换头像是独立即时操作
    // （updateAvatar 乐观写 userInfo + pendingAvatar 本地预览），与「保存」解耦——主流 IM 同款。

    return PopScope(
      canPop: true,
      // onPopInvoked 已废弃：它拿不到返回手势携带的结果，且与 Android 13+ 的
      // 预测式返回（predictive back）语义不匹配。新 API 是 onPopInvokedWithResult。
      onPopInvokedWithResult: (didPop, result) {
        if (controller.isEditing.value) {
          controller.isEditing.value = false;
        }
      },
      child: Obx(() {
        final isEditing = controller.isEditing.value;
        final userInfo = controller.userInfo.value;

        // 非编辑模式下同步文本框/性别（编辑态不覆盖用户正在输入的内容）
        if (!isEditing) {
          usernameController.text = userInfo?.name ?? '';
          birthdayController.text = userInfo?.birthday ?? '';
          locationController.text = userInfo?.location ?? '';
          signatureController.text = userInfo?.selfSignature ?? '';
          gender.value = userInfo?.gender ?? -1;
        }
        // 头像直接绑 userInfo（**不再**用「在 Obx 里边读边写 avatarUrl」那条 GetX 反模式——它
        // 更新不可靠，是资料页头像跟不上、不刷新的根因）。选图器换头像走 updateAvatar 乐观写 userInfo，
        // 这里即时反映；保存也以 userInfo.avatar 为准（见 _handleSave），不会用旧值覆盖回去。
        final currentAvatar = userInfo?.avatar ?? '';

        return Scaffold(
          backgroundColor: AppColors.themed.pageBackground,
          appBar: _buildAppBar(isEditing),
          body: SingleChildScrollView(
            child: Column(
              children: [
                const SizedBox(height: AppSizes.spacing24),

                /// 头像区域
                _buildAvatarSection(context, currentAvatar, isEditing),

                const SizedBox(height: AppSizes.spacing32),

                /// 基本信息列表
                Container(
                  color: AppColors.themed.cardSurface,
                  child: Column(
                    children: [
                      _buildInfoTile(
                        label: 'user_profile.name'.tr,
                        content: _buildTextField(usernameController, isEditing,
                            hint: 'user_profile.name_hint'.tr),
                      ),
                      Divider(
                          height: 1, indent: 20, color: AppColors.themed.divider),
                      _buildInfoTile(
                        label: 'user_profile.gender'.tr,
                        content: isEditing
                            ? _buildGenderSelector(gender)
                            : Text(_getGenderText(gender.value),
                                style: _contentStyle),
                      ),
                      Divider(
                          height: 1, indent: 20, color: AppColors.themed.divider),
                      _buildInfoTile(
                        label: 'user_profile.birthday'.tr,
                        content: isEditing
                            ? _buildClickableField(
                                birthdayController,
                                'user_profile.birthday_hint'.tr,
                                () => _selectBirthDate(birthdayController))
                            : Text(
                                birthdayController.text.isEmpty
                                    ? 'user_profile.not_set'.tr
                                    : birthdayController.text,
                                style: _contentStyle),
                      ),
                      Divider(
                          height: 1, indent: 20, color: AppColors.themed.divider),
                      _buildInfoTile(
                        label: 'user_profile.region'.tr,
                        content: _buildTextField(locationController, isEditing,
                            hint: 'user_profile.region_hint'.tr),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: AppSizes.spacing12),

                /// 个性签名区域
                Container(
                  width: double.infinity,
                  color: AppColors.themed.cardSurface,
                  padding: const EdgeInsets.all(AppSizes.spacing20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('user_profile.signature'.tr,
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                              color: AppColors.themed.textPrimary)),
                      const SizedBox(height: AppSizes.spacing12),
                      isEditing
                          ? TextField(
                              controller: signatureController,
                              maxLines: 3,
                              maxLength: 50,
                              style: TextStyle(
                                  fontSize: 15,
                                  height: 1.5,
                                  color: AppColors.themed.textPrimary),
                              decoration: InputDecoration(
                                hintText: 'user_profile.signature_hint'.tr,
                                hintStyle:
                                    TextStyle(color: AppColors.themed.textHint),
                                border: OutlineInputBorder(
                                  borderRadius:
                                      BorderRadius.circular(AppSizes.radius8),
                                  borderSide: BorderSide.none,
                                ),
                                filled: true,
                                fillColor: AppColors.themed.pageBackground,
                                contentPadding: const EdgeInsets.all(12),
                                counterText: '',
                              ),
                            )
                          : Text(
                              signatureController.text.isEmpty
                                  ? 'user_profile.no_signature'.tr
                                  : signatureController.text,
                              style: TextStyle(
                                fontSize: 15,
                                height: 1.5,
                                color: signatureController.text.isEmpty
                                    ? AppColors.themed.textHint
                                    : AppColors.themed.textSecondary,
                              ),
                            ),
                    ],
                  ),
                ),

                if (isEditing) ...[
                  const SizedBox(height: AppSizes.spacing40),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: AppSizes.spacing32),
                    child: _buildSaveButton(
                      usernameController,
                      birthdayController,
                      locationController,
                      signatureController,
                      gender,
                    ),
                  ),
                ],
                const SizedBox(height: AppSizes.spacing40),
              ],
            ),
          ),
        );
      }),
    );
  }

  final TextStyle _contentStyle =
      TextStyle(fontSize: 16, color: AppColors.themed.textSecondary);

  /// 构建 AppBar
  AppBar _buildAppBar(bool isEditing) {
    return AppBar(
      title: Text('user_profile.title'.tr),
      centerTitle: true,
      backgroundColor: AppColors.themed.cardSurface,
      elevation: 0,
      leading: IconButton(
        icon: Icon(Icons.arrow_back_ios_new,
            color: AppColors.themed.textPrimary, size: 20),
        onPressed: Get.back,
      ),
      actions: [
        TextButton(
          onPressed: () => controller.isEditing.toggle(),
          child: Text(
            isEditing ? 'user_profile.cancel'.tr : 'user_profile.edit'.tr,
            style: const TextStyle(
                color: AppColors.primary,
                fontSize: 16,
                fontWeight: FontWeight.w500),
          ),
        ),
        const SizedBox(width: 8),
      ],
    );
  }

  /// 构建头像区域
  Widget _buildAvatarSection(BuildContext context, String url, bool isEditing) {
    final fullUrl = AppConfig.getFullUrl(url);
    return Center(
      child: Stack(
        children: [
          GestureDetector(
            onTap: () => _viewFullImage(context, fullUrl),
            child: Hero(
              tag: 'user_avatar',
              child: Container(
                width: 100,
                height: 100,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppSizes.radius20),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.05),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                  color: AppColors.themed.cardSurface,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppSizes.radius20),
                  // 有待上传的本地裁剪图时优先显示它（Image.file，即时、无网络）；否则显示网络头像。
                  child: controller.pendingAvatar.value != null
                      ? Image.file(
                          controller.pendingAvatar.value!,
                          width: 100,
                          height: 100,
                          fit: BoxFit.cover,
                        )
                      : url.isNotEmpty
                          ? CachedNetworkImage(
                              imageUrl: fullUrl,
                              fit: BoxFit.cover,
                              placeholder: (context, url) => Icon(
                                  Iconfont.person,
                                  size: 40,
                                  color: AppColors.themed.textHint),
                              errorWidget: (context, url, error) => Icon(
                                  Iconfont.person,
                                  size: 40,
                                  color: AppColors.themed.textHint),
                            )
                          : Icon(Iconfont.person,
                              size: 50, color: AppColors.themed.textHint),
                ),
              ),
            ),
          ),
          if (isEditing)
            Positioned(
              right: -4,
              bottom: -4,
              child: GestureDetector(
                onTap: _changeAvatar,
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 3),
                  ),
                  child: const Icon(Icons.camera_alt_rounded,
                      size: 16, color: Colors.white),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 构建信息行
  Widget _buildInfoTile({required String label, required Widget content}) {
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSizes.spacing20, vertical: AppSizes.spacing16),
      child: Row(
        children: [
          SizedBox(
            width: 100,
            child: Text(label,
                style: TextStyle(
                    fontSize: 16, color: AppColors.themed.textPrimary)),
          ),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: content,
            ),
          ),
        ],
      ),
    );
  }

  /// 构建文本编辑框
  Widget _buildTextField(TextEditingController controller, bool isEditing,
      {String? hint}) {
    if (!isEditing) {
      return Text(
        controller.text.isEmpty ? 'user_profile.not_set'.tr : controller.text,
        style: _contentStyle,
        overflow: TextOverflow.ellipsis,
      );
    }

    return TextField(
      controller: controller,
      textAlign: TextAlign.right,
      style: _contentStyle,
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: AppColors.themed.textHint),
        border: InputBorder.none,
        isDense: true,
        contentPadding: EdgeInsets.zero,
      ),
    );
  }

  /// 构建可点击的选择字段
  Widget _buildClickableField(
      TextEditingController controller, String hint, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            controller.text.isEmpty ? hint : controller.text,
            style: TextStyle(
              fontSize: 16,
              color: controller.text.isEmpty
                  ? AppColors.themed.textHint
                  : AppColors.themed.textSecondary,
            ),
          ),
          const SizedBox(width: 4),
          Icon(Iconfont.fromName('right'), size: 12, color: AppColors.themed.textHint),
        ],
      ),
    );
  }

  /// 构建性别选择器
  Widget _buildGenderSelector(RxInt gender) {
    return Obx(() => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildGenderChip('user_profile.male'.tr, 1, gender),
            const SizedBox(width: 12),
            _buildGenderChip('user_profile.female'.tr, 0, gender),
          ],
        ));
  }

  /// 构建性别标签
  Widget _buildGenderChip(String label, int value, RxInt groupValue) {
    final isSelected = groupValue.value == value;
    return GestureDetector(
      onTap: () => groupValue.value = value,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primary : AppColors.themed.pageBackground,
          borderRadius: BorderRadius.circular(AppSizes.radius20),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? Colors.white : AppColors.themed.textSecondary,
            fontSize: 14,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }

  /// 构建保存按钮
  Widget _buildSaveButton(
    TextEditingController usernameController,
    TextEditingController birthdayController,
    TextEditingController locationController,
    TextEditingController signatureController,
    RxInt gender,
  ) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: ElevatedButton(
        onPressed: () => _handleSave(
          usernameController,
          birthdayController,
          locationController,
          signatureController,
          gender,
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppSizes.radius12)),
        ),
        child: Text('user_profile.save'.tr,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      ),
    );
  }

  // --- 逻辑处理 ---

  Future<void> _handleSave(
    TextEditingController usernameController,
    TextEditingController birthdayController,
    TextEditingController locationController,
    TextEditingController signatureController,
    RxInt gender,
  ) async {
    if (usernameController.text.trim().isEmpty) {
      Get.snackbar('info'.tr, 'user_profile.name_required'.tr,
          snackPosition: SnackPosition.TOP);
      return;
    }

    // 「保存」只提交表单拥有的字段；头像从权威 userInfo 带上（后端 UserUpdateDto 为全量契约）。
    // 换头像是独立即时操作、已先行落库，这里绝不会用旧值把它覆盖回去。
    final user = User(
      userId: controller.userId.value,
      avatar: controller.userInfo.value?.avatar ?? '',
      name: usernameController.text.trim(),
      birthday: birthdayController.text,
      location: locationController.text.trim(),
      gender: gender.value == -1 ? 1 : gender.value,
      selfSignature: signatureController.text.trim(),
    );

    await controller.updateUserInfo(user);
    controller.isEditing.value = false;
  }

  void _viewFullImage(BuildContext context, String avatarUrl) {
    if (avatarUrl.isEmpty) return;
    Get.to(() => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            iconTheme: const IconThemeData(color: Colors.white),
            systemOverlayStyle: SystemUiOverlayStyle.light,
          ),
          body: PhotoView(
            imageProvider: CachedNetworkImageProvider(avatarUrl),
            minScale: PhotoViewComputedScale.contained,
            maxScale: PhotoViewComputedScale.covered * 2.0,
          ),
        ));
  }

  String _getGenderText(int? gender) {
    switch (gender) {
      case 0:
        return 'user_profile.female'.tr;
      case 1:
        return 'user_profile.male'.tr;
      default:
        return 'user_profile.not_set'.tr;
    }
  }

  Future<void> _changeAvatar() async {
    showModalBottomSheet(
      context: Get.context!,
      backgroundColor: Colors.transparent,
      builder: (BuildContext context) {
        return Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 12),
                Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                        color: Colors.grey[300],
                        borderRadius: BorderRadius.circular(2))),
                const SizedBox(height: 20),
                ListTile(
                  leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                          color: Colors.blue[50], shape: BoxShape.circle),
                      child: const Icon(Icons.camera_alt, color: Colors.blue)),
                  title: Text('user_profile.take_photo'.tr,
                      style: const TextStyle(fontWeight: FontWeight.w500)),
                  onTap: () {
                    Navigator.pop(context);
                    getImage();
                  },
                ),
                ListTile(
                  leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                          color: Colors.purple[50], shape: BoxShape.circle),
                      child: const Icon(Icons.photo_library,
                          color: Colors.purple)),
                  title: Text('user_profile.from_album'.tr,
                      style: const TextStyle(fontWeight: FontWeight.w500)),
                  onTap: () {
                    Navigator.pop(context);
                    chooseImage();
                  },
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
        );
      },
    );
  }

  Future getImage() async {
    final ImagePicker picker = ImagePicker();
    final XFile? image = await picker.pickImage(source: ImageSource.camera);
    if (image != null) {
      _cropImage(File(image.path));
    }
  }

  Future chooseImage() async {
    final ImagePicker picker = ImagePicker();
    final XFile? image =
        await picker.pickImage(source: ImageSource.gallery, imageQuality: 80);
    if (image != null) {
      _cropImage(File(image.path));
    }
  }

  void _cropImage(File originalImage) async {
    try {
      final File? cropped =
          await CropperImage.crop(originalImage, AppConfig.cropImageTimeout);
      if (cropped == null) return; // 用户取消裁剪
      // 裁剪一完成就**立即**用本地文件预览新头像（不等上传、不碰远端 URL）——这正是你要的：
      // 「裁剪完这里的头像就该换掉」。上传成功/失败后由 updateAvatar 置空、交给网络头像。
      controller.pendingAvatar.value = cropped;
      final imageUrl = await controller.uploadImage(cropped);
      if (imageUrl.isEmpty) {
        controller.pendingAvatar.value = null; // 上传失败，撤下本地预览
        Get.snackbar('info'.tr, '头像上传失败，请检查网络后重试',
            snackPosition: SnackPosition.TOP);
        return;
      }
      await controller.updateAvatar(imageUrl);
    } catch (e) {
      debugPrint('Error cropping image: $e');
      Get.snackbar('info'.tr, '头像处理失败，请重试',
          snackPosition: SnackPosition.TOP);
    }
  }

  Future<void> _selectBirthDate(TextEditingController controller) async {
    DateTime initialDate = DateTime.now();
    if (controller.text.isNotEmpty &&
        controller.text != 'user_profile.not_set'.tr) {
      try {
        initialDate = DateTime.parse(controller.text);
      } catch (_) {}
    }

    final DateTime? picked = await showDatePicker(
      context: Get.context!,
      initialDate: initialDate,
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
      locale: const Locale('zh', 'CN'),
      builder: (context, child) {
        return Theme(
          data: ThemeData.light().copyWith(
              colorScheme: const ColorScheme.light(primary: AppColors.primary)),
          child: child!,
        );
      },
    );

    if (picked != null) {
      controller.text =
          "${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}";
    }
  }
}
