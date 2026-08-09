# Lucky Mobile 正式打包

移动端脚本统一处理生产 `.env`、版本号、构建号、发布渠道、正式签名、符号文件和最终产物清单。构建期间会临时写入项目根目录 `.env`，无论成功或失败都会恢复原文件。

## 准备生产环境

```shell
cp .env.production.example .env.production
```

生产配置必须使用非本机 `API_HOST`、有效端口、`ENVIRONMENT=prod` 和 `USE_HTTPS=true`。

Android 签名可使用本地文件：

```shell
cp android/key.properties.example android/key.properties
```

也可由 CI Secret 注入，环境变量优先级更高：

```shell
export ANDROID_KEYSTORE_PATH=/secure/upload-keystore.jks
export ANDROID_KEYSTORE_PASSWORD=******
export ANDROID_KEY_ALIAS=upload
export ANDROID_KEY_PASSWORD=******
```

release Gradle 任务不再回退使用 debug key；缺少任一签名参数或 keystore 不存在都会立即失败。

## Android

官网 APK：

```shell
scripts/package-release.sh android-apk \
  --version 1.2.3 --build-number 123 --channel stable
```

按 ABI 拆分 APK：

```shell
scripts/package-release.sh android-apk \
  --version 1.2.3 --build-number 123 --channel stable --split-per-abi
```

Google Play AAB：

```shell
scripts/package-release.sh android-aab \
  --version 1.2.3 --build-number 123 --channel store --variant store
```

## iOS

```shell
scripts/package-release.sh ios \
  --version 1.2.3 --build-number 123 --channel store --variant store \
  --export-method app-store
```

`--export-method` 支持 `app-store`、`ad-hoc`、`development`、`enterprise`。IPA 必须在已配置证书和 provisioning profile 的 macOS 构建机上生成。

## 其他选项与产物

- `all`：依次构建 APK、AAB 和 IPA。
- `--env <file>`：指定生产环境文件，默认 `.env.production`。
- `--obfuscate`：启用 Dart 混淆并保留符号文件。
- `--skip-checks`：跳过 `flutter pub get` 和 `flutter analyze`，仅建议已完成同等 CI 校验时使用。
- `--dry-run`：只校验非敏感配置并打印构建计划。

安装包会汇总到 `release/lucky-mobile/<version>+<build>/<channel>/`，并生成包含文件大小和 SHA-256 的 `release-manifest.json`。上传 `lucky-cloud` 时，APK/AAB/IPA 的版本、构建号、渠道、variant 和架构应与该清单保持一致。
