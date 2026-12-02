import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:floor/floor.dart' show Callback;
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:workmanager/workmanager.dart';

import 'app/database/app_database.dart';
import 'binding/app_bindings.dart';
import 'config/app_config.dart';
import 'utils/twemoji.dart';
import 'i18n/app_trans.dart';
import 'app/controller/user_controller.dart';
import 'routes/app_pages.dart';
import 'theme/app_theme_data.dart';

Future<void> main() async {
  final initialRoute = await initApp();
  runApp(MyApp(initialRoute: initialRoute));
}

/// 应用初始化函数
///
/// 执行以下初始化操作：
/// 1. 配置开发环境SSL证书（仅调试模式）
/// 2. 初始化Flutter绑定
/// 3. 初始化本地存储
/// 4. 配置自定义日志
/// 5. 初始化数据库
/// 6. 初始化后台任务管理器
/// 返回冷启动初始路由（已登录 → 首页，否则 → 登录页）
Future<String> initApp() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 边到边显示：Android 15(API 35) 起系统强制 edge-to-edge，不主动适配会出现
  // 内容被状态栏/导航栏遮挡或留出难看的纯色条。状态栏与导航栏透明后，
  // 由各页面的 AppBar 按主题自动决定图标明暗（Flutter 已内建）。
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
  ));

  await dotenv.load(fileName: '.env');

  AppConfig.init();
  AppConfig.printConfig();

  // 配置SSL证书（仅调试模式，用于开发环境）
  if (AppConfig.isDebug) {
    HttpOverrides.global = GlobalHttpOverrides();
  }

  // 初始化GetStorage本地存储
  await GetStorage.init();

  // 读入 Twemoji 资源清单（emoji 图片化，跨端字形一致）。失败也不阻断——会优雅退化成原生 emoji。
  await Twemoji.init();

  // 预读本地登录态，供冷启动初始路由使用
  await UserController.bootstrapFromStorage();

  // 配置自定义日志输出
  Get.config(
    enableLog: AppConfig.isDebug,
    logWriterCallback: customLogWriter,
  );

  // 初始化数据库并注册到依赖注入容器
  final database = await $FloorAppDatabase
      .databaseBuilder(AppConfig.databaseName)
      // 运行时 schema（FTS 虚拟表 + chats 覆盖索引）在每次打开时幂等确保，一处同时覆盖
      // 「新装」与「升级」两条路径（floor 的 @Fts4/@Index 覆盖不到，见 ensureRuntimeSchema）。
      .addCallback(const Callback(onOpen: ensureRuntimeSchema))
      .addMigrations(appDatabaseMigrations)
      .build();
  Get.put<AppDatabase>(database, permanent: true);

  // 初始化后台任务管理器
  await Workmanager().initialize(
    callbackDispatcher,
    // ignore: deprecated_member_use — workmanager 的 isInDebugMode 迁移路径随版本变动，待锁定版本后再改
    isInDebugMode: AppConfig.isDebug,
  );

  return AppPages.initial;
}

/// tips : 所有类启动 都需要 注意 优先级，否则可能初始化失败找不到类
class MyApp extends StatelessWidget {
  const MyApp({super.key, required this.initialRoute});

  final String initialRoute;

  @override
  Widget build(BuildContext context) {
    final localeCode = GetStorage().read<String>('app_locale');
    final initialLocale = localeCode == 'en_US'
        ? const Locale('en', 'US')
        : const Locale('zh', 'CN');
    return GetMaterialApp(
      // 标题
      title: 'Lucky App',
      // 初始化绑定
      initialBinding: AppAllBinding(),
      // 初始路由
      initialRoute: initialRoute,
      // 路由
      getPages: AppPages.rootRoutes,
      // 路由
      unknownRoute: AppPages.unknownRoute,
      routingCallback: routingCallback,
      // 统一页面过渡样式：cupertino 横滑（含视差）在 iOS/Android 观感一致且平滑，
      // 取代 Android 默认的 Zoom 过渡（首帧有重活时更易放大掉帧感）。各页时长/曲线仍由
      // AppPages 的 transitionDuration/curve 决定（此处只定「样式」这一层）。
      defaultTransition: Transition.cupertino,
      // 国际化配置
      translations: AppTranslations(),
      // 默认语言
      locale: initialLocale,
      // 备用语言
      fallbackLocale: const Locale('en', 'US'),

      // 添加本地化代理
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],

      // 添加支持的语言
      supportedLocales: const [
        Locale('zh', 'CN'),
        Locale('en', 'US'),
      ],

      // 主题
      theme: AppThemeData.lightTheme,
      darkTheme: AppThemeData.darkTheme,
      themeMode: ThemeMode.system,

      // 全局滚动行为：让每个列表自动拿到当前平台的正确手感
      // （iOS 回弹 + Cupertino 滚动条，Android 边缘辉光），无需逐个列表指定 physics。
      scrollBehavior: const AppScrollBehavior(),

      // 全局字体缩放钳制：系统字号调到最大时（可到 1.3~2.0 倍）会把气泡和列表撑爆，
      // 这里限制在 [0.9, 1.2]，既尊重用户的无障碍设置又不破坏布局。
      builder: (context, child) {
        final mediaQuery = MediaQuery.of(context);
        return MediaQuery(
          data: mediaQuery.copyWith(
            textScaler: mediaQuery.textScaler.clamp(
              minScaleFactor: 0.9,
              maxScaleFactor: 1.2,
            ),
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },

      // 去除debug 标志
      debugShowCheckedModeBanner: false,
    );
  }
}

/// 平台自适应滚动行为。
///
/// Flutter 默认只在桌面端启用鼠标拖拽滚动，移动端触摸即可；这里额外允许触控板/触摸笔拖拽，
/// 并保留各平台默认的越界效果（iOS 回弹 / Android 辉光）——不要硬编码 BouncingScrollPhysics，
/// 那会让 Android 用户拿到一套错误的手感。
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
      };
}

