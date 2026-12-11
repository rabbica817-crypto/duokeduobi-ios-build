import 'json.dart';
import 'category.dart';
import 'user.dart';

class ImageInfo {
  const ImageInfo({required this.url, required this.preview});

  final String url;
  final String preview;

  String get display => preview.isNotEmpty ? preview : url;

  factory ImageInfo.fromJson(Map<String, dynamic> json) {
    return ImageInfo(
      url: jString(json['url']),
      preview: jString(json['preview']),
    );
  }
}

class Topic {
  const Topic({
    required this.id,
    required this.type,
    required this.title,
    required this.content,
    required this.contentType,
    required this.summary,
    required this.createTime,
    required this.user,
    required this.category,
    required this.imageList,
    required this.sticky,
    required this.recommend,
    required this.commentCount,
    required this.viewCount,
    required this.likeCount,
    required this.qaStatus,
    required this.bountyScore,
    required this.ipLocation,
    this.liked = false,
    this.tags = const [],
  });

  final String id;
  final int type;
  final String title;
  final String content;
  final String contentType;
  final String summary;
  final int createTime;
  final User? user;
  final Category? category;
  final List<ImageInfo> imageList;
  final bool sticky;
  final bool recommend;
  final int commentCount;
  final int viewCount;
  final int likeCount;
  final String qaStatus;
  final int bountyScore;
  final String ipLocation;

  /// 当前登录用户是否已点赞（bbs-go 的详情 / 列表都会带这个字段）
  final bool liked;

  /// 帖子标签（编辑时原样带回，避免保存后被清空）。
  final List<String> tags;

  bool get isQa => type == 2;

  bool get isSolved => qaStatus == 'solved';

  factory Topic.fromJson(Map<String, dynamic> json) {
    final rawUser = json['user'];
    final rawCategory = json['category'];
    return Topic(
      id: jString(json['id']),
      type: jInt(json['type']),
      title: jString(json['title']),
      content: jString(json['content']),
      contentType: jString(json['contentType']),
      summary: jString(json['summary']),
      createTime: jInt(json['createTime']),
      user: rawUser is Map<String, dynamic> ? User.fromJson(rawUser) : null,
      category: rawCategory is Map<String, dynamic>
          ? Category.fromJson(rawCategory)
          : null,
      imageList: jList(json['imageList'])
          .whereType<Map<String, dynamic>>()
          .map(ImageInfo.fromJson)
          .toList(),
      sticky: jBool(json['sticky']),
      recommend: jBool(json['recommend']),
      commentCount: jInt(json['commentCount']),
      viewCount: jInt(json['viewCount']),
      likeCount: jInt(json['likeCount']),
      qaStatus: jString(json['qaStatus']),
      bountyScore: jInt(json['bountyScore']),
      ipLocation: jString(json['ipLocation']),
      liked: jBool(json['liked']),
      tags: jStringList(json['tags']),
    );
  }
}
