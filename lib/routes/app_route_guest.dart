import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../app/controller/user_controller.dart';
import 'app_routes.dart';

/// 已登录用户访问登录页时重定向到首页
class RouteGuestMiddleware extends GetMiddleware {
  @override
  RouteSettings? redirect(String? route) {
    final user = Get.find<UserController>();
    if (user.isLoggedIn || UserController.hasPersistedSession) {
      return const RouteSettings(name: Routes.HOME);
    }
    return null;
  }
}
