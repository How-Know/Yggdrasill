import 'package:path/path.dart' as p;

/// 수능은 기존 목록을 유지하고, 평가원(kice)과 교육청(edu)은 시행 월마다 독립된 목록을 쓴다.
String referenceCatalog(String name, {String? id, int? kiceMonth, String org = 'kice'}) {
  final match = id == null ? null : RegExp(r'^(kice|edu)-\d{4}-(\d{2})-').firstMatch(id);
  final month = kiceMonth ?? (match == null ? null : int.parse(match[2]!));
  if (month == null) return p.join('reference', '$name.json');
  if (month < 1 || month > 12) throw ArgumentError.value(month, 'kiceMonth');
  final group = kiceMonth == null ? match![1]! : org;
  return p.join('reference', '$group-${month.toString().padLeft(2, '0')}', '$name.json');
}

/// 명령줄의 `--kice-month N` 또는 `--edu-month N` 을 읽는다. 없으면 수능이다.
({String org, int? month}) examGroupArg(List<String> args) {
  for (final org in ['kice', 'edu']) {
    final i = args.indexOf('--$org-month');
    if (i >= 0 && i + 1 < args.length) return (org: org, month: int.parse(args[i + 1]));
  }
  return (org: 'kice', month: null);
}
