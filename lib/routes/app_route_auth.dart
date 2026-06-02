import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../app/controller/user_controller.dart';
import 'app_routes.dart';

/// 路由鉴权中间件
class RouteAuthMiddleware extends GetMiddleware {
  @override
  //需要实现系统的该方法
  RouteSettings? redirect(String? route) {
    final userController = Get.find<UserController>();
    if (userController.isLoggedIn || UserController.hasPersistedSession) {
      return null;
    }

    Get.log('❌ 未登录，跳转登录页');
    return const RouteSettings(name: Routes.LOGIN);
  }
}
