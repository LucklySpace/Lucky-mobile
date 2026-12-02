import 'package:flutter/animation.dart';
import 'package:get/get.dart';

import '../app/ui/pages/contacts/add_friend_page.dart';
import '../app/ui/pages/contacts/create_group_page.dart';
import '../app/ui/pages/contacts/friend_form_page.dart';
import '../app/ui/pages/contacts/friend_profile_page.dart';
import '../app/ui/pages/contacts/friend_settings_page.dart';
import '../app/ui/pages/contacts/friend_requests_page.dart';
import '../app/ui/pages/contacts/groups_list_page.dart';
import '../app/ui/pages/home/home_page.dart';
import '../app/ui/pages/login/login_page.dart';
import '../app/ui/pages/contacts/invite_group_members_page.dart';
import '../app/ui/pages/contacts/nearby_people_page.dart';
import '../app/ui/pages/message/chat_info_page.dart';
import '../app/ui/pages/message/group_announcement_page.dart';
import '../app/ui/pages/message/group_chat_info_page.dart';
import '../app/ui/pages/message/message_page.dart';
import '../app/ui/pages/my/my_qr_code_page.dart';
import '../app/ui/pages/my/user_profile_page.dart';
import '../app/ui/pages/preview/photo_preview_page.dart';
import '../app/ui/pages/preview/video_player_page.dart';
import '../app/ui/pages/scan/scan_page.dart';
import '../app/ui/pages/search/search_page.dart';
import '../app/ui/pages/search/chat_message_search_page.dart';
import '../app/ui/pages/search/search_category_page.dart';
import '../app/ui/pages/setting/about_page.dart';
import '../app/ui/pages/setting/language_setting_page.dart';
import '../app/ui/pages/setting/notification_setting_page.dart';
import '../app/ui/pages/setting/devices_page.dart';
import '../app/ui/pages/setting/punishment_page.dart';
import '../app/ui/pages/setting/security_setting_page.dart';
import '../app/ui/pages/setting/setting_page.dart';
import '../app/ui/pages/setting/storage_setting_page.dart';
import '../app/ui/pages/setting/update_page.dart';
import '../app/ui/pages/unknow/unknown_page.dart';
import '../app/ui/pages/video/video_call_page.dart';
import '../app/ui/pages/wallet/wallet_page.dart';
import '../app/ui/pages/wallet/wallet_payment_page.dart';
import '../app/ui/pages/wallet/wallet_receive_page.dart';
import '../app/ui/pages/wallet/wallet_result_page.dart';
import '../app/ui/pages/wallet/wallet_transaction_detail_page.dart';
import '../app/ui/pages/wallet/wallet_transfer_page.dart';
import '../app/ui/pages/ai/ai_chat_page.dart';
import '../app/ui/pages/webview/webview_page.dart';
import 'app_route_auth.dart';
import 'app_route_guest.dart';
import 'app_routes.dart';
import '../app/controller/user_controller.dart';

/// 应用路由配置，定义所有页面路由及其子路由
/// 特性：
/// - 配置根路由（如登录、首页、WebView）和首页子路由（如消息、聊天信息）。
/// - 支持登录验证中间件，保护需要认证的页面。
/// - 提供未知路由处理，显示 404 页面。
/// - 统一页面过渡动画（300ms，easeInOut 曲线），增强用户体验。
class AppPages {
  /// 根据本地是否已有登录态决定冷启动路由（须先调用 [UserController.bootstrapFromStorage]）
  static String get initial =>
      UserController.hasPersistedSession ? Routes.HOME : Routes.LOGIN;
  static const _defaultTransitionDuration =
      Duration(milliseconds: 300); // 默认过渡动画时长
  static const _defaultCurve = Curves.easeInOut; // 默认过渡动画曲线

