import 'dart:convert';
import 'dart:io';

import '../figure.dart';

/// 부품 묶음 파일들(예: figures/parts/*.json)을 읽어 엔진에 넣어 둔다. 넣은 묶음 이름들을 돌려준다.
///
/// 파일 하나는 `{"library": "<묶음 이름>", "parts": {"<부품 이름>": …}}` 꼴이다. 같은 묶음 이름을 가진 파일이
/// 여럿이면 부품을 한데 모은다(본뜬 부품과 손으로 적은 부품을 다른 파일에 둘 수 있다).
List<String> loadPartLibraries(Directory dir) {
  if (!dir.existsSync()) return const [];
  final merged = <String, Map<String, dynamic>>{};
  final files = dir.listSync().whereType<File>().where((f) => f.path.endsWith('.json')).toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final file in files) {
    final doc = jsonDecode(file.readAsStringSync());
    if (doc is! Map || doc['library'] is! String || doc['parts'] is! Map) continue;
    final parts = merged.putIfAbsent(doc['library'] as String, () => <String, dynamic>{});
    (doc['parts'] as Map).forEach((name, part) {
      if (parts.containsKey(name)) throw FigureError('부품 "$name" 이(가) 묶음 "${doc['library']}" 에 두 번 적혀 있습니다(${file.path})');
      parts['$name'] = part;
    });
  }
  merged.forEach(registerPartLibrary);
  return merged.keys.toList();
}
