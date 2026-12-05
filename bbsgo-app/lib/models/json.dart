/// JSON 里字段类型不稳定（id 有时是字符串有时是数字），统一在这里兜底。
library;

String jString(dynamic value) {
  if (value == null) return '';
  return value.toString();
}

int jInt(dynamic value, [int fallback = 0]) {
  if (value == null) return fallback;
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value.toString()) ?? fallback;
}

int? jIntOrNull(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value.toString());
}

double jDouble(dynamic value, [double fallback = 0]) {
  if (value == null) return fallback;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString()) ?? fallback;
}

bool jBool(dynamic value) {
  if (value == true) return true;
  if (value == false || value == null) return false;
  final text = value.toString().toLowerCase();
  return text == 'true' || text == '1';
}

Map<String, dynamic> jMap(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  return const <String, dynamic>{};
}

List<dynamic> jList(dynamic value) {
  if (value is List) return value;
  return const <dynamic>[];
}

List<String> jStringList(dynamic value) {
  return jList(value).map((item) => jString(item)).toList();
}
