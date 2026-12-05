import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../api/api_exception.dart';
import '../api/config.dart';
import '../api/endpoints.dart';
import '../models/activity.dart';
import '../state/session.dart';
import '../theme/app_theme.dart';
import '../widgets/app_scaffold.dart';
import 'login_page.dart';

/// 问卷页（Flutter 全屏 v1）。
///
/// 结构：封面 → 标题 / 说明 → 题目 → 提交。
/// 必答题没填时提交会定位并高亮到第一道漏填的题，而不是只弹一句「请完善」。
/// 每人限填一次，服务端二次校验；已提交进来的话直接显示完成态。
class SurveyPage extends StatefulWidget {
  const SurveyPage({
    super.key,
    required this.activity,
    this.alreadySubmitted = false,
  });

  final ActivityInfo activity;
  final bool alreadySubmitted;

  @override
  State<SurveyPage> createState() => _SurveyPageState();
}

class _SurveyPageState extends State<SurveyPage> {
  final Map<String, String> _single = {};
  final Map<String, Set<String>> _multi = {};
  final Map<String, int> _rating = {};
  final Map<String, TextEditingController> _text = {};
  final Map<String, FocusNode> _focus = {};
  final Map<String, GlobalKey> _keys = {};

  /// 允许重复提交时，即使之前提交过也直接展示可填写表单。
  late bool _submitted =
      widget.alreadySubmitted && !widget.activity.allowRepeat;
  bool _sending = false;

  List<SurveyQuestion> get _questions => widget.activity.questions;

  @override
  void initState() {
    super.initState();
    for (final q in _questions) {
      _keys[q.id] = GlobalKey();
      if (q.isRating) {
        _rating[q.id] = 0;
      } else if (q.isMulti) {
        _multi[q.id] = <String>{};
      } else if (q.isText) {
        _text[q.id] = TextEditingController();
        _focus[q.id] = FocusNode();
      } else {
        _single[q.id] = '';
      }
    }
  }

