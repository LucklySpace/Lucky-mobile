// ignore_for_file: constant_identifier_names — 路由常量沿用 SCREAMING_CASE 约定，改名需改全项目每处引用
/// 应用路由常量定义类
abstract class Routes {
  /// 未知路由
  static const UNKNOWN = '/unknown';

  /// 首页
  static const HOME = '/home';

  /// 登录
  static const LOGIN = '/login';

  /// 会话
  static const CHAT = '/chat';

  /// 通讯录
  static const CONTACTS = '/contacts';

  /// 添加好友
  static const ADD_FRIEND = '/add_friend';

  /// 好友请求
  static const FRIEND_REQUESTS = '/friend_requests';

  /// 消息
  static const MESSAGE = '/message';

  /// 聊天信息
  static const CHAT_INFO = '/chat_info';

  /// 通讯录
  static const CONTACT = '/contact';

  /// 搜索
  static const SEARCH = '/search';

  /// 设置
  static const SETTING = '/setting';

  /// webview
  static const WEB_VIEW = '/web_view';

  /// 我的二维码
  static const MY_QR_CODE = '/my_qr_code';

  /// 扫一扫
  static const SCAN = '/scan';

  /// 登录授权 只在扫一扫中使用
  static const LOGIN_AUTHORIZATION = '/login_authorization';

  /// 好友信息
  static const FRIEND_PROFILE = '/friend_profile';

  /// 好友设置（编辑备注 / 删除联系人）
  static const FRIEND_SETTINGS = '/friend_settings';

  /// 好友表单（请求/审批/备注）
  static const FRIEND_FORM = '/friend_form';

  /// 用户资料
  static const USER_PROFILE = '/user_profile';

  /// 视频通话
  static const VIDEO_CALL = '/video_call';

  /// 钱包
  static const WALLET = '/wallet';

  /// 支付
  static const PAYMENT = '/payment';

  /// 转账
  static const TRANSFER = '/transfer';

  /// 交易详情
  static const TRANSACTION_DETAIL = '/transaction_detail';

  /// 交易结果
  static const WALLET_RESULT = '/wallet_result';

  /// 收款
  static const WALLET_RECEIVE = '/wallet_receive';

  /// 图片预览
  static const PHOTO_PREVIEW = '/photo_preview';
  static const VIDEO_PREVIEW = '/video_preview';

  /// 群聊列表
  static const GROUPS_LIST = '/groups_list';

  /// 创建群聊
  static const CREATE_GROUP = '/create_group';

  /// 群聊详情
  static const GROUP_CHAT_INFO = '/group_chat_info';
  static const GROUP_ANNOUNCEMENT = '/group_announcement';

  /// 邀请群成员
  static const INVITE_GROUP_MEMBERS = '/invite_group_members';

  /// 搜索分类结果
  static const CHAT_MESSAGE_SEARCH = '/chat_message_search';
  static const SEARCH_CATEGORY = '/search_category';

  /// 已登录设备
  static const DEVICES = '/devices';

  /// AI 对话
  static const AI_CHAT = '/ai_chat';

  /// 附近的人
  static const NEARBY_PEOPLE = '/nearby_people';
}
