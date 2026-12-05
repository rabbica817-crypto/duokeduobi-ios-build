import 'json.dart';
import 'topic.dart';
import 'user.dart';

class Comment {
  const Comment({
    required this.id,
    required this.content,
    required this.createTime,
    required this.user,
    required this.likeCount,
    required this.replies,
    required this.imageList,
    this.quoteId = 0,
    this.quoteNickname,
  });

  final int id;
  final String content;
  final int createTime;
  final User? user;
  final int likeCount;
  final List<Comment> replies;

  /// bbs-go 的 CommentResponse 带 imageList，以前这里丢掉了，
  /// 结果评论里的图在 App 里永远显示不出来。
  final List<ImageInfo> imageList;

  /// 楼中楼：回复的是哪条评论（commentId）。0 表示一级评论。
  final int quoteId;

  /// 被回复者的昵称（从 quote.user.nickname 取，展示用）。
  final String? quoteNickname;

  /// 前端分组后填的：这条回复挂在哪个 parent 下（运行时用，不来自后端）。
  bool get isReply => quoteId > 0;

  factory Comment.fromJson(Map<String, dynamic> json) {
    final rawUser = json['user'];
    final rawQuote = json['quote'];
    final quoteUser = rawQuote is Map<String, dynamic> ? rawQuote['user'] : null;
    final quoteNickname = quoteUser is Map<String, dynamic>
        ? jString(quoteUser['nickname'])
        : null;

    final rawReplies = json['replies'];
    var replies = <Comment>[];
    if (rawReplies is Map<String, dynamic>) {
      replies = jList(rawReplies['results'])
          .whereType<Map<String, dynamic>>()
          .map(Comment.fromJson)
          .toList();
    }
    return Comment(
      id: jInt(json['id']),
      content: jString(json['content']),
      createTime: jInt(json['createTime']),
      user: rawUser is Map<String, dynamic> ? User.fromJson(rawUser) : null,
      likeCount: jInt(json['likeCount']),
      replies: replies,
      imageList: jList(json['imageList'])
          .whereType<Map<String, dynamic>>()
          .map(ImageInfo.fromJson)
          .toList(),
      quoteId: jInt(json['quoteId']),
      quoteNickname: quoteNickname?.isEmpty == true ? null : quoteNickname,
    );
  }
}
