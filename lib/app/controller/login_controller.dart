import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';

import '../../routes/app_routes.dart';
import '../../utils/slider_captcha.dart';
import '../../utils/validator.dart';
import '../api/api_service.dart';
import '../core/base/base_controller.dart';
import '../models/auth.dart';
import 'user_controller.dart';

/// 登录类型枚举
enum AuthType {
  /// 密码登录
  password,

  /// 验证码登录
  verifyCode,
}

/// 登录控制器
///
/// 功能：
/// - 密码/验证码登录
/// - 凭证安全存储
/// - 验证码倒计时
/// - 输入验证
class LoginController extends BaseController
    with GetSingleTickerProviderStateMixin {
  // ==================== 常量定义 ====================

  static const _keySavedUsername = 'saved_username';
  static const _keySavedPassword = 'saved_password';
  static const _countdownSeconds = 60; // 验证码倒计时（秒）

  // 依赖注入
  final _secureStorage = const FlutterSecureStorage();
  late final UserController _userController;

  // 控制器和响应式状态
  late final TabController tabController; // 切换密码/验证码登录
  final TextEditingController principalController =
      TextEditingController(); // 用户名或手机号
  final TextEditingController credentialsController =
      TextEditingController(); // 密码或验证码
  final RxBool rememberCredentials = false.obs; // 是否记住密码
  final RxBool canSendCode = true.obs; // 是否可发送验证码
  final RxInt countDown = _countdownSeconds.obs; // 验证码倒计时
  final RxInt activeTabIndex = 0.obs; // 当前激活的 Tab 索引
  final RxBool sliderVisible = false.obs; // 滑动验证码是否展开
  final RxBool isPreparingCaptcha = false.obs; // 是否正在签发 challenge
  final RxBool isSendingCode = false.obs; // 是否正在发送短信
  Timer? countdownTimer; // 验证码倒计时定时器

  // 当前滑动验证码 challenge（一次性消费，与 [_captchaPhone] 绑定）
  SliderCaptchaChallenge? _challenge;
  String _captchaPhone = '';

  /// 当前登录类型
  AuthType get currentAuthType =>
      activeTabIndex.value == 0 ? AuthType.password : AuthType.verifyCode;

  @override
  void onInit() {
    super.onInit();

    /// 初始化依赖和控制器
    _userController = Get.find<UserController>();
    tabController = TabController(length: 2, vsync: this);
    tabController.addListener(_handleTabChange);
    principalController.addListener(_handlePrincipalChanged);

    /// 加载公钥和已保存的凭证
    _loadPublicKey();
    _loadSavedCredentials();
  }

  @override
  void onClose() {
    /// 清理资源
    countdownTimer?.cancel();
    tabController.removeListener(_handleTabChange);
    tabController.dispose();
    principalController.removeListener(_handlePrincipalChanged);
    principalController.dispose();
    credentialsController.dispose();
    super.onClose();
  }

  // --- 登录处理 ---

  /// 处理登录请求
  Future<void> handleLogin() async {
    if (isLoading.value) return;

    if (!_validateInput()) return;

    isLoading.value = true;
    try {
      final authType = currentAuthType == AuthType.password ? 'form' : 'sms';
      final success = await _userController.login(
        principalController.text,
        credentialsController.text,
        authType,
      );

      if (success) {
        if (currentAuthType == AuthType.password) {
          await _handleCredentialsStorage();
        }
        await _navigateToHome();
      } else if (_userController.lastLoginChallenge != null) {
        // 异地/新设备：服务端返回挑战而非令牌，走短信二次验证补签
        await _handleLoginChallenge(_userController.lastLoginChallenge!);
      }
    } catch (e) {
      showError(e);
    } finally {
      isLoading.value = false;
    }
  }

  /// 异地/新设备登录挑战：自动向绑定手机发码 → 弹框输码 → 校验通过后按常规登录落地。
  Future<void> _handleLoginChallenge(LoginResponse challenge) async {
    final ticket = challenge.verifyTicket!;
    try {
      final smsResult = await ApiService.to.loginVerifySms(ticket);
      if (!smsResult.isSuccess) {
        showError('验证码发送失败，请稍后重试');
        return;
      }
    } catch (e) {
      showError('验证码发送失败，请稍后重试');
      return;
    }

    final code = await _promptVerifyCode(challenge);
    if (code == null || code.isEmpty) return; // 用户放弃

    final verified = await _userController.verifyLogin(ticket, code);
    if (verified) {
      if (currentAuthType == AuthType.password) {
        await _handleCredentialsStorage();
      }
      await _navigateToHome();
    } else {
      showError('验证失败，请检查验证码后重试');
    }
  }

  /// 验证码输入对话框（挑战流专用，轻量实现不引新依赖）。
  Future<String?> _promptVerifyCode(LoginResponse challenge) {
    final codeController = TextEditingController();
    final title = challenge.verifyReason == 'NEW_REGION' ? '异地登录验证' : '新设备登录验证';
    return Get.dialog<String>(
      AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('验证码已发送至 ${challenge.maskedMobile ?? '****'}'),
            const SizedBox(height: 12),
            TextField(
              controller: codeController,
              keyboardType: TextInputType.number,
              maxLength: 8,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: '请输入短信验证码',
                counterText: '',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: null),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Get.back(result: codeController.text.trim()),
            child: const Text('验证'),
          ),
        ],
      ),
      barrierDismissible: false,
    );
  }

  // --- 验证码管理 ---

  /// 请求发送验证码：先签发滑动验证码 challenge，滑块通过后才真正发短信。
  ///
  /// 后端 `/api/auth/sms` 要求携带完整的滑动验证证明（challengeId/token/耗时/距离/轨迹/签名），
  /// 缺任一项直接 400，故此处只负责展开滑块，短信在 [solveSliderCaptcha] 里发。
  Future<void> sendVerificationCode() async {
    if (!canSendCode.value) {
      showError('请等待倒计时结束');
      return;
    }
    if (sliderVisible.value || isPreparingCaptcha.value) return;

    final phone = principalController.text.trim();
    final phoneError = Validator.validatePhone(phone);
    if (phoneError != null) {
      showError(phoneError);
      return;
    }

    _resetSlider();
    isPreparingCaptcha.value = true;
    try {
      final challenge = await _userController.issueSliderCaptcha(phone);
      if (challenge == null || !challenge.isValid) {
        showError('获取验证码失败，请重试');
        return;
      }
      _challenge = challenge;
      _captchaPhone = phone;
      sliderVisible.value = true;
    } catch (e) {
      showError(e);
    } finally {
      isPreparingCaptcha.value = false;
    }
  }

  /// 滑块拖到底后的回调：签名轨迹 → 发送短信 → 启动倒计时。
  Future<void> solveSliderCaptcha(
    int distance,
    int durationMs,
    String track,
  ) async {
    final challenge = _challenge;
    final phone = _captchaPhone;
    if (challenge == null || phone.isEmpty) {
      _resetSlider();
      return;
    }

    isSendingCode.value = true;
    try {
      final solution = SliderCaptchaSolution(
        challengeId: challenge.challengeId,
        token: challenge.token,
        durationMs: durationMs,
        distance: distance,
        track: track,
        signature: SliderCaptchaSigner.sign(
          token: challenge.token,
          challengeId: challenge.challengeId,
          phone: phone,
          distance: distance,
          durationMs: durationMs,
          track: track,
        ),
      );

      final sent = await _userController.sendVerificationCode(
        phone: phone,
        captcha: solution,
      );
      if (!sent) {
        // challenge 一次性消费，失败后必须重新签发，不能拿旧的重试
        _resetSlider();
        return;
      }

      showSuccess('验证码已发送');
      _resetSlider();
      _startCountdown();
    } catch (e) {
      showError(e);
      _resetSlider();
    } finally {
      isSendingCode.value = false;
    }
  }

  /// 手机号变更时作废已展开的滑块（challenge 与手机号绑定）
  void _handlePrincipalChanged() {
    if (!sliderVisible.value || isSendingCode.value) return;
    if (principalController.text.trim() == _captchaPhone) return;
    _resetSlider();
  }

  void _resetSlider() {
    sliderVisible.value = false;
    _challenge = null;
    _captchaPhone = '';
  }

  /// 开始验证码倒计时
  void _startCountdown() {
    canSendCode.value = false;
    countDown.value = _countdownSeconds;

    countdownTimer?.cancel();
    countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (countDown.value == 0) {
        timer.cancel();
        canSendCode.value = true;
      } else {
        countDown.value--;
      }
    });
  }

  // --- 凭证管理 ---

  /// 加载保存的凭证
  Future<void> _loadSavedCredentials() async {
    try {
      final credentials = await _getSavedCredentials();
      if (credentials != null) {
        principalController.text = credentials['username']!;
        credentialsController.text = credentials['password']!;
        rememberCredentials.value = true;
        if (tabController.index != 0) {
          tabController.animateTo(0);
        }
      }
    } catch (e) {
      showError(e);
    }
  }

  /// 保存登录凭证
  Future<void> _saveCredentials(String username, String password) async {
    await _secureStorage.write(key: _keySavedUsername, value: username);
    await _secureStorage.write(key: _keySavedPassword, value: password);
  }

  /// 获取保存的凭证
  Future<Map<String, String>?> _getSavedCredentials() async {
    final username = await _secureStorage.read(key: _keySavedUsername);
    final password = await _secureStorage.read(key: _keySavedPassword);

    if (username != null && password != null) {
      return {'username': username, 'password': password};
    }
    return null;
  }

  /// 清除保存的凭证
  Future<void> _clearSavedCredentials() async {
    await _secureStorage.delete(key: _keySavedUsername);
    await _secureStorage.delete(key: _keySavedPassword);
  }

  /// 处理 Tab 切换，清空输入框
  void _handleTabChange() {
    activeTabIndex.value = tabController.index;
    if (tabController.indexIsChanging) {
      principalController.clear();
      credentialsController.clear();
      _resetSlider();
    }
  }

  /// 加载公钥
  Future<void> _loadPublicKey() async {
    await _userController.getPublicKey();
  }

  /// 处理凭证存储逻辑
  Future<void> _handleCredentialsStorage() async {
    if (rememberCredentials.value) {
      await _saveCredentials(
        principalController.text,
        credentialsController.text,
      );
    } else {
      await _clearSavedCredentials();
    }
  }

  /// 跳转到主页
  Future<void> _navigateToHome() async {
    Get.offNamed(Routes.HOME);
  }

  /// 验证输入是否有效
  bool _validateInput() {
    final principal = principalController.text.trim();
    final credentials = credentialsController.text.trim();

    // 检查是否为空
    if (principal.isEmpty || credentials.isEmpty) {
      final message =
          currentAuthType == AuthType.password ? '请输入账号和密码' : '请输入手机号和验证码';
      showError(message);
      return false;
    }

    // 验证码登录时，验证手机号格式
    if (currentAuthType == AuthType.verifyCode) {
      final phoneError = Validator.validatePhone(principal);
      if (phoneError != null) {
        showError(phoneError);
        return false;
      }
    }

    // 密码登录时，验证密码格式
    if (currentAuthType == AuthType.password) {
      final passwordError = Validator.validatePassword(credentials);
      if (passwordError != null) {
        showError(passwordError);
        return false;
      }
    }

    return true;
  }
}
