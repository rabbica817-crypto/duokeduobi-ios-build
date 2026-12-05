/// 功能开关。
///
/// 埋点在这里的功能，代码路径完整但默认关闭，界面上没有入口。
/// 需要开启时发一个 Shorebird 补丁改这里的 bool 即可，不用重发整包。
///
/// 想加新开关就往下加一个 const bool，补丁改一个值就能上线。
class AppFeatures {
  AppFeatures._();

  /// 换头像功能。
  /// 代码链路完整（ImagePicker → upload → update_avatar → Session.refresh），
  /// 但默认关闭，me_page.dart 的头像区域不会有点击入口。
  static const bool enableAvatarChange = true;
}
