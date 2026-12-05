import 'package:flutter/material.dart';

import '../models/beta.dart';
import '../widgets/feedback_form.dart';

/// 提交 / 修改众测反馈。
///
/// 表单本身由共享组件 [FeedbackForm] 渲染，这里只传入口参数：
/// 可选项目、默认项目、编辑对象、回访关联。
/// 传入 [editItem] 时为「撤回后修改」模式：表单预填原内容，提交走 update。
class BetaSubmitPage extends StatelessWidget {
  const BetaSubmitPage({
    super.key,
    this.projects = const [],
    this.initialProjectId = 'general',
    this.editItem,
    this.revisitOf = '',
  });

  final List<BetaProject> projects;
  final String initialProjectId;
  final BetaItemDetail? editItem;

  /// 回访场景：预选要关联的原反馈 id。
  final String revisitOf;

  @override
  Widget build(BuildContext context) {
    return FeedbackForm(
      projects: projects,
      initialProjectId: initialProjectId,
      editItem: editItem,
      initialRevisitOf: revisitOf,
    );
  }
}