  /// 根路由列表
  static final rootRoutes = <GetPage>[
    /// 登录页面：用户登录界面
    GetPage(
      name: Routes.LOGIN,
      page: () => const LoginPage(),
      middlewares: [
        RouteGuestMiddleware(),
      ],
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// WebView 页面：展示外部网页内容
    GetPage(
      name: Routes.WEB_VIEW,
      page: () => const WebViewPage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 首页：应用主界面，包含消息、通讯录等功能入口
    GetPage(
      name: Routes.HOME,
      page: () => const HomePage(),
      middlewares: [
        RouteAuthMiddleware(), // 登录验证中间件，未登录时跳转到登录页面
      ],
      children: homeChildRoutes,
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),
  ];

  /// 首页子路由列表
  static final homeChildRoutes = <GetPage>[
    GetPage(
      name: Routes.NEARBY_PEOPLE,
      page: () => const NearbyPeoplePage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),
    GetPage(
      name: Routes.AI_CHAT,
      page: () => const AIChatPage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),
    // /// 会话页面：显示用户聊天会话列表（未启用）
    // GetPage(
    //   name: Routes.CHAT,
    //   page: () => ChatPage(),
    //   transitionDuration: _defaultTransitionDuration,
    //   curve: _defaultCurve,
    // ),

    /// 消息页面：显示具体聊天会话的消息列表和输入框
    GetPage(
      name: Routes.MESSAGE,
      page: MessagePage.new,
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 聊天信息页面：单聊详情
    GetPage(
      name: Routes.CHAT_INFO,
      page: () => const ChatInfoPage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 群聊详情与管理
    GetPage(
      name: Routes.GROUP_CHAT_INFO,
      page: () => const GroupChatInfoPage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 群公告
    GetPage(
      name: Routes.GROUP_ANNOUNCEMENT,
      page: () => const GroupAnnouncementPage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 邀请群成员
    GetPage(
      name: Routes.INVITE_GROUP_MEMBERS,
      page: () => const InviteGroupMembersPage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 添加好友页面：搜索和添加新好友
    GetPage(
      name: Routes.ADD_FRIEND,
      page: AddFriendPage.new,
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    // /// 通讯录页面：显示联系人列表（未启用）
    // GetPage(
    //   name: Routes.CONTACTS,
    //   page: () => ContactsPage(),
    //   transitionDuration: _defaultTransitionDuration,
    //   curve: _defaultCurve,
    // ),

    /// 好友资料页面：显示好友的详细信息
    GetPage(
      name: Routes.FRIEND_PROFILE,
      page: () => const FriendProfilePage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 好友设置页：编辑备注 / 删除联系人（由资料页右上角「···」进入）
    GetPage(
      name: Routes.FRIEND_SETTINGS,
      page: () => const FriendSettingsPage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 好友表单：发送请求 / 审批 / 备注
    GetPage(
      name: Routes.FRIEND_FORM,
      page: () => const FriendFormPage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 我的二维码页面：展示用户二维码以便添加好友
    GetPage(
      name: Routes.MY_QR_CODE,
      page: () => const MyQRCodePage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 好友请求页面：处理收到的好友请求
    GetPage(
      name: Routes.FRIEND_REQUESTS,
      page: () => const FriendRequestsPage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 扫一扫页面：扫描二维码添加好友或处理其他操作
    GetPage(
      name: Routes.SCAN,
      page: () => const ScanPage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 搜索页面：搜索用户、群聊或消息
    GetPage(
      name: Routes.SEARCH,
      page: () => const SearchPage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 已登录设备（此刻在线的端，可踢下线）
    GetPage(
      name: Routes.DEVICES,
      page: () => const DevicesPage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 会话内消息搜索结果
    GetPage(
      name: Routes.CHAT_MESSAGE_SEARCH,
      page: () => const ChatMessageSearchPage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 搜索分类完整结果
    GetPage(
      name: Routes.SEARCH_CATEGORY,
      page: () => const SearchCategoryPage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 群聊列表
    GetPage(
      name: Routes.GROUPS_LIST,
      page: () => const GroupsListPage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 创建群聊
    GetPage(
      name: Routes.CREATE_GROUP,
      page: () => const CreateGroupPage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 用户资料页面
    GetPage(
      name: Routes.USER_PROFILE,
      page: UserProfilePage.new,
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 视频通话页面
    GetPage(
      name: Routes.VIDEO_CALL,
      page: () => const VideoCallPage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 钱包页面
    GetPage(
      name: Routes.WALLET,
      page: () => const WalletPage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 转账页面
    GetPage(
      name: Routes.TRANSFER,
      page: () => const WalletTransferPage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 支付页面
    GetPage(
      name: Routes.PAYMENT,
      page: () => const WalletPaymentPage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 交易详情页面
    GetPage(
      name: Routes.TRANSACTION_DETAIL,
      page: () => const WalletTransactionDetailPage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 交易结果页面
    GetPage(
      name: Routes.WALLET_RESULT,
      page: () => const WalletResultPage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 收款页面
    GetPage(
      name: Routes.WALLET_RECEIVE,
      page: () => const WalletReceivePage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 图片预览页面
    /// 使用 noTransition 配合 Hero 动画，避免过渡动画冲突
    GetPage(
      name: Routes.PHOTO_PREVIEW,
      page: () => const PhotoPreviewPage(),
      transitionDuration: Duration.zero,
      transition: Transition.noTransition,
    ),

    /// 视频播放页面
    GetPage(
      name: Routes.VIDEO_PREVIEW,
      page: () => const VideoPlayerPage(),
    ),

    /// 设置页面
    GetPage(
      name: Routes.SETTING,
      page: () => const SettingPage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
      children: settingChildRoutes,
    ),
  ];

  /// 设置子路由列表
  static final settingChildRoutes = <GetPage>[
    /// 账号与安全设置
    GetPage(
      name: '/security',
      page: () => const SecuritySettingPage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 账号限制/处罚申诉
    GetPage(
      name: '/punishments',
      page: () => const PunishmentPage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 消息通知设置
    GetPage(
      name: '/notification',
      page: () => const NotificationSettingPage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 多语言设置
    GetPage(
      name: '/language',
      page: () => const LanguageSettingPage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 存储管理设置
    GetPage(
      name: '/storage',
      page: () => const StorageSettingPage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 关于页面
    GetPage(
      name: '/about',
      page: () => const AboutPage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),

    /// 检查更新页面
    GetPage(
      name: '/update',
      page: () => const UpdatePage(),
      transitionDuration: _defaultTransitionDuration,
      curve: _defaultCurve,
    ),
  ];

  /// 未知路由：处理无效路由，显示 404 页面
  static final unknownRoute = GetPage(
    name: Routes.UNKNOWN,
    page: () => const UnknownView(),
    transitionDuration: _defaultTransitionDuration,
    curve: _defaultCurve,
  );
}
