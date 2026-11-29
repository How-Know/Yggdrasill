import 'package:supabase_flutter/supabase_flutter.dart';

import 'learning_problem_bank_service.dart';

/// 자료 화면 "고N 모의고사" 폴더용 모의고사 읽기. docs/architecture/mock-exam.md 참고.

const Map<String, String> kMockExamOrgLabels = <String, String>{
  'edu': '교육청',
  'kice': '평가원',
  'csat': '수능',
};

const Map<String, String> kMockExamSectionLabels = <String, String>{
  'common': '공통',
  'probstats': '확률과 통계',
  'calculus': '미적분',
  'geometry': '기하',
  'ga': '가형',
  'na': '나형',
};

const List<String> _electiveOrder = <String>[
  'probstats',
  'calculus',
  'geometry',
  'ga',
  'na',
];

/// 고3: 공통 1~15·선택 23~28 객관식. 고1·2와 가형·나형(2020년까지): 1~21 객관식.
bool mockExamIsObjective(int grade, int number, [String section = '']) {
  if (section == 'ga' || section == 'na') return number <= 21;
  if (grade == 3) return number <= 15 || (number >= 23 && number <= 28);
  return number <= 21;
}

/// 문항을 가진 구간(pb_questions.meta.mock_exam_item.section). 모의고사 문항이 아니면 빈 값.
/// 자리의 구간과 다르면 그 자리는 다른 구간의 문항을 가리키는 자리다(가형·나형에 같이 실린 문항).
String mockQuestionOwnSection(Map<String, dynamic> questionMeta) {
  final own = questionMeta['mock_exam_item'];
  if (own is! Map) return '';
  return '${own['section'] ?? ''}'.trim();
}

/// 카드 한 장 = 문제지 PDF 한 개. 고3 은 선택과목마다 따로, 고1·2 는 시험당 하나.
class MockExamResourceCard {
  const MockExamResourceCard({
    required this.examId,
    required this.grade,
    required this.examYear,
    required this.month,
    required this.org,
    required this.elective,
    required this.paperId,
    required this.storageBucket,
    required this.storagePath,
    required this.extracted,
  });

  final String examId;
  final int grade;
  final int examYear;
  final int month;
  final String org;

  /// '' 이면 선택과목 없음.
  final String elective;
  final String paperId;
  final String storageBucket;
  final String storagePath;

  /// 추출이 끝나 번호·문항 보기로 열 수 있는 시험.
  final bool extracted;

  String get id => '$examId|$elective';

  /// `mock_preset.js`의 `H학년|연도|월|org|선택과목`. 선택과목이 없으면 끝이 `|`다.
  String get presetLinkKey =>
      'H$grade|$examYear|$month|$org|${elective.trim()}';

  String get line1 =>
      '${examYear % 100} $month월 ${kMockExamOrgLabels[org] ?? org}';

  String get line2 =>
      elective.isEmpty ? '' : (kMockExamSectionLabels[elective] ?? elective);

  String get title {
    final base = '$examYear 고$grade $month월 ${kMockExamOrgLabels[org] ?? org}';
    return elective.isEmpty
        ? base
        : '$base (${kMockExamSectionLabels[elective] ?? elective})';
  }
}

class MockExamResourceItem {
  const MockExamResourceItem({
    required this.section,
    required this.number,
    required this.rawPage,
    required this.region,
    required this.pbQuestionId,
    this.id = '',
    this.merged = false,
  });

  final String section;
  final int number;
  final int rawPage;

  /// [ymin, xmin, ymax, xmax], 0~1000.
  final List<int> region;
  final String pbQuestionId;

  /// mock_exam_items.id
  final String id;

  /// 다른 구간의 문항을 가리키는 자리(가형·나형에 같이 실린 문항). 카드는 이 자리의 값으로 그린다.
  final bool merged;
}

