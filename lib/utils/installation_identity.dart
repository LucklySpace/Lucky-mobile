import 'package:get_storage/get_storage.dart';
import 'package:uuid/uuid.dart';

/// 安装级稳定标识：登录设备识别与发布灰度共用，清应用数据或重装后自然更新。
class InstallationIdentity {
  InstallationIdentity._();

  static const _key = 'device_fingerprint';

  static String get value {
    final storage = GetStorage();
    var id = storage.read<String>(_key);
    if (id == null || id.isEmpty) {
      id = const Uuid().v4().replaceAll('-', '');
      storage.write(_key, id);
    }
    return id;
  }
}
