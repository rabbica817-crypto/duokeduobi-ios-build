/// 客户端版本号的唯一来源。
///
/// 注意：Shorebird 是拿 pubspec.yaml 里的 `version:` 决定 versionName/versionCode 的，
/// 这个文件只负责「界面上显示的版本」和「上报给后端的版本」，两边必须手动保持一致。
/// 改版本时动两处：pubspec.yaml 的 `version: X.Y.Z+N` 和这里的两个常量。
///
/// ⚠️ 关于 versionCode（`+` 后面那个数字）的教训：
/// 之前用 `flutter build apk` 出过一个 `1.0.0+2001`（versionCode=2001）的包，
/// 后来 Shorebird 按 `1.0.4+4` 打了 versionCode=4 的包，装的时候 Android 判定为
/// 降级安装，直接报「版本过低」把包挡在门外。所以 versionCode 只能涨不能跌，
/// 且必须始终大于 2001。2.0.0 用 2100，2.1.0 用 2200，3.0.0 用 3000，
/// 3.0.1 用 3010，只能一路往上加。
///
/// 3.0.0 起内置整包自更新（lib/services/apk_updater.dart）：
/// 「检查更新」除了查 Shorebird 补丁，还会去下载页读论坛版最新版本的直链，
/// 有新整包就下载（优先差分合并）、校验 sha256 后拉起系统安装器。
/// 原生部分（读安装包路径、装 APK）在 MainActivity 的 bbsgo/apk 通道里，
/// 是基线包的一部分 —— 补丁改不了原生代码，所以这些能力必须随整包发出去。
library;

/// 测试服构建：固定 8.8.8（versionCode 88800），与正式服同一个包名覆盖安装。
/// 构建命令：`flutter build apk --dart-define=BBSGO_TEST_BUILD=true`
/// 同时需要把 pubspec.yaml 的 version 改成 8.8.8+88800。
const bool kIsTestBuild =
    bool.fromEnvironment('BBSGO_TEST_BUILD', defaultValue: false);

/// 正式服版本基准（scripts/check-version.mjs 读这两个常量做一致性检查）。
const String kBaseAppVersion = '3.6.0';
const int kBaseAppBuild = 3600;

const String kAppVersion = kIsTestBuild ? '8.8.8' : kBaseAppVersion;
const int kAppBuild = kIsTestBuild ? 88800 : kBaseAppBuild;

/// 直接给界面用的文案，例如 `v2.1.0`。
const String kAppVersionLabel = 'v$kAppVersion';

/// 给后端上报用，例如 `2.1.0`。
const String kAppVersionString = kAppVersion;

/// 热更新补丁号**不再在这里手写**。
///
/// 以前用 `kHotPatchNumber` 手动 +1，靠页脚 `· 热更 L1` 肉眼确认补丁生效，
/// 但那是「我以为的补丁号」，改一次要重发一次包。
/// 现在改成从 Shorebird 更新器读**运行时真实补丁号**：
///   `PatchUpdater.instance.currentPatch`（见 services/patch_updater.dart）
/// 页脚显示的永远是进程实际在跑的补丁，不用再维护这个常量。

/// 把 Shorebird 的真实补丁号换算成界面上显示的「L几」。
///
/// 补丁号是这条 release 线上从 1 开始累加的，而页脚想表达的是
/// 「基线之后第几次热更」：1 号是基线后的第一条（还没到 L1，返回 0 不显示），
/// 2 号显示 L1，3 号显示 L2，以此类推。
int testPatchDisplayLevel(int patch) {
  final level = patch - 1;
  return level > 0 ? level : 0;
}