class MockExamResourceService {
  MockExamResourceService({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  /// `render_config.mockExamLinkKey`가 있는 모의고사 프리셋. 키는 카드의 [MockExamResourceCard.presetLinkKey].
  Future<Map<String, LearningProblemDocumentExportPreset>> listPresetsByLinkKey({
    required String academyId,
  }) async {
    final safeAcademyId = academyId.trim();
    if (safeAcademyId.isEmpty) return const {};
    final rows = await _client
        .from('pb_export_presets')
        .select('*')
        .eq('academy_id', safeAcademyId)
        .eq('preset_kind', 'settings')
        .filter('render_config->>mockExamLinkKey', 'neq', '')
        .limit(1000);
    final out = <String, LearningProblemDocumentExportPreset>{};
    for (final raw in rows as List<dynamic>) {
      if (raw is! Map) continue;
      final preset = LearningProblemDocumentExportPreset.fromMap(
        Map<String, dynamic>.from(raw),
      );
      final key = '${preset.renderConfig['mockExamLinkKey'] ?? ''}'.trim();
      if (key.isEmpty || preset.id.isEmpty) continue;
      out.putIfAbsent(key, () => preset);
    }
    return out;
  }

  Future<List<MockExamResourceCard>> listCards({
    required String academyId,
    required int grade,
  }) async {
    final exams = await _client
        .from('mock_exams')
        .select('id, grade, exam_year, exam_month, org')
        .eq('academy_id', academyId)
        .eq('grade', grade);
    final examRows = (exams as List<dynamic>)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    if (examRows.isEmpty) return const <MockExamResourceCard>[];
    final examIds = examRows.map((e) => '${e['id']}').toList();
    final papersFuture = _client
        .from('mock_exam_papers')
        .select('id, exam_id, elective, storage_bucket, storage_path')
        .eq('kind', 'problem')
        .inFilter('exam_id', examIds);
    final sectionsByExam = await _extractedSections(examIds);
    final papers = await papersFuture;
    final papersByExam = <String, List<Map<String, dynamic>>>{};
    for (final raw in papers as List<dynamic>) {
      final row = Map<String, dynamic>.from(raw as Map);
      papersByExam.putIfAbsent('${row['exam_id']}', () => []).add(row);
    }
    int n(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
    final cards = <MockExamResourceCard>[];
    for (final exam in examRows) {
      final rows = papersByExam['${exam['id']}'] ?? const [];
      for (final paper in rows) {
        final elective = '${paper['elective'] ?? ''}';
        final sections = sectionsByExam['${exam['id']}'] ?? const <String>{};
        cards.add(
          MockExamResourceCard(
            examId: '${exam['id']}',
            grade: n(exam['grade']),
            examYear: n(exam['exam_year']),
            month: n(exam['exam_month']),
            org: '${exam['org'] ?? ''}',
            elective: elective,
            paperId: '${paper['id']}',
            storageBucket: '${paper['storage_bucket'] ?? 'problem-documents'}',
            storagePath: '${paper['storage_path'] ?? ''}',
            extracted: elective.isEmpty
                ? sections.isNotEmpty
                : sections.contains(elective),
          ),
        );
      }
    }
    cards.sort((a, b) {
      final byYear = b.examYear.compareTo(a.examYear);
      if (byYear != 0) return byYear;
      final byMonth = a.month.compareTo(b.month);
      if (byMonth != 0) return byMonth;
      return _electiveOrder.indexOf(a.elective).compareTo(
            _electiveOrder.indexOf(b.elective),
          );
    });
    return cards;
  }

  /// 문항이 있는 구간. 고3 카드는 그 선택과목 구간이 있을 때만 추출된 것으로 본다.
  Future<Map<String, Set<String>>> _extractedSections(
      List<String> examIds) async {
    final out = <String, Set<String>>{};
    var from = 0;
    while (true) {
      final rows = await _client
          .from('mock_exam_items')
          .select('exam_id, section')
          .inFilter('exam_id', examIds)
          .range(from, from + 999);
      final list = rows as List<dynamic>;
      for (final raw in list) {
        final row = Map<String, dynamic>.from(raw as Map);
        out
            .putIfAbsent('${row['exam_id']}', () => <String>{})
            .add('${row['section']}');
      }
      if (list.length < 1000) return out;
      from += 1000;
    }
  }

  /// 카드의 문항: 공통 + 그 카드의 선택과목.
  Future<List<MockExamResourceItem>> listItems(
      MockExamResourceCard card) async {
    final sections = <String>[
      'common',
      if (card.elective.isNotEmpty) card.elective
    ];
    final rows = await _client
        .from('mock_exam_items')
        .select(
            'id, section, problem_number, raw_page, item_region_1k, pb_question_id, merged_at')
        .eq('exam_id', card.examId)
        .inFilter('section', sections)
        .order('problem_number', ascending: true);
    final out = <MockExamResourceItem>[];
    for (final raw in rows as List<dynamic>) {
      final row = Map<String, dynamic>.from(raw as Map);
      final region = row['item_region_1k'];
      final page = row['raw_page'];
      if (region is! List || region.length != 4 || page == null) continue;
      out.add(
        MockExamResourceItem(
          section: '${row['section']}',
          number: (row['problem_number'] as num).toInt(),
          rawPage: (page as num).toInt(),
          region: region.map((e) => (e as num).toInt()).toList(growable: false),
          pbQuestionId: '${row['pb_question_id'] ?? ''}'.trim(),
          id: '${row['id'] ?? ''}'.trim(),
          merged: row['merged_at'] != null,
        ),
      );
    }
    return out;
  }

  Future<String> signedPaperUrl(MockExamResourceCard card) => _client.storage
      .from(card.storageBucket)
      .createSignedUrl(card.storagePath, 60 * 60);

  /// 정답표와 풀이가 함께 들어 있는 해설 PDF. 같은 선택과목을 먼저 보고, 없으면 공통 해설을 본다.
  Future<String?> signedSolutionUrl(MockExamResourceCard card) async {
    final rows = await _client
        .from('mock_exam_papers')
        .select('elective, storage_bucket, storage_path')
        .eq('exam_id', card.examId)
        .eq('kind', 'solution');
    final papers = (rows as List<dynamic>)
        .map((raw) => Map<String, dynamic>.from(raw as Map))
        .where((row) => '${row['storage_path'] ?? ''}'.trim().isNotEmpty)
        .toList();
    Map<String, dynamic>? picked;
    for (final row in papers) {
      if ('${row['elective'] ?? ''}' == card.elective) {
        picked = row;
        break;
      }
    }
    if (picked == null) {
      for (final row in papers) {
        if ('${row['elective'] ?? ''}' == '') {
          picked = row;
          break;
        }
      }
    }
    if (picked == null) return null;
    final bucket = '${picked['storage_bucket'] ?? 'problem-documents'}';
    final path = '${picked['storage_path']}'.trim();
    return _client.storage.from(bucket).createSignedUrl(path, 60 * 60);
  }
}
