import 'json.dart';

class Category {
  const Category({
    required this.id,
    required this.name,
    required this.type,
    required this.description,
    required this.logo,
  });

  final String id;
  final String name;
  final String type;
  final String description;
  final String logo;

  bool get isQa => type == 'qa';

  /// 公告分区：id=3（测试服现状），名字里带「公告」的也算，
  /// 这样后台改名或换 id 时 App 仍能识别。
  bool get isAnnouncement => id == '3' || name.contains('公告');

  factory Category.fromJson(Map<String, dynamic> json) {
    return Category(
      id: jString(json['id']),
      name: jString(json['name']),
      type: jString(json['type']),
      description: jString(json['description']),
      logo: jString(json['logo']),
    );
  }
}
