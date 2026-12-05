import 'package:flutter/material.dart';

import '../widgets/feedback_form.dart';

/// 在测试项目里提交一条「众测反馈」。
///
/// 表单本身由共享组件 [FeedbackForm] 渲染，这里只传入口参数：
/// 测试专区的项目 id / 名称，以及回访场景下预选的原反馈 id。
///
/// 如果管理员对某条旧反馈发起了回访，这里可以把它选为「关联原反馈」，
/// 提交后原反馈会自动标记为已回访并结算回访积分。
class TestFeedbackPage extends StatelessWidget {
  const TestFeedbackPage({
    super.key,
    required this.projectId,
    required this.projectName,
    this.initialRevisitOf = '',
  });

  final String projectId;
  final String projectName;
  final String initialRevisitOf;

  @override
  Widget build(BuildContext context) {
    return FeedbackForm(
      fromTestZone: true,
      projectId: projectId,
      projectName: projectName,
      initialRevisitOf: initialRevisitOf,
    );
  }
}
