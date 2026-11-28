import 'package:path/path.dart' as p;

/// 수능은 기존 목록을 유지하고, 평가원은 시행 월마다 독립된 목록을 쓴다.
String referenceCatalog(String name, {String? id, int? kiceMonth}) {
  final match = id == null ? null : RegExp(r'^kice-\d{4}-(\d{2})-').firstMatch(id);
  final month = kiceMonth ?? (match == null ? null : int.parse(match[1]!));
  if (month == null) return p.join('reference', '$name.json');
  if (month < 1 || month > 12) throw ArgumentError.value(month, 'kiceMonth');
  return p.join('reference', 'kice-${month.toString().padLeft(2, '0')}', '$name.json');
}