/// 路由回调函数
///
/// 在路由变化时被调用，可用于：
/// - 页面埋点统计
/// - 权限检查
/// - 页面切换动画
/// - 日志记录
void routingCallback(Routing? routing) {
  if (routing == null) return;

  // 记录路由变化（仅调试模式）
  if (AppConfig.isDebug) {
    Get.log('📍 路由变化: ${routing.current}');
  }

  // TODO: 可在此处添加页面埋点、权限检查等业务逻辑
  // 示例：
  // if (routing.current == '/premium_feature') {
  //   checkUserPermission();
  // }
}

/// 后台任务调度器
///
/// 处理后台定时任务，如：
/// - 消息同步
/// - 数据清理
/// - 状态更新
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) {
    debugPrint('🔄 后台任务执行: $task');

    // TODO: 根据任务类型执行不同的后台操作
    // 示例：
    // switch (task) {
    //   case 'syncMessages':
    //     return syncMessagesInBackground();
    //   case 'cleanCache':
    //     return cleanCacheInBackground();
    // }

    return Future.value(true);
  });
}

/// 自定义日志输出函数
///
/// 功能：
/// - 格式化日志输出，包含时间戳、文件信息
/// - 仅在调试模式下执行详细日志处理
/// - 生产环境仅输出错误日志
///
/// 参数：
/// - [text] 日志内容
/// - [isError] 是否为错误日志
void customLogWriter(String text, {bool isError = false}) {
  // 生产环境：仅输出错误日志
  if (!AppConfig.isDebug) {
    if (isError) {
      debugPrint('❌ $text');
    }
    return;
  }

  // 开发环境：格式化输出详细日志
  final now = DateTime.now();
  final formattedTime = _formatDateTime(now);
  final fileInfo = _extractFileInfo();

  final icon = isError ? '❌' : '✅';
  final logText = '$icon [$formattedTime] ($fileInfo) $text';

  debugPrint(logText);
}

/// 格式化时间
String _formatDateTime(DateTime dateTime) {
  return '${dateTime.year}-'
      '${dateTime.month.toString().padLeft(2, '0')}-'
      '${dateTime.day.toString().padLeft(2, '0')} '
      '${dateTime.hour.toString().padLeft(2, '0')}:'
      '${dateTime.minute.toString().padLeft(2, '0')}:'
      '${dateTime.second.toString().padLeft(2, '0')}';
}

/// 从堆栈信息中提取文件名和行号
String _extractFileInfo() {
  try {
    final stackTrace = StackTrace.current.toString();
    final frames = stackTrace.split('\n');

    // 跳过前几帧（通常是日志函数本身的调用）
    if (frames.length > 2) {
      final frame = frames[2];
      final regex = RegExp(r'\((.*?):(\d+):(\d+)\)');
      final match = regex.firstMatch(frame);

      if (match != null) {
        final filePath = match.group(1) ?? '';
        final lineNumber = match.group(2) ?? '0';

        // 只保留文件名（不包含完整路径）
        final fileName = filePath.split('/').last;
        return '$fileName:$lineNumber';
      }
    }
  } catch (e) {
    // 忽略堆栈解析错误，避免日志功能本身出错
  }

  return 'Unknown:0';
}

/// 全局HTTP覆写配置
///
/// ⚠️ 仅用于开发环境！
///
/// 功能：忽略SSL证书验证，方便开发调试
/// 注意：生产环境必须移除此配置，否则存在安全风险
class GlobalHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);

    // 纵深防御：仅在 debug 编译期放行自签/无效证书。
    // 即便本类将来被误接线到外层 kDebugMode 守卫之外，release 也恒不削弱 TLS 校验。
    if (AppConfig.isDebug) {
      client.badCertificateCallback =
          (X509Certificate cert, String host, int port) => true;
    }

    return client;
  }
}