  @override
  void dispose() {
    for (final c in _text.values) {
      c.dispose();
    }
    for (final f in _focus.values) {
      f.dispose();
    }
    super.dispose();
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// 取某道题当前的答案值：评分/单选返回单值，多选返回全部选中项，填空返回文本。
  List<String> _answerValues(String id) {
    if (_rating.containsKey(id)) {
      final score = _rating[id] ?? 0;
      return score > 0 ? <String>['$score'] : const [];
    }
    if (_multi.containsKey(id)) {
      final set = _multi[id];
      return set == null || set.isEmpty ? const [] : set.toList();
    }
    if (_text.containsKey(id)) {
      final value = (_text[id]?.text ?? '').trim();
      return value.isEmpty ? const [] : <String>[value];
    }
    final value = _single[id] ?? '';
    return value.isEmpty ? const [] : <String>[value];
  }

  /// 按题目顺序计算当前可见的题（级联隐藏）。
  ///
  /// 依赖题一定是当前题之前的题，所以顺序扫描即可：
  ///   - 依赖题本身不可见 → 本题隐藏
  ///   - 依赖题没有答案 → 本题隐藏
  /// 这样前题隐藏会自然把后题一并隐藏，不需要反复迭代。
  Set<String> _visibleQuestionIds() {
    final visible = <String>{};
    for (final q in _questions) {
      final cond = q.showIf;
      if (cond == null) {
        visible.add(q.id);
        continue;
      }
      if (!visible.contains(cond.questionId)) continue;
      final answer = _answerValues(cond.questionId);
      if (answer.isEmpty) continue;
      if (!_matchShowIf(cond, answer)) continue;
      visible.add(q.id);
    }
    return visible;
  }

  /// 比较依赖题答案与条件值。
  /// eq/ne 按字符串相等判断；in/notIn 判断答案集合与 values 是否相交。
  bool _matchShowIf(SurveyShowIf cond, List<String> answer) {
    switch (cond.op) {
      case 'ne':
        return !(answer.length == 1 && cond.values.contains(answer.first));
      case 'in':
        return answer.any(cond.values.contains);
      case 'notIn':
        return !answer.any(cond.values.contains);
      case 'eq':
      default:
        return answer.length == 1 && cond.values.contains(answer.first);
    }
  }

  /// 清除被隐藏题目的答案，避免残留脏数据被提交。
  ///
  /// 条件是「依赖题可见且有答案才显示」，所以清空只会让后题更可能隐藏，
  /// 不会让任何题重新可见，一次清理即可达到稳定状态。
  void _pruneHiddenAnswers() {
    final visible = _visibleQuestionIds();
    for (final q in _questions) {
      if (visible.contains(q.id)) continue;
      if (q.isRating) {
        _rating[q.id] = 0;
      } else if (q.isMulti) {
        _multi[q.id]?.clear();
      } else if (q.isText) {
        _text[q.id]?.clear();
      } else {
        _single[q.id] = '';
      }
    }
  }

  /// 答题变化：先清理隐藏题答案，再刷新界面。
  void _onAnswerChanged() {
    _pruneHiddenAnswers();
    setState(() {});
  }

  /// 校验并返回第一条漏填的题（只校验可见题）；全部通过返回 null。
  SurveyQuestion? _firstMissing() {
    final visible = _visibleQuestionIds();
    for (final q in _questions) {
      if (!visible.contains(q.id) || !q.required) continue;
      if (q.isRating) {
        if ((_rating[q.id] ?? 0) <= 0) return q;
      } else if (q.isMulti) {
        if ((_multi[q.id] ?? const {}).isEmpty) return q;
      } else if (q.isText) {
        if ((_text[q.id]?.text ?? '').trim().isEmpty) return q;
      } else {
        if ((_single[q.id] ?? '').isEmpty) return q;
      }
    }
    return null;
  }

  Future<void> _submit() async {
    if (_sending) return;
    if (!Session.instance.isLoggedIn) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (context) => const LoginPage()),
      );
      if (!mounted || !Session.instance.isLoggedIn) return;
    }

    final missing = _firstMissing();
    if (missing != null) {
      final ctx = _keys[missing.id]?.currentContext;
      if (ctx != null && ctx.mounted) {
        await Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
          alignment: 0.15,
        );
      }
      _toast('「${missing.title}」还没填');
      _focus[missing.id]?.requestFocus();
      return;
    }

    // 只提交可见题的答案；被条件隐藏的题即使有旧答案也一并剔除。
    final visible = _visibleQuestionIds();
    final answers = <String, dynamic>{};
    for (final q in _questions) {
      if (!visible.contains(q.id)) continue;
      if (q.isRating) {
        // 评分题答案存整数（1..5），未评分不提交。
        final score = _rating[q.id] ?? 0;
        if (score > 0) answers[q.id] = score;
      } else if (q.isMulti) {
        final list = (_multi[q.id] ?? <String>{}).toList();
        if (list.isNotEmpty) answers[q.id] = list;
      } else if (q.isText) {
        final text = (_text[q.id]?.text ?? '').trim();
        if (text.isNotEmpty) answers[q.id] = text;
      } else {
        final value = _single[q.id] ?? '';
        if (value.isNotEmpty) answers[q.id] = value;
      }
    }

    setState(() => _sending = true);
    try {
      await ShopApi.submitSurvey(activityId: widget.activity.id, answers: answers);
      if (!mounted) return;
      if (widget.activity.allowRepeat) {
        // 允许重复提交：留在表单页，清空选择后可再填一份。
        for (final q in _questions) {
          if (q.isRating) {
            _rating[q.id] = 0;
          } else if (q.isMulti) {
            _multi[q.id]?.clear();
          } else if (q.isText) {
            _text[q.id]?.clear();
          } else {
            _single[q.id] = '';
          }
        }
        setState(() => _sending = false);
        _toast('提交成功，可再次填写');
      } else {
        setState(() {
          _submitted = true;
          _sending = false;
        });
        _toast('提交成功，感谢参与');
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      _toast(e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _sending = false);
      _toast('提交失败，请稍后重试');
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final activity = widget.activity;
    // 只渲染当前可见的题，序号按可见顺序连续编号。
    final visibleIds = _visibleQuestionIds();
    final visibleQuestions = [
      for (final q in _questions)
        if (visibleIds.contains(q.id)) q,
    ];

    return AppScaffold(
      appBar: AppBar(
        title: const Text('问卷'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
          tooltip: '返回',
        ),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
          children: [
            if (activity.cover.isNotEmpty)
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: AspectRatio(
                  aspectRatio: 16 / 7,
                  child: CachedNetworkImage(
                    imageUrl: ApiConfig.serviceMedia(activity.cover),
                    fit: BoxFit.cover,
                    placeholder: (context, value) =>
                        Container(color: palette.surface2),
                    errorWidget: (context, url, error) =>
                        Container(color: palette.surface2),
                  ),
                ),
              ),
            if (activity.cover.isNotEmpty) const SizedBox(height: 16),
            Text(
              activity.title.isEmpty ? '问卷' : activity.title,
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w700,
                color: palette.text,
                height: 1.35,
              ),
            ),
            if (activity.subtitle.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                activity.subtitle,
                style: TextStyle(fontSize: 13, color: palette.text3, height: 1.5),
              ),
            ],
            if (activity.desc.isNotEmpty) ...[
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  activity.desc,
                  style: TextStyle(fontSize: 13.5, height: 1.65, color: palette.text2),
                ),
              ),
            ],
            if (activity.rules.isNotEmpty) ...[
              const SizedBox(height: 12),
              for (final rule in activity.rules)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Container(
                          width: 4,
                          height: 4,
                          decoration: BoxDecoration(
                            color: palette.text3,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          rule,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: palette.text3,
                            height: 1.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
            ],
            const SizedBox(height: 6),
            if (_submitted)
              _SubmittedCard(palette: palette)
            else ...[
              if (widget.alreadySubmitted && activity.allowRepeat) ...[
                _RepeatHint(palette: palette),
                const SizedBox(height: 12),
              ],
              if (_questions.isEmpty)
                _EmptyCard(palette: palette)
              else
                for (var i = 0; i < visibleQuestions.length; i++)
                  Padding(
                    key: _keys[visibleQuestions[i].id],
                    padding: const EdgeInsets.only(bottom: 14),
                    child: _QuestionBlock(
                      index: i,
                      question: visibleQuestions[i],
                      single: _single,
                      multi: _multi,
                      rating: _rating,
                      text: _text,
                      enabled: !_sending,
                      onChanged: _onAnswerChanged,
                    ),
                  ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: _sending ? null : _submit,
                child: _sending
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('提交问卷'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _QuestionBlock extends StatelessWidget {
  const _QuestionBlock({
    required this.index,
    required this.question,
    required this.single,
    required this.multi,
    required this.rating,
    required this.text,
    required this.enabled,
    required this.onChanged,
  });

  final int index;
  final SurveyQuestion question;
  final Map<String, String> single;
  final Map<String, Set<String>> multi;
  final Map<String, int> rating;
  final Map<String, TextEditingController> text;
  final bool enabled;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final q = question;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${index + 1}. ',
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: palette.primary,
                ),
              ),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: q.title,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: palette.text,
                          height: 1.45,
                        ),
                      ),
                      if (q.required)
                        TextSpan(
                          text: ' *',
                          style: TextStyle(
                            color: AppColors.danger,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (q.isMulti) ...[
            const SizedBox(height: 4),
            Text(
              '最多选 ${q.maxSelect} 项',
              style: TextStyle(fontSize: 11.5, color: palette.text3),
            ),
          ],
          if (q.isRating) ...[
            const SizedBox(height: 4),
            Text(
              '1-5 分，点击星星评分',
              style: TextStyle(fontSize: 11.5, color: palette.text3),
            ),
          ],
          const SizedBox(height: 10),
          if (q.isRating)
            Row(
              children: [
                for (var score = 1; score <= 5; score++)
                  IconButton(
                    onPressed: enabled
                        ? () {
                            // 再点一次同一个分数可取消选择。
                            rating[q.id] =
                                rating[q.id] == score ? 0 : score;
                            onChanged();
                          }
                        : null,
                    padding: EdgeInsets.zero,
                    constraints:
                        const BoxConstraints(minWidth: 38, minHeight: 38),
                    iconSize: 30,
                    tooltip: '$score 分',
                    icon: Text(
                      // 用 Unicode 星号，避免新增 MaterialIcons 图标导致补丁携带 asset 差异
                      score <= (rating[q.id] ?? 0) ? '★' : '☆',
                      style: TextStyle(
                        fontSize: 28,
                        height: 1,
                        color: score <= (rating[q.id] ?? 0)
                            ? palette.primary
                            : palette.line,
                      ),
                    ),
                  ),
                const SizedBox(width: 6),
                Text(
                  (rating[q.id] ?? 0) > 0
                      ? '${rating[q.id]} 分'
                      : '未评分',
                  style: TextStyle(fontSize: 12.5, color: palette.text3),
                ),
              ],
            )
          else if (q.isText)
            TextField(
              controller: text[q.id],
              enabled: enabled,
              maxLines: 4,
              maxLength: 500,
              decoration: InputDecoration(
                hintText: q.placeholder.isEmpty ? '请输入' : q.placeholder,
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final option in q.options)
                  _OptionChip(
                    label: option,
                    selected: q.isMulti
                        ? (multi[q.id]?.contains(option) ?? false)
                        : single[q.id] == option,
                    enabled: enabled,
                    onTap: () {
                      if (q.isMulti) {
                        final set = multi[q.id]!;
                        if (set.contains(option)) {
                          set.remove(option);
                        } else {
                          if (set.length >= q.maxSelect) return;
                          set.add(option);
                        }
                      } else {
                        single[q.id] = single[q.id] == option ? '' : option;
                      }
                      onChanged();
                    },
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _OptionChip extends StatelessWidget {
  const _OptionChip({
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Material(
      color: selected ? palette.primarySoft : palette.surface2,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? palette.primary : Colors.transparent,
              width: 1.2,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? palette.primary : palette.text2,
            ),
          ),
        ),
      ),
    );
  }
}

/// 可重复提交提示（已提交过一次但活动允许再次填写）。
class _RepeatHint extends StatelessWidget {
  const _RepeatHint({required this.palette});

  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: palette.primarySoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Text('↻', style: TextStyle(fontSize: 16, color: palette.primary)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '这份问卷可重复提交，你之前已提交过一次',
              style: TextStyle(fontSize: 12.5, color: palette.primary),
            ),
          ),
        ],
      ),
    );
  }
}

class _SubmittedCard extends StatelessWidget {
  const _SubmittedCard({required this.palette});

  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Icon(Icons.check_circle_rounded, size: 52, color: palette.primary),
          const SizedBox(height: 14),
          Text(
            '你已经提交过这份问卷',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: palette.text,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '每人限填一次，感谢参与',
            style: TextStyle(fontSize: 12.5, color: palette.text3),
          ),
          const SizedBox(height: 20),
          OutlinedButton(
            onPressed: () => Navigator.of(context).maybePop(),
            child: const Text('返回'),
          ),
        ],
      ),
    );
  }
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({required this.palette});

  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 20),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Text(
            '这份问卷还没有题目',
            style: TextStyle(fontSize: 14, color: palette.text3),
          ),
        ],
      ),
    );
  }
}
