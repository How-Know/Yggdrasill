import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../utils/naesin_exam_context.dart';

class LearningProblemChoice {
  const LearningProblemChoice({
    required this.label,
    required this.text,
  });

  final String label;
  final String text;

  factory LearningProblemChoice.fromDynamic(dynamic value) {
    final map = _mapOrEmpty(value);
    return LearningProblemChoice(
      label: '${map['label'] ?? ''}'.trim(),
      text: '${map['text'] ?? ''}'.trim(),
    );
  }
}

class LearningProblemEquation {
  const LearningProblemEquation({
    required this.token,
    required this.raw,
    required this.latex,
  });

  final String token;
  final String raw;
  final String latex;

  factory LearningProblemEquation.fromDynamic(dynamic value) {
    final map = _mapOrEmpty(value);
    return LearningProblemEquation(
      token: '${map['token'] ?? ''}'.trim(),
      raw: '${map['raw'] ?? ''}'.trim(),
      latex: '${map['latex'] ?? ''}'.trim(),
    );
  }

  String get bestText => latex.isNotEmpty ? latex : raw;
}

class LearningProblemQuestion {
  const LearningProblemQuestion({
    required this.id,
    required this.questionUid,
    required this.documentId,
    required this.questionNumber,
    required this.questionType,
    required this.stem,
    required this.choices,
    required this.objectiveChoices,
    required this.allowObjective,
    required this.allowSubjective,
    required this.objectiveAnswerKey,
    required this.subjectiveAnswer,
    required this.reviewerNotes,
    required this.equations,
    required this.sourcePage,
    required this.sourceOrder,
    required this.curriculumCode,
    required this.sourceTypeCode,
    required this.schoolLevel,
    required this.gradeKey,
    required this.courseKey,
    required this.courseLabel,
    required this.gradeLabel,
    required this.examYear,
    required this.semesterLabel,
    required this.examTermLabel,
    required this.schoolName,
    required this.publisherName,
    required this.materialName,
    required this.confidence,
    required this.figureRefs,
    required this.meta,
    required this.createdAt,
    required this.documentSourceName,
    this.reviewThinkingScore,
    this.reviewArithmeticScore,
  });

  final String id;
  final String questionUid;
  final String documentId;
  final String questionNumber;
  final String questionType;
  final String stem;
  final List<LearningProblemChoice> choices;
  final List<LearningProblemChoice> objectiveChoices;
  final bool allowObjective;
  final bool allowSubjective;
  final String objectiveAnswerKey;
  final String subjectiveAnswer;
  final String reviewerNotes;
  final List<LearningProblemEquation> equations;
  final int sourcePage;
  final int sourceOrder;
  final String curriculumCode;
  final String sourceTypeCode;
  final String schoolLevel;
  final String gradeKey;
  final String courseKey;
  final String courseLabel;
  final String gradeLabel;
  final int? examYear;
  final String semesterLabel;
  final String examTermLabel;
  final String schoolName;
  final String publisherName;
  final String materialName;
  final double confidence;
  final List<String> figureRefs;
  final Map<String, dynamic> meta;
  final DateTime? createdAt;
  final String documentSourceName;

  /// 1차 문항 검수가 점수를 기록한 경우에만 값이 있다. 없으면 검수 전이다.
  final double? reviewThinkingScore;
  final double? reviewArithmeticScore;

  bool get hasReviewScores =>
      reviewThinkingScore != null && reviewArithmeticScore != null;

  String get displayQuestionNumber {
    final normalized = questionNumber.trim();
    if (normalized.isNotEmpty) return normalized;
    final fallbackOrder = sourceOrder > 0 ? sourceOrder : sourceOrder + 1;
    return '$fallbackOrder';
  }

  List<LearningProblemChoice> get effectiveChoices =>
      objectiveChoices.isNotEmpty ? objectiveChoices : choices;

  String get stableQuestionKey =>
      questionUid.trim().isNotEmpty ? questionUid.trim() : id.trim();

  Map<String, dynamic> get setModel {
    final raw = meta['set_model'];
    if (raw is! Map) return const <String, dynamic>{};
    return Map<String, dynamic>.from(raw.map((k, v) => MapEntry('$k', v)));
  }

  Map<String, dynamic> get deliveryUnit {
    final raw = meta['delivery_unit'];
    if (raw is! Map) return const <String, dynamic>{};
    return Map<String, dynamic>.from(raw.map((k, v) => MapEntry('$k', v)));
  }

  String get setType =>
      '${setModel['set_type'] ?? setModel['setType'] ?? ''}'.trim();

  bool get isIndependentSetItem =>
      setType == 'independent_set' ||
      '${deliveryUnit['delivery_type'] ?? deliveryUnit['deliveryType'] ?? ''}'
              .trim() ==
          'independent_item';

  String get setCommonStem =>
      '${deliveryUnit['common_stem'] ?? deliveryUnit['commonStem'] ?? setModel['common_stem'] ?? setModel['commonStem'] ?? ''}'
          .trim();

  LearningProblemQuestion copyWith({
    String? questionType,
    List<LearningProblemChoice>? choices,
    List<LearningProblemChoice>? objectiveChoices,
    bool? allowObjective,
    bool? allowSubjective,
    String? objectiveAnswerKey,
    String? subjectiveAnswer,
    String? reviewerNotes,
    double? reviewThinkingScore,
    double? reviewArithmeticScore,
  }) {
    return LearningProblemQuestion(
      id: id,
      questionUid: questionUid,
      documentId: documentId,
      questionNumber: questionNumber,
      questionType: questionType ?? this.questionType,
      stem: stem,
      choices: choices ?? this.choices,
      objectiveChoices: objectiveChoices ?? this.objectiveChoices,
      allowObjective: allowObjective ?? this.allowObjective,
      allowSubjective: allowSubjective ?? this.allowSubjective,
      objectiveAnswerKey: objectiveAnswerKey ?? this.objectiveAnswerKey,
      subjectiveAnswer: subjectiveAnswer ?? this.subjectiveAnswer,
      reviewerNotes: reviewerNotes ?? this.reviewerNotes,
      equations: equations,
      sourcePage: sourcePage,
      sourceOrder: sourceOrder,
      curriculumCode: curriculumCode,
      sourceTypeCode: sourceTypeCode,
      schoolLevel: schoolLevel,
      gradeKey: gradeKey,
      courseKey: courseKey,
      courseLabel: courseLabel,
      gradeLabel: gradeLabel,
      examYear: examYear,
      semesterLabel: semesterLabel,
      examTermLabel: examTermLabel,
      schoolName: schoolName,
      publisherName: publisherName,
      materialName: materialName,
      confidence: confidence,
      figureRefs: figureRefs,
      meta: meta,
      createdAt: createdAt,
      documentSourceName: documentSourceName,
      reviewThinkingScore: reviewThinkingScore ?? this.reviewThinkingScore,
      reviewArithmeticScore: reviewArithmeticScore ?? this.reviewArithmeticScore,
    );
  }

  List<Map<String, dynamic>> get figureAssets {
    final raw = meta['figure_assets'];
    if (raw is! List) return const <Map<String, dynamic>>[];
    return raw
        .map<Map<String, dynamic>>((e) => _mapOrEmpty(e))
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
  }

  List<Map<String, dynamic>> get orderedFigureAssets {
    final assets = figureAssets.toList(growable: true);
    if (assets.isEmpty) return const <Map<String, dynamic>>[];
    // figure_index 오름차순, 같은 index 안에서는 approved=true > created_at 최신 우선.
    // 같은 index 에 승인된 asset 이 하나라도 있으면 그것만 남기고 미승인본은 제거한다.
    // (수동 교체본이 AI 재생성본에 가려지는 사고를 방지.)
    assets.sort((a, b) {
      final ai = _intOrNull(a['figure_index']) ?? 1 << 20;
      final bi = _intOrNull(b['figure_index']) ?? 1 << 20;
      if (ai != bi) return ai.compareTo(bi);
      final aApproved = a['approved'] == true ? 1 : 0;
      final bApproved = b['approved'] == true ? 1 : 0;
      if (aApproved != bApproved) return bApproved - aApproved;
      final ad = '${a['created_at'] ?? ''}';
      final bd = '${b['created_at'] ?? ''}';
      return bd.compareTo(ad);
    });
    final byIndex = <int, Map<String, dynamic>>{};
    final orphanOrder = <Map<String, dynamic>>[];
    for (final asset in assets) {
      final idx = _intOrNull(asset['figure_index']);
      if (idx == null || idx <= 0) {
        orphanOrder.add(asset);
        continue;
      }
      byIndex.putIfAbsent(idx, () => asset);
    }
    final keys = byIndex.keys.toList()..sort();
    final out = <Map<String, dynamic>>[
      for (final k in keys) byIndex[k]!,
      ...orphanOrder,
    ];
    return out;
  }

  String get renderedStem => _renderTextWithEquation(stem, equations);

  String renderChoiceText(LearningProblemChoice choice) {
    return _renderTextWithEquation(choice.text, equations);
  }

  factory LearningProblemQuestion.fromMap(
    Map<String, dynamic> map, {
    required String documentSourceName,
  }) {
    final choices = _listOrEmpty(map['choices'])
        .map((e) => LearningProblemChoice.fromDynamic(e))
        .toList(growable: false);
    final objectiveChoices = _listOrEmpty(map['objective_choices'])
        .map((e) => LearningProblemChoice.fromDynamic(e))
        .toList(growable: false);
    final equations = _listOrEmpty(map['equations'])
        .map((e) => LearningProblemEquation.fromDynamic(e))
        .toList(growable: false);
    final figureRefs = _listOrEmpty(map['figure_refs'])
        .map((e) => '$e'.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    final meta = _mapOrEmpty(map['meta']);
    return LearningProblemQuestion(
      id: '${map['id'] ?? ''}',
      questionUid:
          '${map['question_uid'] ?? map['questionUid'] ?? map['id'] ?? ''}',
      documentId: '${map['document_id'] ?? ''}',
      questionNumber: '${map['question_number'] ?? ''}',
      questionType: '${map['question_type'] ?? ''}',
      stem: '${map['stem'] ?? ''}',
      choices: choices,
      objectiveChoices: objectiveChoices,
      allowObjective: map['allow_objective'] != false,
      allowSubjective: map['allow_subjective'] != false,
      objectiveAnswerKey: '${map['objective_answer_key'] ?? ''}'.trim(),
      subjectiveAnswer: '${map['subjective_answer'] ?? ''}'.trim(),
      reviewerNotes: '${map['reviewer_notes'] ?? ''}'.trim(),
      equations: equations,
      sourcePage: _intOrZero(map['source_page']),
      sourceOrder: _intOrZero(map['source_order']),
      curriculumCode: '${map['curriculum_code'] ?? ''}',
      sourceTypeCode: '${map['source_type_code'] ?? ''}',
      schoolLevel: '${map['school_level'] ?? ''}',
      gradeKey: '${map['grade_key'] ?? ''}',
      courseKey: '${map['course_key'] ?? ''}',
      courseLabel: '${map['course_label'] ?? ''}',
      gradeLabel: '${map['grade_label'] ?? ''}',
      examYear: _intOrNull(map['exam_year']),
      semesterLabel: '${map['semester_label'] ?? ''}',
      examTermLabel: '${map['exam_term_label'] ?? ''}',
      schoolName: '${map['school_name'] ?? ''}',
      publisherName: '${map['publisher_name'] ?? ''}',
      materialName: '${map['material_name'] ?? ''}',
      confidence: _doubleOrZero(map['confidence']),
      figureRefs: figureRefs,
      meta: meta,
      createdAt: _dateTimeOrNull(map['created_at']),
      documentSourceName: documentSourceName,
    );
  }
}

/// 학습앱 UI의 출처 키 → Supabase `pb_documents.source_type_code` (매니저와 동일).
List<String> pbSourceTypeCodesForLearningUi(String uiSourceTypeCode) {
  switch (uiSourceTypeCode.trim()) {
    case 'private_material':
      return const <String>['market_book', 'lecture_book', 'ebs_book'];
    case 'self_made':
      return const <String>['original_item'];
    default:
      return <String>[uiSourceTypeCode.trim()];
  }
}

/// 가형·나형에 같이 실린 문항은 문항이 하나이고, 한 구간만 그 문항을 갖는다. 다른 구간의 자리
/// (`mock_exam_items.merged_at`)는 그 문항을 가리킨다. 이 함수는 그런 자리를 그 시험지 문서의 목록에
/// 넣을 행으로 만든다: 문항은 그대로이고 문서와 번호(필요하면 배점)만 그 시험지의 것이다.
///
/// 문항이 이미 목록에 있으면(문항을 가진 구간이 함께 보이는 목록) 만들지 않는다. 문항은 한 번만 보인다.
/// [sections] `exam_id`, `section`, `pb_document_id` · [mergedItems] `exam_id`, `section`,
/// `problem_number`, `pb_question_id`, `score` · [ownerQuestions] 가리키는 문항의 `pb_questions` 행.
List<Map<String, dynamic>> pbMockSlotRows({
  required Iterable<Map<String, dynamic>> sections,
  required Iterable<Map<String, dynamic>> mergedItems,
  required Iterable<Map<String, dynamic>> ownerQuestions,
  required Set<String> listedQuestionIds,
}) {
  String text(dynamic v) => '${v ?? ''}'.trim();
  final documentBySection = <String, String>{
    for (final s in sections)
      if (text(s['pb_document_id']).isNotEmpty)
        '${text(s['exam_id'])}|${text(s['section'])}': text(s['pb_document_id']),
  };
  final ownerById = <String, Map<String, dynamic>>{
    for (final q in ownerQuestions) text(q['id']): q,
  };
  final seen = <String>{...listedQuestionIds};
  final out = <Map<String, dynamic>>[];
  for (final item in mergedItems) {
    final section = text(item['section']);
    final documentId = documentBySection['${text(item['exam_id'])}|$section'];
    final questionId = text(item['pb_question_id']);
    final owner = ownerById[questionId];
    final number = (item['problem_number'] as num?)?.toInt() ?? 0;
    if (documentId == null || owner == null || number <= 0) continue;
    if (!seen.add(questionId)) continue;
    final score = (item['score'] as num?)?.toInt();
    final ownerMeta = owner['meta'];
    out.add(<String, dynamic>{
      ...owner,
      'document_id': documentId,
      'question_number': '$number',
      'source_order': number,
      'meta': <String, dynamic>{
        if (ownerMeta is Map) ...Map<String, dynamic>.from(ownerMeta),
        if (score != null && score > 0) 'score_point': score,
        'mock_slot': <String, dynamic>{
          'exam_id': text(item['exam_id']),
          'section': section,
          'number': number,
          'owner_document_id': text(owner['document_id']),
        },
      },
    });
  }
  return out;
}

/// 문제은행 문항 목록이 읽는 `pb_questions` 컬럼.
const List<String> _pbQuestionListColumns = <String>[
  'id',
  'question_uid',
  'document_id',
  'question_number',
  'question_type',
  'stem',
  'choices',
  'objective_choices',
  'allow_objective',
  'allow_subjective',
  'objective_answer_key',
  'subjective_answer',
  'reviewer_notes',
  'equations',
  'source_page',
  'source_order',
  'curriculum_code',
  'source_type_code',
  'school_level',
  'grade_key',
  'course_key',
  'course_label',
  'grade_label',
  'exam_year',
  'semester_label',
  'exam_term_label',
  'school_name',
  'publisher_name',
  'material_name',
  'confidence',
  'figure_refs',
  'meta',
  'created_at',
];

/// 문서 정렬용: 초·중·고 단계와 학년 숫자를 휴리스틱으로 합친 값(작을수록 저학년 쪽).
int pbDocumentGradeSortRank(String gradeLabel, String courseLabel) {
  final merged = '$gradeLabel$courseLabel'.replaceAll(RegExp(r'\s'), '');
  var levelBase = 500;
  if (merged.contains('초')) {
    levelBase = 0;
  } else if (merged.contains('중')) {
    levelBase = 100;
  } else if (merged.contains('고')) {
    levelBase = 200;
  }
  final m = RegExp(r'(\d+)').firstMatch(merged);
  final n = m != null ? int.tryParse(m.group(1) ?? '') ?? 50 : 50;
  return levelBase + n;
}

/// `pb_documents` 한 행(매니저 추출 단위) 요약 — 문제은행 왼쪽 문서 목록용.
class LearningProblemDocumentSummary {
  const LearningProblemDocumentSummary({
    required this.id,
    required this.schoolName,
    required this.sourceFilename,
    required this.schoolLevel,
    required this.gradeKey,
    required this.courseKey,
    required this.courseLabel,
    required this.gradeLabel,
    required this.publisherName,
    required this.materialName,
    required this.meta,
    this.examYear,
    this.semesterLabel = '',
    this.examTermLabel = '',
    this.updatedAt,
  });

  final String id;
  final String schoolName;
  final String sourceFilename;
  final String schoolLevel;
  final String gradeKey;
  final String courseKey;
  final String courseLabel;
  final String gradeLabel;
  final String publisherName;
  final String materialName;
  final Map<String, dynamic> meta;
  final int? examYear;
  final String semesterLabel;
  final String examTermLabel;
  final DateTime? updatedAt;

  String get displayTitle {
    final material = materialName.trim();
    if (material.isNotEmpty) return material;
    final name = sourceFilename.trim();
    if (name.isNotEmpty) return name;
    final raw = id.trim();
    if (raw.length <= 12) return raw.isEmpty ? '(문서)' : raw;
    return '${raw.substring(0, 12)}…';
  }

  /// 내신 기출 트리 문서 행 — `학년 학기 중간|기말 (과목)` (원본 파일명은 유지).
  String get schoolPastTreeLabel {
    final grade = _schoolPastGradeLabel(gradeLabel, gradeKey);
    final semester = _schoolPastSemesterLabel(semesterLabel, courseKey);
    final term = _schoolPastExamTermLabel(examTermLabel);
    final subject = courseLabel.trim();

    final head = <String>[
      if (grade.isNotEmpty) grade,
      if (semester.isNotEmpty) semester,
      if (term.isNotEmpty) term,
    ].join(' ');

    if (head.isNotEmpty && subject.isNotEmpty) return '$head ($subject)';
    if (head.isNotEmpty) return head;
    if (subject.isNotEmpty) return subject;
    return displayTitle;
  }

  String get textbookBookId {
    final scope = _mapOrEmpty(meta['textbook_scope'] ?? meta['textbookScope']);
    final raw = '${scope['book_id'] ?? scope['bookId'] ?? ''}'.trim();
    if (raw.isNotEmpty) return raw;
    final direct = '${meta['book_id'] ?? meta['bookId'] ?? ''}'.trim();
    return direct;
  }

  /// 트리에서 학교/연도를 따로 쓰므로 행 부제는 과정·학년·시험 메타 중심.
  String get displaySubtitle {
    final parts = <String>[];
    final cg = <String>[
      courseLabel.trim(),
      gradeLabel.trim(),
    ].where((e) => e.isNotEmpty).join(' · ');
    if (cg.isNotEmpty) parts.add(cg);
    final sem = semesterLabel.trim();
    final term = examTermLabel.trim();
    if (sem.isNotEmpty && term.isNotEmpty) {
      parts.add('$sem · $term');
    } else if (sem.isNotEmpty) {
      parts.add(sem);
    } else if (term.isNotEmpty) {
      parts.add(term);
    }
    return parts.join(' · ');
  }
}

String _schoolPastGradeLabel(String gradeLabel, String gradeKey) {
  var label = gradeLabel.trim();
  if (label.isEmpty) {
    final key = gradeKey.trim();
    if (key.isEmpty) return '';
    for (final grade in NaesinExamContext.allGradeOptions()) {
      if (grade.key == key) {
        label = grade.label;
        break;
      }
    }
    if (label.isEmpty) label = key;
  }
  return _appendSchoolYearSuffix(label);
}

String _appendSchoolYearSuffix(String label) {
  final trimmed = label.trim();
  if (trimmed.isEmpty) return '';
  if (trimmed.endsWith('학년')) return trimmed;
  final middleHigh = RegExp(r'^(?:중|고)(\d+)$').firstMatch(trimmed);
  if (middleHigh != null) {
    return '${middleHigh.group(1)}학년';
  }
  return '$trimmed학년';
}

String _schoolPastSemesterLabel(String semesterLabel, String courseKey) {
  final label = semesterLabel.trim();
  if (label == '1학기' || label == '2학기') return label;
  final key = courseKey.trim();
  if (key.endsWith('-1') || key.endsWith('-c1')) return '1학기';
  if (key.endsWith('-2') || key.endsWith('-c2')) return '2학기';
  return '';
}

String _schoolPastExamTermLabel(String examTermLabel) {
  final label = examTermLabel.trim();
  if (label == '중간' || label == '기말') return label;
  if (label.contains('중간')) return '중간';
  if (label.contains('기말')) return '기말';
  return '';
}

class LearningProblemExportJob {
  const LearningProblemExportJob({
    required this.id,
    required this.academyId,
    required this.documentId,
    required this.status,
    required this.templateProfile,
    required this.paperSize,
    required this.includeAnswerSheet,
    required this.includeExplanation,
    required this.selectedQuestionUids,
    required this.outputUrl,
    required this.outputStorageBucket,
    required this.outputStoragePath,
    required this.pageCount,
    required this.errorCode,
    required this.errorMessage,
    required this.renderHash,
    required this.previewOnly,
    required this.options,
    required this.resultSummary,
    required this.createdAt,
    required this.updatedAt,
    this.startedAt,
    this.finishedAt,
    this.selectedQuestionRowIds = const <String>[],
  });

  final String id;
  final String academyId;
  final String documentId;
  final String status;
  final String templateProfile;
  final String paperSize;
  final bool includeAnswerSheet;
  final bool includeExplanation;
  final List<String> selectedQuestionUids;
  List<String> get selectedQuestionIds => selectedQuestionUids;

  /// `pb_exports.selected_question_ids` (pb_questions.id). The uid list above
  /// comes from options and holds question_uid values.
  final List<String> selectedQuestionRowIds;
  final String outputUrl;
  final String outputStorageBucket;
  final String outputStoragePath;
  final int pageCount;
  final String errorCode;
  final String errorMessage;
  final String renderHash;
  final bool previewOnly;
  final Map<String, dynamic> options;
  final Map<String, dynamic> resultSummary;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? startedAt;
  final DateTime? finishedAt;

  bool get isTerminal =>
      status == 'completed' || status == 'failed' || status == 'cancelled';

  factory LearningProblemExportJob.fromMap(Map<String, dynamic> map) {
    final options = _mapOrEmpty(map['options']);
    final resultSummary = _mapOrEmpty(map['result_summary']);
    final selectedQuestionUidsRaw =
        _listOrEmpty(options['selectedQuestionUidsOrdered']).isNotEmpty
            ? options['selectedQuestionUidsOrdered']
            : (_listOrEmpty(options['selectedQuestionIdsOrdered']).isNotEmpty
                ? options['selectedQuestionIdsOrdered']
                : map['selected_question_ids']);
    return LearningProblemExportJob(
      id: '${map['id'] ?? ''}',
      academyId: '${map['academy_id'] ?? ''}',
      documentId: '${map['document_id'] ?? ''}',
      status: '${map['status'] ?? ''}',
      templateProfile: '${map['template_profile'] ?? ''}',
      paperSize: '${map['paper_size'] ?? ''}',
      includeAnswerSheet: map['include_answer_sheet'] == true,
      includeExplanation: map['include_explanation'] == true,
      selectedQuestionUids:
          _listOrEmpty(selectedQuestionUidsRaw).map((e) => '$e').toList(),
      outputUrl: '${map['output_url'] ?? ''}',
      outputStorageBucket: '${map['output_storage_bucket'] ?? ''}'.trim(),
      outputStoragePath: '${map['output_storage_path'] ?? ''}'.trim(),
      pageCount: _intOrZero(map['page_count']),
      errorCode: '${map['error_code'] ?? ''}',
      errorMessage: '${map['error_message'] ?? ''}',
      renderHash: '${map['render_hash'] ?? options['renderHash'] ?? ''}'.trim(),
      previewOnly:
          map['preview_only'] == true || options['previewOnly'] == true,
      options: options,
      resultSummary: resultSummary,
      createdAt: _dateTimeOrNull(map['created_at']) ?? DateTime.now(),
      updatedAt: _dateTimeOrNull(map['updated_at']) ?? DateTime.now(),
      startedAt: _dateTimeOrNull(map['started_at']),
      finishedAt: _dateTimeOrNull(map['finished_at']),
      selectedQuestionRowIds: _listOrEmpty(map['selected_question_ids'])
          .map((e) => '$e'.trim())
          .where((e) => e.isNotEmpty)
          .toList(growable: false),
    );
  }
}

class LearningProblemPdfPreviewArtifact {
  const LearningProblemPdfPreviewArtifact({
    required this.questionId,
    required this.questionUid,
    required this.status,
    required this.jobId,
    required this.pdfUrl,
    required this.thumbnailUrl,
    required this.error,
    required this.pollAfterMs,
  });

  final String questionId;
  final String questionUid;
  final String status;
  final String jobId;
  final String pdfUrl;
  final String thumbnailUrl;
  final String error;
  final int pollAfterMs;

  bool get isPending => status == 'queued' || status == 'running';
  bool get isCompleted => status == 'completed';
  bool get isFailed => status == 'failed' || status == 'cancelled';

  factory LearningProblemPdfPreviewArtifact.fromMap(
    Map<String, dynamic> map, {
    int defaultPollAfterMs = 0,
  }) {
    return LearningProblemPdfPreviewArtifact(
      questionId: '${map['questionId'] ?? ''}'.trim(),
      questionUid: '${map['questionUid'] ?? ''}'.trim(),
      status: '${map['status'] ?? ''}'.trim().toLowerCase(),
      jobId: '${map['jobId'] ?? ''}'.trim(),
      pdfUrl: '${map['pdfUrl'] ?? ''}'.trim(),
      thumbnailUrl: '${map['thumbnailUrl'] ?? ''}'.trim(),
      error: '${map['error'] ?? ''}'.trim(),
      pollAfterMs: _intOrZero(map['pollAfterMs'] ?? defaultPollAfterMs),
    );
  }
}

class LearningProblemAnswerRender {
  const LearningProblemAnswerRender({
    required this.key,
    required this.url,
    required this.width,
    required this.height,
    required this.pixelRatio,
    required this.cached,
    required this.error,
    this.styleVersion = '',
    this.displayWidthDp,
    this.displayHeightDp,
    this.rowHeightDp,
    this.layoutProfile = '',
    this.transparent = false,
  });

  final String key;
  final String url;
  final int width;
  final int height;
  final double pixelRatio;
  final bool cached;
  final String error;
  final String styleVersion;
  final double? displayWidthDp;
  final double? displayHeightDp;
  final double? rowHeightDp;
  final String layoutProfile;

  /// 배경 없는 알파 글리프 PNG 여부 — true 면 앱이 테마 색으로 틴트해 그린다.
  final bool transparent;

  bool get hasImage => url.trim().isNotEmpty;

  factory LearningProblemAnswerRender.fromMap(Map<String, dynamic> map) {
    return LearningProblemAnswerRender(
      key: '${map['key'] ?? ''}'.trim(),
      url: '${map['url'] ?? ''}'.trim(),
      width: _intOrZero(map['width']),
      height: _intOrZero(map['height']),
      pixelRatio: _doubleOrZero(map['pixelRatio']) <= 0
          ? 7.0
          : _doubleOrZero(map['pixelRatio']),
      cached: map['cached'] == true,
      error: '${map['error'] ?? ''}'.trim(),
      styleVersion:
          '${map['styleVersion'] ?? map['style_version'] ?? ''}'.trim(),
      displayWidthDp: _positiveDoubleOrNull(
          map['displayWidthDp'] ?? map['display_width_dp']),
      displayHeightDp: _positiveDoubleOrNull(
          map['displayHeightDp'] ?? map['display_height_dp']),
      rowHeightDp:
          _positiveDoubleOrNull(map['rowHeightDp'] ?? map['row_height_dp']),
      layoutProfile:
          '${map['layoutProfile'] ?? map['layout_profile'] ?? ''}'.trim(),
      transparent: map['transparent'] == true,
    );
  }
}

const String kUnifiedAnswerRenderStyleVersion =
    'answer-xelatex-v10-rightsheet-asset-driven';
const List<String> kUnifiedAnswerRenderStyleVersionFallbacks = <String>[];

/// v11 uniform-line 파일럿 스타일 — 줄 스트럿으로 한 줄짜리 정답 높이를 통일하고
/// 세트형 정답은 파트별 이미지('sourceId#(1)' 키)를 추가로 내려준다.
const String kUnifiedAnswerRenderStyleVersionV11 =
    'answer-xelatex-v11-uniform-line';

Map<String, dynamic> _withConsistentAssignmentSubjectTitle(
  Map<String, dynamic> renderConfig,
) {
  final currentSubject = '${renderConfig['subjectTitleText'] ?? ''}'
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (currentSubject.isNotEmpty && currentSubject != '수학 영역') {
    return renderConfig;
  }

  final headers = _listOrEmpty(renderConfig['titlePageHeaders']);
  for (final raw in headers) {
    final row = _mapOrEmpty(raw);
    final page = _intOrNull(row['page']);
    if (page != null && page != 1) continue;
    final title = '${row['title'] ?? row['subjectTitleText'] ?? ''}'
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (title.isEmpty || title == '수학 영역') continue;
    return <String, dynamic>{
      ...renderConfig,
      'subjectTitleText': title,
    };
  }
  return renderConfig;
}

class LearningProblemDocumentExportPreset {
  const LearningProblemDocumentExportPreset({
    required this.id,
    required this.academyId,
    required this.sourceDocumentId,
    required this.sourceDocumentIds,
    required this.documentId,
    required this.presetKind,
    required this.displayName,
    required this.sourceDocumentName,
    required this.documentName,
    required this.storedPaperSize,
    required this.renderConfig,
    required this.selectedQuestionUids,
    required this.selectedQuestionCount,
    required this.questionModeByQuestionUid,
    required this.titlePageTopText,
    required this.includeAcademyLogo,
    required this.timeLimitText,
    required this.includeQuestionScore,
    required this.questionScoreByQuestionUid,
    this.assignmentLibraryOrder,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String academyId;
  final String sourceDocumentId;
  final List<String> sourceDocumentIds;
  final String documentId;
  final String presetKind;
  final String displayName;
  final String sourceDocumentName;
  final String documentName;
  final String storedPaperSize;
  final Map<String, dynamic> renderConfig;
  final List<String> selectedQuestionUids;
  final int selectedQuestionCount;
  final Map<String, String> questionModeByQuestionUid;
  final String titlePageTopText;
  final bool includeAcademyLogo;
  final String timeLimitText;
  final bool includeQuestionScore;
  final Map<String, double> questionScoreByQuestionUid;
  final int? assignmentLibraryOrder;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  String get templateProfile =>
      '${renderConfig['templateProfile'] ?? ''}'.trim();
  String get paperSize {
    final fromConfig = '${renderConfig['paperSize'] ?? ''}'.trim();
    return fromConfig.isNotEmpty ? fromConfig : storedPaperSize.trim();
  }

  String get naesinLinkKey => '${renderConfig['naesinLinkKey'] ?? ''}'.trim();
  String get naesinCellLabel =>
      '${renderConfig['naesinCellLabel'] ?? ''}'.trim();
  String get naesinCurriculumCode {
    final raw =
        '${renderConfig['naesinCurriculumCode'] ?? renderConfig['curriculumCode'] ?? ''}'
            .trim();
    return raw == 'rev_2015' ? 'rev_2015' : 'rev_2022';
  }

  bool get isGeneratedAssignment => presetKind == 'assignment';
  String get assignmentBookLabel =>
      '${renderConfig['assignmentBookLabel'] ?? renderConfig['assignmentBookName'] ?? sourceDocumentName}'
          .trim();
  String get assignmentGradeLabel =>
      '${renderConfig['assignmentGradeLabel'] ?? ''}'.trim();
  String get assignmentCourseLabel =>
      '${renderConfig['assignmentCourseLabel'] ?? ''}'.trim();
  List<String> get selectedQuestionIds => selectedQuestionUids;
  Map<String, String> get questionModeByQuestionId => questionModeByQuestionUid;
  Map<String, double> get questionScoreByQuestionId =>
      questionScoreByQuestionUid;

  factory LearningProblemDocumentExportPreset.fromMap(
    Map<String, dynamic> map,
  ) {
    final renderConfig = _withConsistentAssignmentSubjectTitle(_mapOrEmpty(
      map['render_config'] is Map ? map['render_config'] : map['renderConfig'],
    ));
    final modeMapRaw = _mapOrEmpty(
      map['question_mode_by_question_uid'] is Map
          ? map['question_mode_by_question_uid']
          : (map['questionModeByQuestionUid'] is Map
              ? map['questionModeByQuestionUid']
              : (map['question_mode_by_question_id'] is Map
                  ? map['question_mode_by_question_id']
                  : map['questionModeByQuestionId'])),
    );
    final selectedQuestionUids = _listOrEmpty(
      map['selected_question_uids'] is List
          ? map['selected_question_uids']
          : (_listOrEmpty(map['selectedQuestionUids']).isNotEmpty
              ? map['selectedQuestionUids']
              : (map['selected_question_ids'] is List
                  ? map['selected_question_ids']
                  : map['selectedQuestionIds'])),
    )
        .map((e) => '$e'.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    final sourceDocumentIds = _listOrEmpty(
      map['source_document_ids'] is List
          ? map['source_document_ids']
          : map['sourceDocumentIds'],
    )
        .map((e) => '$e'.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    final sourceDocumentName =
        '${map['source_document_name'] ?? map['sourceDocumentName'] ?? ''}'
            .trim();
    final documentName =
        '${map['document_name'] ?? map['documentName'] ?? ''}'.trim();
    final displayName =
        '${map['display_name'] ?? map['displayName'] ?? ''}'.trim();
    final selectedQuestionCount = _intOrNull(
          map['selected_question_count'] ?? map['selectedQuestionCount'],
        ) ??
        selectedQuestionUids.length;
    final fallbackDisplayName = displayName.isNotEmpty
        ? displayName
        : (documentName.isNotEmpty
            ? documentName
            : (sourceDocumentName.isNotEmpty ? sourceDocumentName : '세팅저장'));
    final titlePageTopText = '${renderConfig['titlePageTopText'] ?? ''}'
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final includeAcademyLogo = renderConfig['includeAcademyLogo'] == true;
    final timeLimitText = '${renderConfig['timeLimitText'] ?? ''}'
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final includeQuestionScore = renderConfig['includeQuestionScore'] == true;
    final questionScoreByQuestionUid = _scoreMapFromDynamic(
      renderConfig['questionScoreByQuestionUid'] ??
          renderConfig['questionScoreByQuestionId'],
    );
    final sourceDocumentId =
        '${map['source_document_id'] ?? map['sourceDocumentId'] ?? ''}'.trim();
    final rawPresetKind =
        '${map['preset_kind'] ?? map['presetKind'] ?? renderConfig['presetKind'] ?? ''}'
            .trim()
            .toLowerCase();
    final presetKind = rawPresetKind == 'assignment' ||
            rawPresetKind == 'generated_assignment' ||
            rawPresetKind == 'homework'
        ? 'assignment'
        : 'settings';
    final resolvedSourceDocumentIds = sourceDocumentIds.isNotEmpty
        ? sourceDocumentIds
        : (sourceDocumentId.isNotEmpty
            ? <String>[sourceDocumentId]
            : const <String>[]);
    final modeMap = <String, String>{};
    for (final entry in modeMapRaw.entries) {
      final id = entry.key.trim();
      if (id.isEmpty) continue;
      final mode = '${entry.value ?? ''}'.trim();
      if (mode.isEmpty) continue;
      modeMap[id] = mode;
    }
    return LearningProblemDocumentExportPreset(
      id: '${map['id'] ?? ''}'.trim(),
      academyId: '${map['academy_id'] ?? map['academyId'] ?? ''}'.trim(),
      sourceDocumentId: sourceDocumentId,
      sourceDocumentIds: resolvedSourceDocumentIds,
      documentId: '${map['document_id'] ?? map['documentId'] ?? ''}'.trim(),
      presetKind: presetKind,
      displayName: fallbackDisplayName,
      sourceDocumentName: sourceDocumentName,
      documentName: documentName,
      storedPaperSize: '${map['paper_size'] ?? map['paperSize'] ?? ''}'.trim(),
      renderConfig: renderConfig,
      selectedQuestionUids: selectedQuestionUids,
      selectedQuestionCount: selectedQuestionCount,
      questionModeByQuestionUid: modeMap,
      titlePageTopText:
          titlePageTopText.isEmpty ? '2026학년도 대학수학능력시험 문제지' : titlePageTopText,
      includeAcademyLogo: includeAcademyLogo,
      timeLimitText: timeLimitText,
      includeQuestionScore: includeQuestionScore,
      questionScoreByQuestionUid: questionScoreByQuestionUid,
      assignmentLibraryOrder: _intOrNull(
        map['assignment_library_order'] ??
            map['assignmentLibraryOrder'] ??
            renderConfig['assignmentLibraryOrder'],
      ),
      createdAt: _dateTimeOrNull(map['created_at'] ?? map['createdAt']),
      updatedAt: _dateTimeOrNull(map['updated_at'] ?? map['updatedAt']),
    );
  }
}

class LearningProblemSavedSettingsDocumentResult {
  const LearningProblemSavedSettingsDocumentResult({
    required this.documentId,
    required this.copiedQuestionCount,
    required this.selectedQuestionUids,
    this.preset,
  });

  final String documentId;
  final int copiedQuestionCount;
  final List<String> selectedQuestionUids;
  List<String> get selectedQuestionIds => selectedQuestionUids;
  final LearningProblemDocumentExportPreset? preset;

  factory LearningProblemSavedSettingsDocumentResult.fromGatewayResponse(
    Map<String, dynamic> payload,
  ) {
    final document = _mapOrEmpty(payload['document']);
    final presetMap = _mapOrEmpty(payload['preset']);
    return LearningProblemSavedSettingsDocumentResult(
      documentId:
          '${document['id'] ?? payload['sourceDocumentId'] ?? ''}'.trim(),
      copiedQuestionCount: _intOrZero(payload['copiedQuestionCount']),
      selectedQuestionUids: _listOrEmpty(
        _listOrEmpty(payload['selectedQuestionUids']).isNotEmpty
            ? payload['selectedQuestionUids']
            : payload['selectedQuestionIds'],
      )
          .map((e) => '$e'.trim())
          .where((e) => e.isNotEmpty)
          .toList(growable: false),
      preset: presetMap.isEmpty
          ? null
          : LearningProblemDocumentExportPreset.fromMap(presetMap),
    );
  }
}

class LearningProblemLiveRelease {
  const LearningProblemLiveRelease({
    required this.id,
    required this.academyId,
    required this.presetId,
    required this.sourceDocumentIds,
    required this.templateProfile,
    required this.paperSize,
    required this.activeExportJobId,
    required this.frozenExportJobId,
    required this.policy,
    required this.note,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String academyId;
  final String presetId;
  final List<String> sourceDocumentIds;
  final String templateProfile;
  final String paperSize;
  final String activeExportJobId;
  final String frozenExportJobId;
  final Map<String, dynamic> policy;
  final String note;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  factory LearningProblemLiveRelease.fromMap(Map<String, dynamic> map) {
    final sourceDocIds = _listOrEmpty(
      map['source_document_ids'] is List
          ? map['source_document_ids']
          : map['sourceDocumentIds'],
    )
        .map((e) => '$e'.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    return LearningProblemLiveRelease(
      id: '${map['id'] ?? ''}'.trim(),
      academyId: '${map['academy_id'] ?? map['academyId'] ?? ''}'.trim(),
      presetId: '${map['preset_id'] ?? map['presetId'] ?? ''}'.trim(),
      sourceDocumentIds: sourceDocIds,
      templateProfile:
          '${map['template_profile'] ?? map['templateProfile'] ?? ''}'.trim(),
      paperSize: '${map['paper_size'] ?? map['paperSize'] ?? ''}'.trim(),
      activeExportJobId:
          '${map['active_export_job_id'] ?? map['activeExportJobId'] ?? ''}'
              .trim(),
      frozenExportJobId:
          '${map['frozen_export_job_id'] ?? map['frozenExportJobId'] ?? ''}'
              .trim(),
      policy: _mapOrEmpty(map['policy']),
      note: '${map['note'] ?? ''}'.trim(),
      createdAt: _dateTimeOrNull(map['created_at']),
      updatedAt: _dateTimeOrNull(map['updated_at']),
    );
  }
}

/// 학생 화면용으로 구워 둔 문항 PDF. 키가 없으면 그 문항은 V2 썸네일로 남긴다.
class BakedQuestionPdfPreviews {
  const BakedQuestionPdfPreviews({
    this.itemPdfByQuestionId = const <String, String>{},
    this.commonPdfByQuestionId = const <String, String>{},
  });

  final Map<String, String> itemPdfByQuestionId;
  final Map<String, String> commonPdfByQuestionId;

  static const empty = BakedQuestionPdfPreviews();
}

class LearningProblemBankService {
  LearningProblemBankService({
    SupabaseClient? client,
    http.Client? httpClient,
    String? gatewayBaseUrl,
    String? gatewayApiKey,
  })  : _client = client ?? Supabase.instance.client,
        _http = httpClient ?? http.Client(),
        _gatewayBaseUrl = _resolveGatewayUrl(gatewayBaseUrl),
        _gatewayApiKey = (gatewayApiKey ??
                const String.fromEnvironment('PB_GATEWAY_API_KEY',
                    defaultValue: ''))
            .trim();

  static final StreamController<void> generatedAssignmentChanged =
      StreamController<void>.broadcast();

  static String normalizePresetKind(String raw) {
    final value = raw.trim().toLowerCase();
    if (value == 'assignment' ||
        value == 'generated_assignment' ||
        value == 'homework') {
      return 'assignment';
    }
    return 'settings';
  }

  static String _resolveGatewayUrl(String? explicit) {
    if (explicit != null && explicit.trim().isNotEmpty) {
      return _usableGatewayUrl(explicit);
    }
    const dartDefine =
        String.fromEnvironment('PB_GATEWAY_URL', defaultValue: '');
    if (dartDefine.isNotEmpty) return _usableGatewayUrl(dartDefine);
    try {
      final envValue = Platform.environment['PB_GATEWAY_URL'] ?? '';
      if (envValue.isNotEmpty) return _usableGatewayUrl(envValue);
    } catch (_) {}
    return _isMobilePlatform ? '' : 'http://localhost:8787';
  }

  static bool get _isMobilePlatform {
    try {
      return Platform.isIOS || Platform.isAndroid;
    } catch (_) {
      return false;
    }
  }

  static String _usableGatewayUrl(String raw) {
    final value = raw.trim();
    if (!_isMobilePlatform) return value;
    final uri = Uri.tryParse(value);
    final host = (uri?.host ?? '').toLowerCase();
    if (host == 'localhost' || host == '127.0.0.1' || host == '::1') {
      return '';
    }
    return value;
  }

  final SupabaseClient _client;
  final http.Client _http;
  final String _gatewayBaseUrl;
  final String _gatewayApiKey;

  bool get hasGateway => _gatewayBaseUrl.isNotEmpty;

  /// [documentIds] 가운데 가형·나형 구간 문서의 "다른 구간 문항을 가리키는 자리"를 목록 행으로 읽는다.
  /// 그 문항이 공개돼 있고 목록에 아직 없을 때만 나온다. 읽지 못하면 빈 목록(문항 목록은 그대로 나온다).
  Future<List<Map<String, dynamic>>> _loadMockSlotRows({
    required String academyId,
    required Set<String> documentIds,
    required Set<String> listedQuestionIds,
  }) async {
    if (documentIds.isEmpty) return const <Map<String, dynamic>>[];
    try {
      final sections = <Map<String, dynamic>>[];
      for (final chunk
          in _chunkStrings(documentIds.toList(growable: false), 250)) {
        final rows = await _client
            .from('mock_exam_sections')
            .select('exam_id,section,pb_document_id')
            .inFilter('section', const <String>['ga', 'na'])
            .inFilter('pb_document_id', chunk);
        sections.addAll(_listOrEmpty(rows).map(_mapOrEmpty));
      }
      if (sections.isEmpty) return const <Map<String, dynamic>>[];
      final examIds = <String>{
        for (final s in sections) '${s['exam_id'] ?? ''}'.trim(),
      }..remove('');
      final items = <Map<String, dynamic>>[];
      for (final chunk in _chunkStrings(examIds.toList(growable: false), 250)) {
        final rows = await _client
            .from('mock_exam_items')
            .select('exam_id,section,problem_number,pb_question_id,score')
            .inFilter('exam_id', chunk)
            .not('merged_at', 'is', null)
            .order('problem_number', ascending: true);
        items.addAll(_listOrEmpty(rows).map(_mapOrEmpty));
      }
      final ownerIds = <String>{
        for (final it in items) '${it['pb_question_id'] ?? ''}'.trim(),
      }
        ..remove('')
        ..removeAll(listedQuestionIds);
      if (ownerIds.isEmpty) return const <Map<String, dynamic>>[];
      final owners = <Map<String, dynamic>>[];
      for (final chunk in _chunkStrings(ownerIds.toList(growable: false), 250)) {
        final rows = await _client
            .from('pb_questions')
            .select(_pbQuestionListColumns.join(','))
            .eq('academy_id', academyId)
            .eq('is_published', true)
            .inFilter('id', chunk);
        owners.addAll(_listOrEmpty(rows).map(_mapOrEmpty));
      }
      return pbMockSlotRows(
        sections: sections,
        mergedItems: items,
        ownerQuestions: owners,
        listedQuestionIds: listedQuestionIds,
      );
    } catch (_) {
      return const <Map<String, dynamic>>[];
    }
  }

  static const _previewBucket = 'problem-previews';
  static const _batchPreviewVersion = 'pb_render_v5_ind_set_split_1';

  Uri _gatewayUri(String path, [Map<String, String>? query]) {
    final base = _gatewayBaseUrl.endsWith('/')
        ? _gatewayBaseUrl.substring(0, _gatewayBaseUrl.length - 1)
        : _gatewayBaseUrl;
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    final uri = Uri.parse('$base$normalizedPath');
    if (query == null || query.isEmpty) return uri;
    return uri.replace(queryParameters: query);
  }

  Map<String, String> _gatewayHeaders() {
    final out = <String, String>{
      'Content-Type': 'application/json',
    };
    if (_gatewayApiKey.isNotEmpty) {
      out['x-api-key'] = _gatewayApiKey;
    }
    return out;
  }

  Future<Map<String, dynamic>> _gatewayGet(
    String path, {
    Map<String, String>? query,
  }) async {
    final uri = _gatewayUri(path, query);
    final res = await _http.get(uri, headers: _gatewayHeaders());
    final decoded = _decodeJsonMap(res.body);
    if (res.statusCode < 200 ||
        res.statusCode >= 300 ||
        decoded['ok'] != true) {
      throw Exception(
        'gateway_get_failed(${res.statusCode}): ${decoded['error'] ?? decoded['message'] ?? res.body}',
      );
    }
    return decoded;
  }

  Future<Map<String, dynamic>> _gatewayPost(
    String path, {
    required Map<String, dynamic> body,
  }) async {
    final uri = _gatewayUri(path);
    final res = await _http.post(
      uri,
      headers: _gatewayHeaders(),
      body: jsonEncode(body),
    );
    final decoded = _decodeJsonMap(res.body);
    if (res.statusCode < 200 ||
        res.statusCode >= 300 ||
        decoded['ok'] != true) {
      throw Exception(
        'gateway_post_failed(${res.statusCode}): ${decoded['error'] ?? decoded['message'] ?? res.body}',
      );
    }
    return decoded;
  }

  Map<String, dynamic> _decodeJsonMap(String raw) {
    try {
      final value = jsonDecode(raw);
      if (value is Map<String, dynamic>) return value;
      if (value is Map) {
        return value.map((k, dynamic v) => MapEntry('$k', v));
      }
      return <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<List<LearningProblemDocumentSummary>> listReadyDocuments({
    required String academyId,
    List<String> curriculumCodes = const <String>[],
    required String schoolLevel,
    required String detailedCourse,
    required String sourceTypeCode,
    int limit = 2000,
  }) async {
    final dbCodes = pbSourceTypeCodesForLearningUi(sourceTypeCode);
    var query = _client
        .from('pb_documents')
        .select(
          'id,school_name,publisher_name,material_name,school_level,grade_key,course_key,course_label,grade_label,source_type_code,curriculum_code,meta,source_filename,updated_at,exam_year,semester_label,exam_term_label,pb_questions!inner()',
        )
        .eq('academy_id', academyId)
        .inFilter('source_type_code', dbCodes)
        .eq('pb_questions.is_published', true);
    query = _applyCurriculumCodeFilter(query, curriculumCodes);
    final rows = await query.limit(limit);

    final list = <LearningProblemDocumentSummary>[];
    for (final item in (rows as List<dynamic>)) {
      final row = _mapOrEmpty(item);
      if (_isSavedSettingsDocumentRow(row)) continue;
      final docId = '${row['id'] ?? ''}'.trim();
      if (docId.isEmpty) continue;
      final courseLabel = '${row['course_label'] ?? ''}'.trim();
      final gradeLabel = '${row['grade_label'] ?? ''}'.trim();
      final rowSchoolLevel = '${row['school_level'] ?? ''}'.trim();
      final courseKey = '${row['course_key'] ?? ''}'.trim();
      if (!_matchesLevel(
          schoolLevel, courseLabel, gradeLabel, rowSchoolLevel)) {
        continue;
      }
      if (!_matchesDetailedCourse(
        detailedCourse,
        courseLabel,
        gradeLabel,
        courseKey,
      )) {
        continue;
      }
      list.add(
        LearningProblemDocumentSummary(
          id: docId,
          schoolName: '${row['school_name'] ?? ''}'.trim(),
          sourceFilename: '${row['source_filename'] ?? ''}'.trim(),
          schoolLevel: rowSchoolLevel,
          gradeKey: '${row['grade_key'] ?? ''}'.trim(),
          courseKey: courseKey,
          courseLabel: courseLabel,
          gradeLabel: gradeLabel,
          publisherName: '${row['publisher_name'] ?? ''}'.trim(),
          materialName: '${row['material_name'] ?? ''}'.trim(),
          meta: _mapOrEmpty(row['meta']),
          examYear: _intOrNull(row['exam_year']),
          semesterLabel: '${row['semester_label'] ?? ''}'.trim(),
          examTermLabel: '${row['exam_term_label'] ?? ''}'.trim(),
          updatedAt: _dateTimeOrNull(row['updated_at']),
        ),
      );
    }
    list.sort((a, b) {
      final ae = a.schoolName.trim().isEmpty;
      final be = b.schoolName.trim().isEmpty;
      if (ae != be) return ae ? 1 : -1;
      final c = a.schoolName.compareTo(b.schoolName);
      if (c != 0) return c;
      final ya = a.examYear;
      final yb = b.examYear;
      if (ya != yb) {
        if (ya == null && yb == null) {
          // fall through
        } else if (ya == null) {
          return 1;
        } else if (yb == null) {
          return -1;
        } else {
          final ycmp = yb.compareTo(ya);
          if (ycmp != 0) return ycmp;
        }
      }
      final ga = pbDocumentGradeSortRank(a.gradeLabel, a.courseLabel);
      final gb = pbDocumentGradeSortRank(b.gradeLabel, b.courseLabel);
      if (ga != gb) return ga.compareTo(gb);
      final f = a.sourceFilename.compareTo(b.sourceFilename);
      if (f != 0) return f;
      final ua = a.updatedAt;
      final ub = b.updatedAt;
      if (ua == null && ub == null) return a.id.compareTo(b.id);
      if (ua == null) return 1;
      if (ub == null) return -1;
      final t = ub.compareTo(ua);
      if (t != 0) return t;
      return a.id.compareTo(b.id);
    });
    return list;
  }

  Future<List<LearningProblemQuestion>> searchQuestions({
    required String academyId,
    List<String> curriculumCodes = const <String>[],
    required String schoolLevel,
    required String detailedCourse,
    required String sourceTypeCode,
    String? schoolName,
    String? documentId,
    int limit = 400,
  }) async {
    final safeDocId = (documentId ?? '').trim();
    final safeSchoolName = (schoolName ?? '').trim();
    final dbSourceCodes = pbSourceTypeCodesForLearningUi(sourceTypeCode);
    var readyDocQuery = _client
        .from('pb_documents')
        .select(
          'id,source_filename,school_name,school_level,grade_key,course_key,course_label,grade_label,curriculum_code,source_type_code,meta,pb_questions!inner()',
        )
        .eq('academy_id', academyId)
        .inFilter('source_type_code', dbSourceCodes)
        .eq('pb_questions.is_published', true);
    readyDocQuery = _applyCurriculumCodeFilter(readyDocQuery, curriculumCodes);
    final readyDocRows = await readyDocQuery.limit(4000);

    final readyDocIds = <String>{};
    final documentNameMap = <String, String>{};
    final documentMetaMap = <String, Map<String, dynamic>>{};
    for (final item in (readyDocRows as List<dynamic>)) {
      final row = _mapOrEmpty(item);
      if (_isSavedSettingsDocumentRow(row)) continue;
      final docId = '${row['id'] ?? ''}'.trim();
      if (docId.isEmpty) continue;
      if (safeDocId.isNotEmpty && docId != safeDocId) {
        continue;
      }
      final docSchoolName = '${row['school_name'] ?? ''}'.trim();
      if (safeDocId.isEmpty &&
          safeSchoolName.isNotEmpty &&
          docSchoolName != safeSchoolName) {
        continue;
      }
      final courseLabel = '${row['course_label'] ?? ''}'.trim();
      final gradeLabel = '${row['grade_label'] ?? ''}'.trim();
      if (!_matchesLevel(
        schoolLevel,
        courseLabel,
        gradeLabel,
        '${row['school_level'] ?? ''}'.trim(),
      )) {
        continue;
      }
      if (!_matchesDetailedCourse(
        detailedCourse,
        courseLabel,
        gradeLabel,
        '${row['course_key'] ?? ''}'.trim(),
      )) {
        continue;
      }
      readyDocIds.add(docId);
      documentNameMap[docId] = '${row['source_filename'] ?? ''}'.trim();
      documentMetaMap[docId] = _mapOrEmpty(row['meta']);
    }

    if (readyDocIds.isEmpty) {
      return const <LearningProblemQuestion>[];
    }

    final fetchedRows = <Map<String, dynamic>>[];
    for (final docChunk
        in _chunkStrings(readyDocIds.toList(growable: false), 250)) {
      var q = _client
          .from('pb_questions')
          .select(_pbQuestionListColumns.join(','))
          .eq('academy_id', academyId)
          .eq('is_published', true)
          .inFilter('source_type_code', dbSourceCodes)
          .inFilter('document_id', docChunk);
      q = _applyCurriculumCodeFilter(q, curriculumCodes);

      if (safeDocId.isEmpty && safeSchoolName.isNotEmpty) {
        q = q.eq('school_name', safeSchoolName);
      }
      final rows = await q.order('created_at', ascending: false).limit(limit);
      fetchedRows.addAll((rows as List<dynamic>).map(_mapOrEmpty));
    }

    // 가형·나형에 같이 실린 문항: 문항을 가진 구간이 목록에 없으면, 그 문항을 가리키는 자리를
    // 이 시험지 번호로 목록에 넣는다(읽지 못하면 넣지 않는다).
    if (dbSourceCodes.contains('mock_past')) {
      fetchedRows.addAll(await _loadMockSlotRows(
        academyId: academyId,
        documentIds: readyDocIds,
        listedQuestionIds: <String>{
          for (final row in fetchedRows) '${row['id'] ?? ''}'.trim(),
        },
      ));
    }

    if (fetchedRows.isEmpty) return const <LearningProblemQuestion>[];

    fetchedRows.sort((a, b) {
      final left = _dateTimeOrNull(a['created_at']);
      final right = _dateTimeOrNull(b['created_at']);
      if (left == null && right == null) return 0;
      if (left == null) return 1;
      if (right == null) return -1;
      return right.compareTo(left);
    });

    final deduped = <String, Map<String, dynamic>>{};
    for (final row in fetchedRows) {
      final id = '${row['id'] ?? ''}'.trim();
      if (id.isEmpty || deduped.containsKey(id)) continue;
      deduped[id] = row;
    }

    final list = deduped.values.where((row) {
      final documentId = '${row['document_id'] ?? ''}'.trim();
      if (!readyDocIds.contains(documentId)) return false;
      final courseLabel = '${row['course_label'] ?? ''}'.trim();
      final gradeLabel = '${row['grade_label'] ?? ''}'.trim();
      if (!_matchesLevel(
        schoolLevel,
        courseLabel,
        gradeLabel,
        '${row['school_level'] ?? ''}'.trim(),
      )) {
        return false;
      }
      if (!_matchesDetailedCourse(
        detailedCourse,
        courseLabel,
        gradeLabel,
        '${row['course_key'] ?? ''}'.trim(),
      )) {
        return false;
      }
      return true;
    }).toList(growable: false);

    if (list.isEmpty) return const <LearningProblemQuestion>[];

    final limited = list.length > limit ? list.take(limit).toList() : list;
    final enriched = await _attachTextbookCropMeta(
      academyId: academyId,
      questionRows: limited,
      documentMetaById: documentMetaMap,
    );
    final questions = enriched
        .map(
          (row) => LearningProblemQuestion.fromMap(
            row,
            documentSourceName:
                documentNameMap['${row['document_id'] ?? ''}'.trim()] ?? '',
          ),
        )
        .toList(growable: false);
    return _attachReviewScores(academyId: academyId, questions: questions);
  }

  /// 확정한 문항 메타(pb_question_meta)의 사고·연산 점수를 문항 id에 붙인다.
  /// 검수 기록(textbook_problem_analyses)의 점수는 확정 전 값일 수 있어 읽지 않는다.
  /// 메타가 없거나 조회가 실패하면 점수를 비운 채 문항 목록은 그대로 둔다.
  Future<List<LearningProblemQuestion>> _attachReviewScores({
    required String academyId,
    required List<LearningProblemQuestion> questions,
  }) async {
    final safeAcademyId = academyId.trim();
    if (safeAcademyId.isEmpty || questions.isEmpty) return questions;
    final questionIds = questions
        .map((question) => question.id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (questionIds.isEmpty) return questions;

    final scoresByQuestionId =
        <String, ({double thinking, double arithmetic})>{};
    try {
      for (final chunk in _chunkStrings(questionIds, 200)) {
        final rows = await _client
            .from('pb_question_meta')
            .select('question_id,thinking_score,arithmetic_score')
            .eq('academy_id', safeAcademyId)
            .inFilter('question_id', chunk);
        for (final raw in _listOrEmpty(rows)) {
          final row = _mapOrEmpty(raw);
          final questionId = '${row['question_id'] ?? ''}'.trim();
          if (questionId.isEmpty) continue;
          scoresByQuestionId[questionId] = (
            thinking: _doubleOrZero(row['thinking_score']),
            arithmetic: _doubleOrZero(row['arithmetic_score']),
          );
        }
      }
    } catch (_) {
      return questions;
    }
    if (scoresByQuestionId.isEmpty) return questions;

    return questions
        .map((question) {
          final scores = scoresByQuestionId[question.id.trim()];
          if (scores == null) return question;
          return question.copyWith(
            reviewThinkingScore: scores.thinking,
            reviewArithmeticScore: scores.arithmetic,
          );
        })
        .toList(growable: false);
  }

  Future<List<Map<String, dynamic>>> _attachTextbookCropMeta({
    required String academyId,
    required List<Map<String, dynamic>> questionRows,
    required Map<String, Map<String, dynamic>> documentMetaById,
  }) async {
    if (questionRows.isEmpty || documentMetaById.isEmpty) {
      return questionRows;
    }
    final docIds = questionRows
        .map((row) => '${row['document_id'] ?? ''}'.trim())
        .where((id) => id.isNotEmpty)
        .toSet();
    final labelByDocAndNumber = <String, String>{};
    String problemKey(dynamic value) {
      if (value == null) return '';
      final raw = '$value'.trim();
      final numericMatch = RegExp(r'\d+').firstMatch(raw);
      final numeric = int.tryParse(numericMatch?.group(0) ?? '');
      if (numeric != null && numeric > 0) return '$numeric';
      return raw.replaceAll(RegExp(r'\s+'), '');
    }

    for (final docId in docIds) {
      final meta = documentMetaById[docId] ?? const <String, dynamic>{};
      final scope =
          _mapOrEmpty(meta['textbook_scope'] ?? meta['textbookScope']);
      if (scope.isEmpty) continue;
      final bookId = '${scope['book_id'] ?? scope['bookId'] ?? ''}'.trim();
      final gradeLabel =
          '${scope['grade_label'] ?? scope['gradeLabel'] ?? ''}'.trim();
      final subKey = '${scope['sub_key'] ?? scope['subKey'] ?? ''}'.trim();
      final bigOrder = _intOrNull(scope['big_order'] ?? scope['bigOrder']);
      final midOrder = _intOrNull(scope['mid_order'] ?? scope['midOrder']);
      if (bookId.isEmpty ||
          gradeLabel.isEmpty ||
          subKey.isEmpty ||
          bigOrder == null ||
          midOrder == null) {
        continue;
      }
      try {
        final rows = await _client
            .from('textbook_problem_crops')
            .select(
              'id,problem_number,raw_page,display_page,label,content_group_kind,content_group_label,content_group_title,content_group_order',
            )
            .eq('academy_id', academyId)
            .eq('book_id', bookId)
            .eq('grade_label', gradeLabel)
            .eq('big_order', bigOrder)
            .eq('mid_order', midOrder)
            .eq('sub_key', subKey)
            .eq('is_set_header', false);
        for (final raw in _listOrEmpty(rows)) {
          final crop = _mapOrEmpty(raw);
          final problemNumber = problemKey(crop['problem_number']);
          if (problemNumber.isEmpty) continue;
          final cropId = '${crop['id'] ?? ''}'.trim();
          final label = '${crop['label'] ?? ''}'.trim();
          final contentGroup = <String, dynamic>{
            'kind': '${crop['content_group_kind'] ?? ''}'.trim(),
            'label': '${crop['content_group_label'] ?? ''}'.trim(),
            'title': '${crop['content_group_title'] ?? ''}'.trim(),
            'order': _intOrNull(crop['content_group_order']),
          };
          final rawPage = _intOrNull(crop['raw_page']);
          final displayPage = _intOrNull(crop['display_page']);
          if (label.isEmpty &&
              (contentGroup['kind'] as String).isEmpty &&
              rawPage == null &&
              displayPage == null) {
            continue;
          }
          labelByDocAndNumber['$docId|$problemNumber'] = jsonEncode(
            <String, dynamic>{
              'label': label,
              'crop_id': cropId,
              'book_id': bookId,
              'grade_label': gradeLabel,
              'raw_page': rawPage,
              'display_page': displayPage,
              'content_group': contentGroup,
            },
          );
        }
      } catch (_) {
        // 난이도 표시는 보조 정보이므로 조회 실패가 문항 목록 로드를 막지 않는다.
      }
    }

    if (labelByDocAndNumber.isEmpty) return questionRows;
    return questionRows.map((row) {
      final docId = '${row['document_id'] ?? ''}'.trim();
      final questionNumber = problemKey(row['question_number']);
      final encoded = labelByDocAndNumber['$docId|$questionNumber'];
      if (encoded == null || encoded.isEmpty) return row;
      final cropInfo = _mapOrEmpty(jsonDecode(encoded));
      final label = '${cropInfo['label'] ?? ''}'.trim();
      final contentGroup = _mapOrEmpty(cropInfo['content_group']);
      final cropPage = <String, dynamic>{
        ..._mapOrEmpty(_mapOrEmpty(row['meta'])['textbook_crop_page']),
        if ('${cropInfo['crop_id'] ?? ''}'.trim().isNotEmpty)
          'crop_id': '${cropInfo['crop_id'] ?? ''}'.trim(),
        if ('${cropInfo['book_id'] ?? ''}'.trim().isNotEmpty)
          'book_id': '${cropInfo['book_id'] ?? ''}'.trim(),
        if ('${cropInfo['grade_label'] ?? ''}'.trim().isNotEmpty)
          'grade_label': '${cropInfo['grade_label'] ?? ''}'.trim(),
        if (_intOrNull(cropInfo['raw_page']) != null)
          'raw_page': _intOrNull(cropInfo['raw_page']),
        if (_intOrNull(cropInfo['display_page']) != null)
          'display_page': _intOrNull(cropInfo['display_page']),
        if (label.isNotEmpty) ...<String, dynamic>{
          'label': label,
          'difficulty_label': label,
        },
        if ('${contentGroup['kind'] ?? ''}'.trim().isNotEmpty)
          'content_group': contentGroup,
        'source': 'textbook_problem_crops',
      };
      final meta = _mapOrEmpty(row['meta']);
      return <String, dynamic>{
        ...row,
        'meta': <String, dynamic>{
          ...meta,
          if (label.isNotEmpty) 'textbook_difficulty_label': label,
          if ('${contentGroup['kind'] ?? ''}'.trim().isNotEmpty)
            'textbook_content_group': contentGroup,
          'textbook_scope': <String, dynamic>{
            ..._mapOrEmpty(meta['textbook_scope'] ?? meta['textbookScope']),
            if ('${cropInfo['book_id'] ?? ''}'.trim().isNotEmpty)
              'book_id': '${cropInfo['book_id'] ?? ''}'.trim(),
            if ('${cropInfo['grade_label'] ?? ''}'.trim().isNotEmpty)
              'grade_label': '${cropInfo['grade_label'] ?? ''}'.trim(),
          },
          'textbook_crop_page': cropPage,
        },
      };
    }).toList(growable: false);
  }

  Future<List<LearningProblemQuestion>> loadQuestionsByQuestionUids({
    required String academyId,
    required Iterable<String> questionUids,
  }) async {
    final safeAcademyId = academyId.trim();
    final requestedUids = questionUids
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    if (safeAcademyId.isEmpty || requestedUids.isEmpty) {
      return const <LearningProblemQuestion>[];
    }
    final uniqueRequested = <String>[];
    final seenRequested = <String>{};
    for (final uid in requestedUids) {
      if (!seenRequested.add(uid)) continue;
      uniqueRequested.add(uid);
    }

    const selectFields = 'id,question_uid,document_id,question_number,'
        'question_type,stem,choices,objective_choices,allow_objective,'
        'allow_subjective,objective_answer_key,subjective_answer,reviewer_notes,'
        'equations,source_page,source_order,curriculum_code,source_type_code,'
        'school_level,grade_key,course_key,course_label,grade_label,exam_year,semester_label,exam_term_label,'
        'school_name,publisher_name,material_name,confidence,figure_refs,meta,'
        'created_at';
    final byUid = <String, Map<String, dynamic>>{};
    final byId = <String, Map<String, dynamic>>{};
    final docIds = <String>{};

    Future<void> collectByField({
      required String field,
      required List<String> values,
    }) async {
      for (final chunk in _chunkStrings(values, 250)) {
        dynamic rows;
        try {
          rows = await _client
              .from('pb_questions')
              .select(selectFields)
              .eq('academy_id', safeAcademyId)
              .eq('is_published', true)
              .inFilter(field, chunk);
        } catch (_) {
          continue;
        }
        for (final raw in _listOrEmpty(rows)) {
          final row = _mapOrEmpty(raw);
          if (row.isEmpty) continue;
          final uid = '${row['question_uid'] ?? ''}'.trim();
          final id = '${row['id'] ?? ''}'.trim();
          if (uid.isNotEmpty) {
            byUid.putIfAbsent(uid, () => row);
          }
          if (id.isNotEmpty) {
            byId.putIfAbsent(id, () => row);
          }
          final docId = '${row['document_id'] ?? ''}'.trim();
          if (docId.isNotEmpty) {
            docIds.add(docId);
          }
        }
      }
    }

    await collectByField(field: 'question_uid', values: uniqueRequested);
    final unresolved = uniqueRequested
        .where((uid) => !byUid.containsKey(uid) && !byId.containsKey(uid))
        .toList(growable: false);
    if (unresolved.isNotEmpty) {
      await collectByField(field: 'id', values: unresolved);
    }

    final docNameById = <String, String>{};
    final docMetaById = <String, Map<String, dynamic>>{};
    if (docIds.isNotEmpty) {
      for (final chunk in _chunkStrings(docIds.toList(growable: false), 250)) {
        try {
          final rows = await _client
              .from('pb_documents')
              .select('id,source_filename,meta')
              .eq('academy_id', safeAcademyId)
              .inFilter('id', chunk);
          for (final raw in _listOrEmpty(rows)) {
            final row = _mapOrEmpty(raw);
            final id = '${row['id'] ?? ''}'.trim();
            if (id.isEmpty) continue;
            docNameById[id] = '${row['source_filename'] ?? ''}'.trim();
            docMetaById[id] = _mapOrEmpty(row['meta']);
          }
        } catch (_) {
          continue;
        }
      }
    }

    final enrichedRows = await _attachTextbookCropMeta(
      academyId: safeAcademyId,
      questionRows: <Map<String, dynamic>>[
        ...byUid.values,
        ...byId.values,
      ],
      documentMetaById: docMetaById,
    );
    for (final row in enrichedRows) {
      final uid = '${row['question_uid'] ?? ''}'.trim();
      final id = '${row['id'] ?? ''}'.trim();
      if (uid.isNotEmpty) byUid[uid] = row;
      if (id.isNotEmpty) byId[id] = row;
    }

    final out = <LearningProblemQuestion>[];
    for (final uid in uniqueRequested) {
      final row = byUid[uid] ?? byId[uid];
      if (row == null) continue;
      final docId = '${row['document_id'] ?? ''}'.trim();
      out.add(
        LearningProblemQuestion.fromMap(
          row,
          documentSourceName: docNameById[docId] ?? '',
        ),
      );
    }
    return _attachReviewScores(academyId: safeAcademyId, questions: out);
  }

  Future<List<Map<String, dynamic>>> loadQuestionLinkRowsForDocuments({
    required String academyId,
    required Iterable<String> documentIds,
  }) async {
    final safeAcademyId = academyId.trim();
    final safeDocumentIds = documentIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (safeAcademyId.isEmpty || safeDocumentIds.isEmpty) {
      return const <Map<String, dynamic>>[];
    }

    final out = <Map<String, dynamic>>[];
    for (final chunk in _chunkStrings(safeDocumentIds, 250)) {
      final rows = await _client
          .from('pb_questions')
          .select(
            'id,question_uid,document_id,question_number,source_page,source_order,meta',
          )
          .eq('academy_id', safeAcademyId)
          .eq('is_published', true)
          .inFilter('document_id', chunk)
          .order('source_order');
      for (final raw in _listOrEmpty(rows)) {
        final row = _mapOrEmpty(raw);
        if (row.isNotEmpty) out.add(row);
      }
    }
    final docMetaById = <String, Map<String, dynamic>>{};
    for (final chunk in _chunkStrings(safeDocumentIds, 250)) {
      try {
        final rows = await _client
            .from('pb_documents')
            .select('id,meta')
            .eq('academy_id', safeAcademyId)
            .inFilter('id', chunk);
        for (final raw in _listOrEmpty(rows)) {
          final row = _mapOrEmpty(raw);
          final id = '${row['id'] ?? ''}'.trim();
          if (id.isNotEmpty) docMetaById[id] = _mapOrEmpty(row['meta']);
        }
      } catch (_) {}
    }
    return _attachTextbookCropMeta(
      academyId: safeAcademyId,
      questionRows: out,
      documentMetaById: docMetaById,
    );
  }

  Future<List<Map<String, dynamic>>> loadTextbookQuestionLinkRows({
    required String academyId,
    required String bookId,
    required String gradeLabel,
  }) async {
    final safeAcademyId = academyId.trim();
    final safeBookId = bookId.trim();
    final safeGradeLabel = gradeLabel.trim();
    if (safeAcademyId.isEmpty || safeBookId.isEmpty) {
      return const <Map<String, dynamic>>[];
    }
    final sourceCodes = pbSourceTypeCodesForLearningUi('private_material');
    final rows = await _client
        .from('pb_documents')
        .select('id,grade_label,meta,pb_questions!inner()')
        .eq('academy_id', safeAcademyId)
        .eq('pb_questions.is_published', true)
        .inFilter('source_type_code', sourceCodes);
    final documentIds = <String>[];
    for (final raw in _listOrEmpty(rows)) {
      final row = _mapOrEmpty(raw);
      final id = '${row['id'] ?? ''}'.trim();
      final meta = _mapOrEmpty(row['meta']);
      final scope =
          _mapOrEmpty(meta['textbook_scope'] ?? meta['textbookScope']);
      final rowBookId =
          '${scope['book_id'] ?? scope['bookId'] ?? meta['book_id'] ?? meta['bookId'] ?? ''}'
              .trim();
      final rowGradeLabel =
          '${scope['grade_label'] ?? scope['gradeLabel'] ?? row['grade_label'] ?? ''}'
              .trim();
      if (id.isEmpty || rowBookId != safeBookId) continue;
      if (safeGradeLabel.isNotEmpty &&
          rowGradeLabel.isNotEmpty &&
          rowGradeLabel != safeGradeLabel) {
        continue;
      }
      documentIds.add(id);
    }
    if (documentIds.isEmpty) return const <Map<String, dynamic>>[];
    return loadQuestionLinkRowsForDocuments(
      academyId: safeAcademyId,
      documentIds: documentIds,
    );
  }

  Future<Map<String, int>> loadQuestionOrders({
    required String academyId,
    required String scopeKey,
    required List<String> questionIds,
  }) async {
    final safeScope = scopeKey.trim();
    final safeIds = questionIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (safeScope.isEmpty || safeIds.isEmpty) {
      return const <String, int>{};
    }
    final rows = await _client
        .from('learning_problem_bank_question_orders')
        .select('question_id,order_index')
        .eq('academy_id', academyId)
        .eq('scope_key', safeScope)
        .inFilter('question_id', safeIds);
    final out = <String, int>{};
    for (final item in (rows as List<dynamic>)) {
      final row = _mapOrEmpty(item);
      final questionId = '${row['question_id'] ?? ''}'.trim();
      if (questionId.isEmpty) continue;
      final order = _intOrZero(row['order_index']);
      out[questionId] = order < 0 ? 0 : order;
    }
    return out;
  }

  Future<void> saveQuestionOrders({
    required String academyId,
    required String scopeKey,
    required List<String> orderedQuestionIds,
  }) async {
    final safeScope = scopeKey.trim();
    final safeIds = orderedQuestionIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    if (safeScope.isEmpty || safeIds.isEmpty) return;
    final rows = safeIds
        .asMap()
        .entries
        .map((entry) => <String, dynamic>{
              'academy_id': academyId,
              'scope_key': safeScope,
              'question_id': entry.value,
              'order_index': entry.key,
            })
        .toList(growable: false);
    await _client
        .from('learning_problem_bank_question_orders')
        .upsert(rows, onConflict: 'academy_id,scope_key,question_id');
  }

  Future<LearningProblemSavedSettingsDocumentResult>
      saveExportSettingsAsDocument({
    required String academyId,
    required String sourceDocumentId,
    required List<String> selectedQuestionUidsOrdered,
    required Map<String, String> questionModeByQuestionUid,
    required Map<String, dynamic> renderConfig,
    required String templateProfile,
    required String paperSize,
    required bool includeAnswerSheet,
    required bool includeExplanation,
    String displayName = '',
    String presetId = '',
    String presetKind = 'settings',
  }) async {
    if (!hasGateway) {
      throw Exception('세팅 저장은 게이트웨이 연결이 필요합니다.');
    }
    final selectedUids = selectedQuestionUidsOrdered
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    if (selectedUids.isEmpty) {
      throw Exception('저장할 문항이 비어 있습니다.');
    }
    final modeMap = <String, String>{};
    for (final uid in selectedUids) {
      final mode = (questionModeByQuestionUid[uid] ?? '').trim();
      if (mode.isEmpty) continue;
      modeMap[uid] = mode;
    }
    final safePresetId = presetId.trim();
    final safePresetKind = normalizePresetKind(presetKind);
    final payload = await _gatewayPost(
      '/pb/documents/save-settings',
      body: <String, dynamic>{
        'academyId': academyId,
        'sourceDocumentId': sourceDocumentId,
        'createdBy': _client.auth.currentUser?.id,
        'selectedQuestionUidsOrdered': selectedUids,
        'questionModeByQuestionUid': modeMap,
        'renderConfig': renderConfig,
        'templateProfile': templateProfile.trim(),
        'paperSize': paperSize.trim(),
        'includeAnswerSheet': includeAnswerSheet,
        'includeExplanation': includeExplanation,
        'displayName': displayName.trim(),
        'presetKind': safePresetKind,
        if (safePresetId.isNotEmpty) 'presetId': safePresetId,
      },
    );
    final result =
        LearningProblemSavedSettingsDocumentResult.fromGatewayResponse(
      payload,
    );
    if (safePresetKind == 'assignment') {
      generatedAssignmentChanged.add(null);
    }
    return result;
  }

  Future<List<LearningProblemDocumentExportPreset>> listExportPresets({
    required String academyId,
    int limit = 120,
    int offset = 0,
    String presetKind = 'settings',
  }) async {
    final safeLimit = limit.clamp(1, 500).toInt();
    final safeOffset = offset < 0 ? 0 : offset;
    final safePresetKind = normalizePresetKind(presetKind);
    if (hasGateway) {
      try {
        final json = await _gatewayGet(
          '/pb/export-presets',
          query: <String, String>{
            'academyId': academyId,
            'limit': '$safeLimit',
            'offset': '$safeOffset',
            'presetKind': safePresetKind,
          },
        );
        return _listOrEmpty(json['presets'])
            .map((e) =>
                LearningProblemDocumentExportPreset.fromMap(_mapOrEmpty(e)))
            .where((e) => e.id.isNotEmpty)
            .toList(growable: false);
      } on http.ClientException {
        // 연산 과제는 로컬 게이트웨이 없이도 학원 계정으로 저장하고 조회한다.
        if (safePresetKind != 'assignment') rethrow;
      }
    }

    dynamic rows;
    try {
      rows = await _client
          .from('pb_export_presets')
          .select('*')
          .eq('academy_id', academyId)
          .eq('preset_kind', safePresetKind)
          .order(
            'assignment_library_order',
            ascending: true,
            nullsFirst: false,
          )
          .order('created_at', ascending: false)
          .range(safeOffset, safeOffset + safeLimit - 1);
    } catch (_) {
      rows = await _client
          .from('pb_export_presets')
          .select('*')
          .eq('academy_id', academyId)
          .eq('preset_kind', safePresetKind)
          .order('created_at', ascending: false)
          .range(safeOffset, safeOffset + safeLimit - 1);
    }
    final rawMaps = (rows as List<dynamic>)
        .map(_mapOrEmpty)
        .where((row) => row.isNotEmpty)
        .toList(growable: false);
    if (rawMaps.isEmpty) return const <LearningProblemDocumentExportPreset>[];

    final docIds = <String>{};
    for (final row in rawMaps) {
      final sourceId = '${row['source_document_id'] ?? ''}'.trim();
      final sourceIds = _listOrEmpty(row['source_document_ids'])
          .map((e) => '$e'.trim())
          .where((e) => e.isNotEmpty);
      final documentId = '${row['document_id'] ?? ''}'.trim();
      if (sourceId.isNotEmpty) docIds.add(sourceId);
      docIds.addAll(sourceIds);
      if (documentId.isNotEmpty) docIds.add(documentId);
    }
    final docNameById = <String, String>{};
    for (final chunk in _chunkStrings(docIds.toList(growable: false), 250)) {
      final docRows = await _client
          .from('pb_documents')
          .select('id,source_filename')
          .eq('academy_id', academyId)
          .inFilter('id', chunk);
      for (final item in (docRows as List<dynamic>)) {
        final row = _mapOrEmpty(item);
        final id = '${row['id'] ?? ''}'.trim();
        if (id.isEmpty) continue;
        docNameById[id] = '${row['source_filename'] ?? ''}'.trim();
      }
    }

    final enriched = rawMaps.map((row) {
      final sourceId = '${row['source_document_id'] ?? ''}'.trim();
      final documentId = '${row['document_id'] ?? ''}'.trim();
      final selectedUids = _listOrEmpty(
        _listOrEmpty(row['selected_question_uids']).isNotEmpty
            ? row['selected_question_uids']
            : row['selected_question_ids'],
      );
      final fallbackDisplay = '${row['display_name'] ?? ''}'.trim().isNotEmpty
          ? '${row['display_name'] ?? ''}'.trim()
          : (docNameById[documentId] ?? '');
      return <String, dynamic>{
        ...row,
        'display_name': fallbackDisplay,
        'source_document_name': docNameById[sourceId] ?? '',
        'document_name': docNameById[documentId] ?? '',
        'selected_question_count': selectedUids.length,
      };
    }).toList(growable: false);

    return enriched
        .map(LearningProblemDocumentExportPreset.fromMap)
        .where((e) => e.id.isNotEmpty)
        .toList(growable: false);
  }

  Future<LearningProblemSavedSettingsDocumentResult>
      createGeneratedAssignmentPreset({
    required String academyId,
    required String sourceDocumentId,
    required List<String> selectedQuestionUidsOrdered,
    required Map<String, String> questionModeByQuestionUid,
    required Map<String, dynamic> renderConfig,
    required String templateProfile,
    required String paperSize,
    required bool includeAnswerSheet,
    required bool includeExplanation,
    required String displayName,
  }) async {
    final assignmentRenderConfig =
        _withConsistentAssignmentSubjectTitle(<String, dynamic>{
      ...renderConfig,
      'presetKind': 'assignment',
      'assignmentLibraryKind': 'generated_assignment',
    });
    final result = await saveExportSettingsAsDocument(
      academyId: academyId,
      sourceDocumentId: sourceDocumentId,
      selectedQuestionUidsOrdered: selectedQuestionUidsOrdered,
      questionModeByQuestionUid: questionModeByQuestionUid,
      renderConfig: assignmentRenderConfig,
      templateProfile: templateProfile,
      paperSize: paperSize,
      includeAnswerSheet: includeAnswerSheet,
      includeExplanation: includeExplanation,
      displayName: displayName,
      presetKind: 'assignment',
    );
    final presetId = result.preset?.id.trim() ?? '';
    if (presetId.isNotEmpty) {
      await overwriteExportPresetRenderConfig(
        academyId: academyId,
        presetId: presetId,
        renderConfig: assignmentRenderConfig,
      );
    }
    return result;
  }

  Future<List<LearningProblemDocumentExportPreset>>
      listGeneratedAssignmentPresets({
    required String academyId,
    int limit = 500,
    int offset = 0,
  }) {
    return listExportPresets(
      academyId: academyId,
      limit: limit,
      offset: offset,
      presetKind: 'assignment',
    );
  }

  Future<void> saveGeneratedAssignmentPresetOrder({
    required String academyId,
    required List<String> orderedPresetIds,
  }) async {
    final safeAcademyId = academyId.trim();
    final safeIds = orderedPresetIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    if (safeAcademyId.isEmpty || safeIds.isEmpty) return;
    if (hasGateway) {
      await _gatewayPost(
        '/pb/export-presets/order',
        body: <String, dynamic>{
          'academyId': safeAcademyId,
          'presetKind': 'assignment',
          'orderedPresetIds': safeIds,
        },
      );
      return;
    }

    final orderById = <String, int>{
      for (final entry in safeIds.asMap().entries) entry.value: entry.key,
    };
    final rows = <Map<String, dynamic>>[];
    for (final chunk in _chunkStrings(safeIds, 250)) {
      final fetched = await _client
          .from('pb_export_presets')
          .select('id,render_config')
          .eq('academy_id', safeAcademyId)
          .eq('preset_kind', 'assignment')
          .inFilter('id', chunk);
      rows.addAll((fetched as List<dynamic>).map(_mapOrEmpty));
    }
    final now = DateTime.now().toIso8601String();
    for (final row in rows) {
      final id = '${row['id'] ?? ''}'.trim();
      final order = orderById[id];
      if (id.isEmpty || order == null) continue;
      final renderConfig = <String, dynamic>{
        ..._mapOrEmpty(row['render_config']),
        'assignmentLibraryOrder': order,
      };
      await _client
          .from('pb_export_presets')
          .update(<String, dynamic>{
            'assignment_library_order': order,
            'render_config': renderConfig,
            'updated_at': now,
          })
          .eq('academy_id', safeAcademyId)
          .eq('id', id);
    }
  }

  Future<LearningProblemDocumentExportPreset?> renameExportPreset({
    required String academyId,
    required String presetId,
    required String displayName,
  }) async {
    final safeDisplayName = displayName.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (safeDisplayName.isEmpty) {
      throw Exception('프리셋 이름을 입력해 주세요.');
    }
    if (hasGateway) {
      final json = await _gatewayPost(
        '/pb/export-presets/$presetId/rename',
        body: <String, dynamic>{
          'academyId': academyId,
          'displayName': safeDisplayName,
        },
      );
      final presetMap = _mapOrEmpty(json['preset']);
      if (presetMap.isEmpty) return null;
      return LearningProblemDocumentExportPreset.fromMap(presetMap);
    }

    final updated = await _client
        .from('pb_export_presets')
        .update(<String, dynamic>{
          'display_name': safeDisplayName,
          'updated_at': DateTime.now().toIso8601String(),
        })
        .eq('academy_id', academyId)
        .eq('id', presetId)
        .select('*')
        .maybeSingle();
    if (updated == null) return null;
    return LearningProblemDocumentExportPreset.fromMap(_mapOrEmpty(updated));
  }

  Future<LearningProblemDocumentExportPreset?> updateExportPresetNaesinLink({
    required String academyId,
    required String presetId,
    String? naesinLinkKey,
    String? naesinCellLabel,
    String? naesinCurriculumCode,
  }) async {
    final safePresetId = presetId.trim();
    if (safePresetId.isEmpty) {
      throw Exception('presetId가 비어 있습니다.');
    }
    final safeLinkKey = (naesinLinkKey ?? '').trim();
    dynamic existing;
    try {
      existing = await _client
          .from('pb_export_presets')
          .select('*')
          .eq('academy_id', academyId)
          .eq('id', safePresetId)
          .maybeSingle();
    } catch (_) {
      return null;
    }
    if (existing == null) return null;
    final current = _mapOrEmpty(existing);
    final currentRenderConfig = _mapOrEmpty(
      current['render_config'] is Map
          ? current['render_config']
          : current['renderConfig'],
    );
    final nextRenderConfig = <String, dynamic>{...currentRenderConfig};
    final safeCellLabel = (naesinCellLabel ?? '')
        .replaceAll('|', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (safeLinkKey.isEmpty) {
      nextRenderConfig.remove('naesinLinkKey');
      nextRenderConfig.remove('naesinCellLabel');
      nextRenderConfig.remove('naesinCurriculumCode');
      nextRenderConfig.remove('naesinOriginalModePolicyVersion');
    } else {
      nextRenderConfig['naesinLinkKey'] = safeLinkKey;
      nextRenderConfig['naesinOriginalModePolicyVersion'] = 1;
      final safeCurriculumCode = (naesinCurriculumCode ?? 'rev_2022').trim();
      nextRenderConfig['naesinCurriculumCode'] =
          safeCurriculumCode == 'rev_2015' ? 'rev_2015' : 'rev_2022';
      if (safeCellLabel.isEmpty) {
        nextRenderConfig.remove('naesinCellLabel');
      } else {
        nextRenderConfig['naesinCellLabel'] = safeCellLabel;
      }
    }
    dynamic updated;
    try {
      updated = await _client
          .from('pb_export_presets')
          .update(<String, dynamic>{
            'render_config': nextRenderConfig,
            'updated_at': DateTime.now().toIso8601String(),
          })
          .eq('academy_id', academyId)
          .eq('id', safePresetId)
          .select('*')
          .maybeSingle();
    } catch (_) {
      return null;
    }
    if (updated == null) return null;
    return LearningProblemDocumentExportPreset.fromMap(_mapOrEmpty(updated));
  }

  Future<LearningProblemDocumentExportPreset?> getExportPresetById({
    required String academyId,
    required String presetId,
  }) async {
    final safeAcademyId = academyId.trim();
    final safePresetId = presetId.trim();
    if (safeAcademyId.isEmpty || safePresetId.isEmpty) return null;

    if (hasGateway) {
      try {
        final json = await _gatewayGet(
          '/pb/export-presets/$safePresetId',
          query: <String, String>{'academyId': safeAcademyId},
        );
        final presetMap = _mapOrEmpty(json['preset']);
        if (presetMap.isNotEmpty) {
          return LearningProblemDocumentExportPreset.fromMap(presetMap);
        }
      } catch (_) {
        // fallback
      }
    }

    dynamic row;
    try {
      row = await _client
          .from('pb_export_presets')
          .select('*')
          .eq('academy_id', safeAcademyId)
          .eq('id', safePresetId)
          .maybeSingle();
    } catch (_) {
      return null;
    }
    if (row == null) return null;
    return LearningProblemDocumentExportPreset.fromMap(_mapOrEmpty(row));
  }

  Future<LearningProblemDocumentExportPreset?>
      overwriteExportPresetRenderConfig({
    required String academyId,
    required String presetId,
    required Map<String, dynamic> renderConfig,
  }) async {
    final safeAcademyId = academyId.trim();
    final safePresetId = presetId.trim();
    if (safeAcademyId.isEmpty || safePresetId.isEmpty) return null;
    final normalizedRenderConfig = renderConfig.map(
      (key, value) => MapEntry(key, value),
    );
    final existing = await _client
        .from('pb_export_presets')
        .select('render_config')
        .eq('academy_id', safeAcademyId)
        .eq('id', safePresetId)
        .maybeSingle();
    final existingRow = _mapOrEmpty(existing);
    final existingRenderConfig = _mapOrEmpty(
      existingRow['render_config'],
    );
    final existingNaesinLinkKey =
        '${existingRenderConfig['naesinLinkKey'] ?? ''}'.trim();
    final nextNaesinLinkKey =
        '${normalizedRenderConfig['naesinLinkKey'] ?? ''}'.trim();
    if (nextNaesinLinkKey.isEmpty && existingNaesinLinkKey.isNotEmpty) {
      normalizedRenderConfig['naesinLinkKey'] = existingNaesinLinkKey;
    }
    final updated = await _client
        .from('pb_export_presets')
        .update(<String, dynamic>{
          'render_config': normalizedRenderConfig,
          'updated_at': DateTime.now().toIso8601String(),
        })
        .eq('academy_id', safeAcademyId)
        .eq('id', safePresetId)
        .select('*')
        .maybeSingle();
    if (updated == null) return null;
    return LearningProblemDocumentExportPreset.fromMap(_mapOrEmpty(updated));
  }

  Future<void> deleteExportPreset({
    required String academyId,
    required String presetId,
  }) async {
    final safeAcademyId = academyId.trim();
    final safePresetId = presetId.trim();
    if (safeAcademyId.isEmpty || safePresetId.isEmpty) return;
    if (hasGateway) {
      try {
        await _gatewayPost(
          '/pb/export-presets/$safePresetId/delete',
          body: <String, dynamic>{'academyId': safeAcademyId},
        );
        return;
      } catch (_) {
        // gateway 장애/네트워크 실패 시 DB 직접 삭제로 폴백
      }
    }
    await _client
        .from('pb_export_presets')
        .delete()
        .eq('academy_id', safeAcademyId)
        .eq('id', safePresetId);
  }

  Future<LearningProblemDocumentExportPreset?> getDocumentExportPreset({
    required String academyId,
    required String documentId,
  }) async {
    if (hasGateway) {
      try {
        final json = await _gatewayGet(
          '/pb/documents/$documentId/export-preset',
          query: <String, String>{'academyId': academyId},
        );
        final presetMap = _mapOrEmpty(json['preset']);
        if (presetMap.isEmpty) return null;
        return LearningProblemDocumentExportPreset.fromMap(presetMap);
      } catch (_) {
        // fallback
      }
    }
    dynamic row;
    try {
      row = await _client
          .from('pb_export_presets')
          .select('*')
          .eq('academy_id', academyId)
          .eq('preset_kind', 'settings')
          .or(
            'source_document_id.eq.$documentId,source_document_ids.cs.{$documentId}',
          )
          .order('created_at', ascending: false)
          .limit(1)
          .maybeSingle();
    } catch (_) {
      return null;
    }
    if (row == null) return null;
    return LearningProblemDocumentExportPreset.fromMap(
      _mapOrEmpty(row),
    );
  }

  Future<List<LearningProblemLiveRelease>> listLiveReleases({
    required String academyId,
    int limit = 120,
    int offset = 0,
  }) async {
    final safeLimit = limit.clamp(1, 500).toInt();
    final safeOffset = offset < 0 ? 0 : offset;
    dynamic rows;
    try {
      rows = await _client
          .from('pb_live_releases')
          .select('*')
          .eq('academy_id', academyId)
          .order('updated_at', ascending: false)
          .range(safeOffset, safeOffset + safeLimit - 1);
    } catch (e) {
      if (_isMissingLiveReleaseRelationError(e)) {
        return const <LearningProblemLiveRelease>[];
      }
      rethrow;
    }
    return _listOrEmpty(rows)
        .map((e) => LearningProblemLiveRelease.fromMap(_mapOrEmpty(e)))
        .where((e) => e.id.isNotEmpty)
        .toList(growable: false);
  }

  Future<LearningProblemLiveRelease?> getLiveReleaseById({
    required String academyId,
    required String liveReleaseId,
  }) async {
    final safeId = liveReleaseId.trim();
    if (safeId.isEmpty) return null;
    dynamic row;
    try {
      row = await _client
          .from('pb_live_releases')
          .select('*')
          .eq('academy_id', academyId)
          .eq('id', safeId)
          .maybeSingle();
    } catch (e) {
      if (_isMissingLiveReleaseRelationError(e)) {
        return null;
      }
      rethrow;
    }
    if (row == null) return null;
    return LearningProblemLiveRelease.fromMap(_mapOrEmpty(row));
  }

  Future<LearningProblemLiveRelease?> getLatestLiveReleaseForPreset({
    required String academyId,
    required String presetId,
  }) async {
    final safePresetId = presetId.trim();
    if (safePresetId.isEmpty) return null;
    dynamic row;
    try {
      row = await _client
          .from('pb_live_releases')
          .select('*')
          .eq('academy_id', academyId)
          .eq('preset_id', safePresetId)
          .order('updated_at', ascending: false)
          .limit(1)
          .maybeSingle();
    } catch (e) {
      if (_isMissingLiveReleaseRelationError(e)) {
        return null;
      }
      rethrow;
    }
    if (row == null) return null;
    return LearningProblemLiveRelease.fromMap(_mapOrEmpty(row));
  }

  Future<Map<String, LearningProblemLiveRelease>>
      getLatestLiveReleaseMapForPresets({
    required String academyId,
    required Iterable<String> presetIds,
  }) async {
    final safePresetIds = presetIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (academyId.trim().isEmpty || safePresetIds.isEmpty) {
      return const <String, LearningProblemLiveRelease>{};
    }
    final out = <String, LearningProblemLiveRelease>{};
    const chunkSize = 120;
    for (var offset = 0; offset < safePresetIds.length; offset += chunkSize) {
      final end = (offset + chunkSize < safePresetIds.length)
          ? offset + chunkSize
          : safePresetIds.length;
      final chunk = safePresetIds.sublist(offset, end);
      dynamic rows;
      try {
        rows = await _client
            .from('pb_live_releases')
            .select('*')
            .eq('academy_id', academyId)
            .inFilter('preset_id', chunk)
            .order('updated_at', ascending: false);
      } catch (e) {
        if (_isMissingLiveReleaseRelationError(e)) {
          return const <String, LearningProblemLiveRelease>{};
        }
        rethrow;
      }
      for (final raw in _listOrEmpty(rows)) {
        final release = LearningProblemLiveRelease.fromMap(_mapOrEmpty(raw));
        final key = release.presetId.trim();
        if (key.isEmpty || out.containsKey(key)) continue;
        out[key] = release;
      }
    }
    return out;
  }

  Future<LearningProblemLiveRelease?> upsertLiveReleaseForPreset({
    required String academyId,
    required String presetId,
    List<String> sourceDocumentIds = const <String>[],
    String templateProfile = 'csat',
    String paperSize = 'A4',
    String activeExportJobId = '',
    String note = '',
    Map<String, dynamic>? policy,
  }) async {
    final safePresetId = presetId.trim();
    if (safePresetId.isEmpty) {
      throw Exception('presetId가 비어 있습니다.');
    }
    final safeSourceDocumentIds = sourceDocumentIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList(growable: false);
    final safePolicy = policy == null || policy.isEmpty
        ? <String, dynamic>{
            'applyStatuses': const <String>['assigned', 'in_progress'],
          }
        : Map<String, dynamic>.from(policy);
    final userId = _client.auth.currentUser?.id;
    final basePayload = <String, dynamic>{
      'academy_id': academyId,
      'preset_id': safePresetId,
      'source_document_ids': safeSourceDocumentIds,
      'template_profile':
          templateProfile.trim().isEmpty ? 'csat' : templateProfile.trim(),
      'paper_size': paperSize.trim().isEmpty ? 'A4' : paperSize.trim(),
      'active_export_job_id':
          activeExportJobId.trim().isEmpty ? null : activeExportJobId.trim(),
      'policy': safePolicy,
      'note': note.trim().isEmpty ? null : note.trim(),
      'updated_by': userId,
    };
    final existing = await getLatestLiveReleaseForPreset(
      academyId: academyId,
      presetId: safePresetId,
    );
    dynamic row;
    try {
      if (existing != null && existing.id.isNotEmpty) {
        row = await _client
            .from('pb_live_releases')
            .update(basePayload)
            .eq('academy_id', academyId)
            .eq('id', existing.id)
            .select('*')
            .maybeSingle();
      } else {
        row = await _client
            .from('pb_live_releases')
            .insert(<String, dynamic>{
              ...basePayload,
              'created_by': userId,
            })
            .select('*')
            .maybeSingle();
      }
    } catch (e) {
      if (_isMissingLiveReleaseRelationError(e)) {
        return null;
      }
      rethrow;
    }
    if (row == null) return null;
    return LearningProblemLiveRelease.fromMap(_mapOrEmpty(row));
  }

  Future<LearningProblemExportJob> createExportJob({
    required String academyId,
    required String documentId,
    required String templateProfile,
    required String paperSize,
    required bool includeAnswerSheet,
    required bool includeExplanation,
    required List<String> selectedQuestionUids,
    String renderHash = '',
    bool previewOnly = false,
    Map<String, dynamic> options = const <String, dynamic>{},
  }) async {
    final safeRenderHash = renderHash.trim();
    final selectedUids = selectedQuestionUids
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    final payloadOptions = <String, dynamic>{
      ...options,
      // 워커가 uid 순서 fallback을 id 배열로 잘못 해석하지 않도록
      // 선택 uid 배열을 명시적으로 전달한다.
      'selectedQuestionUids': selectedUids,
      'selectedQuestionIds': selectedUids,
      if (!(options.containsKey('selectedQuestionUidsOrdered')))
        'selectedQuestionUidsOrdered': selectedUids,
      if (!(options.containsKey('selectedQuestionIdsOrdered')))
        'selectedQuestionIdsOrdered': selectedUids,
    };
    if (hasGateway) {
      try {
        final json = await _gatewayPost(
          '/pb/jobs/export',
          body: {
            'academyId': academyId,
            'documentId': documentId,
            'requestedBy': _client.auth.currentUser?.id,
            'templateProfile': templateProfile,
            'paperSize': paperSize,
            'includeAnswerSheet': includeAnswerSheet,
            'includeExplanation': includeExplanation,
            'selectedQuestionUids': selectedUids,
            'renderHash': safeRenderHash,
            'previewOnly': previewOnly,
            'options': payloadOptions,
          },
        );
        return LearningProblemExportJob.fromMap(_mapOrEmpty(json['job']));
      } catch (_) {
        // LAN gateway가 없는 iPad 등에서는 RLS가 보호하는 Supabase 큐에
        // 직접 삽입한다. Windows worker는 동일 pb_exports 큐를 처리한다.
      }
    }

    final storageTemplateProfile =
        (templateProfile.trim() == 'assignment' ||
                templateProfile.trim() == 'gyeongsin' ||
                templateProfile.trim() == 'neungin' ||
                templateProfile.trim() == 'daeryun' ||
                templateProfile.trim() == 'dongdo' ||
                templateProfile.trim() == 'soseon' ||
                templateProfile.trim() == 'oseong' ||
                templateProfile.trim() == 'jeonghwa' ||
                templateProfile.trim() == 'hwanggeum')
            ? 'naesin'
            : templateProfile;
    final basePayload = <String, dynamic>{
      'academy_id': academyId,
      'document_id': documentId,
      'requested_by': _client.auth.currentUser?.id,
      'status': 'queued',
      'template_profile': storageTemplateProfile.trim(),
      'paper_size': paperSize.trim(),
      'include_answer_sheet': includeAnswerSheet,
      'include_explanation': includeExplanation,
      'selected_question_ids': selectedUids,
      'options': payloadOptions,
      'output_storage_bucket': 'problem-exports',
      'output_storage_path': '',
      'output_url': '',
      'page_count': 0,
      'worker_name': '',
      'error_code': '',
      'error_message': '',
    };
    final payloadWithHash = <String, dynamic>{
      ...basePayload,
      'render_hash': safeRenderHash,
      'preview_only': previewOnly,
    };
    dynamic row;
    try {
      row = await _client
          .from('pb_exports')
          .insert(payloadWithHash)
          .select('*')
          .single();
    } catch (_) {
      row = await _client
          .from('pb_exports')
          .insert(basePayload)
          .select('*')
          .single();
    }
    return LearningProblemExportJob.fromMap(
      Map<String, dynamic>.from(row as Map<dynamic, dynamic>),
    );
  }

  Future<LearningProblemExportJob?> getExportJob({
    required String academyId,
    required String jobId,
  }) async {
    if (hasGateway) {
      try {
        final json = await _gatewayGet(
          '/pb/jobs/export/$jobId',
          query: {'academyId': academyId},
        );
        return LearningProblemExportJob.fromMap(_mapOrEmpty(json['job']));
      } catch (_) {
        // fallback
      }
    }

    final row = await _client
        .from('pb_exports')
        .select('*')
        .eq('id', jobId)
        .eq('academy_id', academyId)
        .maybeSingle();
    if (row == null) return null;
    return LearningProblemExportJob.fromMap(
      Map<String, dynamic>.from(row as Map<dynamic, dynamic>),
    );
  }

  Future<List<LearningProblemExportJob>> listExportJobs({
    required String academyId,
    String? documentId,
    String? status,
    String? renderHash,
    bool? previewOnly,
    int limit = 40,
  }) async {
    final safeDocumentId = (documentId ?? '').trim();
    final safeStatus = (status ?? '').trim();
    final safeRenderHash = (renderHash ?? '').trim();

    if (hasGateway) {
      try {
        final query = <String, String>{
          'academyId': academyId,
          'limit': '$limit',
          if (safeDocumentId.isNotEmpty) 'documentId': safeDocumentId,
          if (safeStatus.isNotEmpty) 'status': safeStatus,
          if (safeRenderHash.isNotEmpty) 'renderHash': safeRenderHash,
          if (previewOnly != null)
            'previewOnly': previewOnly ? 'true' : 'false',
        };
        final json = await _gatewayGet('/pb/jobs/export', query: query);
        return (json['jobs'] as List<dynamic>? ?? const <dynamic>[])
            .map((e) => LearningProblemExportJob.fromMap(_mapOrEmpty(e)))
            .toList(growable: false);
      } catch (_) {
        // fallback
      }
    }

    dynamic rows;
    try {
      var q =
          _client.from('pb_exports').select('*').eq('academy_id', academyId);
      if (safeDocumentId.isNotEmpty) {
        q = q.eq('document_id', safeDocumentId);
      }
      if (safeStatus.isNotEmpty) {
        q = q.eq('status', safeStatus);
      }
      if (safeRenderHash.isNotEmpty) {
        q = q.eq('render_hash', safeRenderHash);
      }
      if (previewOnly != null) {
        q = q.eq('preview_only', previewOnly);
      }
      rows = await q.order('created_at', ascending: false).limit(limit);
    } catch (_) {
      var fallback =
          _client.from('pb_exports').select('*').eq('academy_id', academyId);
      if (safeDocumentId.isNotEmpty) {
        fallback = fallback.eq('document_id', safeDocumentId);
      }
      if (safeStatus.isNotEmpty) {
        fallback = fallback.eq('status', safeStatus);
      }
      rows = await fallback.order('created_at', ascending: false).limit(limit);
    }
    var jobs = (rows as List<dynamic>)
        .map(
          (e) => LearningProblemExportJob.fromMap(
            Map<String, dynamic>.from(e as Map<dynamic, dynamic>),
          ),
        )
        .toList(growable: false);
    if (safeRenderHash.isNotEmpty) {
      jobs = jobs.where((e) => e.renderHash == safeRenderHash).toList();
    }
    if (previewOnly != null) {
      jobs = jobs.where((e) => e.previewOnly == previewOnly).toList();
    }
    return jobs;
  }

  Future<LearningProblemExportJob?> findReusableCompletedExport({
    required String academyId,
    required String renderHash,
    bool? previewOnly,
  }) async {
    final safeHash = renderHash.trim();
    if (safeHash.isEmpty) return null;
    final jobs = await listExportJobs(
      academyId: academyId,
      status: 'completed',
      renderHash: safeHash,
      previewOnly: previewOnly,
      limit: 12,
    );
    for (final job in jobs) {
      if (job.outputUrl.trim().isNotEmpty) {
        return job;
      }
    }
    return null;
  }

  /// Whether any question in [job] got a meaningful edit (a
  /// `pb_question_revisions` row) after the worker started rendering it.
  /// Lookup failures return false so printing never blocks on this check.
  Future<bool> hasQuestionRevisionsAfterExport({
    required String academyId,
    required LearningProblemExportJob job,
  }) async {
    final safeAcademyId = academyId.trim();
    if (safeAcademyId.isEmpty) return false;
    try {
      var questionIds = job.selectedQuestionRowIds
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toSet()
          .toList(growable: false);
      if (questionIds.isEmpty) {
        final uids = job.selectedQuestionUids
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toSet()
            .toList(growable: false);
        if (uids.isEmpty) return false;
        final resolved = <String>{};
        for (var i = 0; i < uids.length; i += 100) {
          final chunk =
              uids.sublist(i, i + 100 > uids.length ? uids.length : i + 100);
          final rows = await _client
              .from('pb_questions')
              .select('id')
              .eq('academy_id', safeAcademyId)
              .inFilter('question_uid', chunk);
          for (final row in rows as List<dynamic>) {
            if (row is! Map) continue;
            final id = '${row['id'] ?? ''}'.trim();
            if (id.isNotEmpty) resolved.add(id);
          }
        }
        questionIds = resolved.toList(growable: false);
      }
      if (questionIds.isEmpty) return false;
      final baseline =
          (job.startedAt ?? job.createdAt).toUtc().toIso8601String();
      for (var i = 0; i < questionIds.length; i += 100) {
        final chunk = questionIds.sublist(
          i,
          i + 100 > questionIds.length ? questionIds.length : i + 100,
        );
        final rows = await _client
            .from('pb_question_revisions')
            .select('id')
            .inFilter('question_id', chunk)
            .gt('revised_at', baseline)
            .limit(1);
        if ((rows as List<dynamic>).isNotEmpty) return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<void> clearExportStorageArtifact({
    required String academyId,
    required String jobId,
  }) async {
    if (hasGateway) {
      try {
        await _gatewayPost(
          '/pb/jobs/export/$jobId/cleanup',
          body: {'academyId': academyId},
        );
        return;
      } catch (_) {
        // fallback
      }
    }

    final row = await _client
        .from('pb_exports')
        .select('output_storage_bucket,output_storage_path')
        .eq('academy_id', academyId)
        .eq('id', jobId)
        .maybeSingle();
    if (row == null) return;
    final map = Map<String, dynamic>.from(row as Map<dynamic, dynamic>);
    final bucket = '${map['output_storage_bucket'] ?? ''}'.trim();
    final path = '${map['output_storage_path'] ?? ''}'.trim();

    if (bucket.isNotEmpty && path.isNotEmpty) {
      try {
        await _client.storage.from(bucket).remove([path]);
      } catch (_) {
        // ignore cleanup error
      }
    }

    await _client
        .from('pb_exports')
        .update({
          'output_storage_bucket': '',
          'output_storage_path': '',
          'output_url': '',
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('academy_id', academyId)
        .eq('id', jobId);
  }

  Future<String> regenerateExportSignedUrl({
    required String academyId,
    required String exportJobId,
    int ttlSeconds = 60 * 15,
  }) async {
    final safeJobId = exportJobId.trim();
    if (safeJobId.isEmpty) return '';
    final safeTtl = ttlSeconds.clamp(60, 60 * 60 * 24 * 7).toInt();
    if (hasGateway) {
      try {
        final json = await _gatewayGet(
          '/pb/jobs/export/$safeJobId/signed-url',
          query: <String, String>{
            'academyId': academyId,
            'ttlSeconds': '$safeTtl',
          },
        );
        return '${json['signedUrl'] ?? ''}'.trim();
      } catch (_) {
        // fallback
      }
    }

    final row = await _client
        .from('pb_exports')
        .select('output_storage_bucket,output_storage_path,status')
        .eq('academy_id', academyId)
        .eq('id', safeJobId)
        .maybeSingle();
    if (row == null) return '';
    final map = Map<String, dynamic>.from(row as Map<dynamic, dynamic>);
    if ('${map['status'] ?? ''}'.trim() != 'completed') return '';
    final bucket = '${map['output_storage_bucket'] ?? ''}'.trim();
    final path = '${map['output_storage_path'] ?? ''}'.trim();
    if (bucket.isEmpty || path.isEmpty) return '';
    try {
      return await _client.storage.from(bucket).createSignedUrl(path, safeTtl);
    } catch (_) {
      return '';
    }
  }

  /// 완료된 export의 Storage 위치에서 항상 새 URL을 발급한다.
  ///
  /// Worker가 DB에 저장한 output_url은 만료될 수 있으므로 화면에서는 이
  /// 메서드를 사용하고, Storage 메타가 없는 레거시 작업만 기존 URL을 쓴다.
  Future<String> resolveExportPdfUrl(
    LearningProblemExportJob job, {
    int ttlSeconds = 60 * 30,
  }) async {
    if (job.status.trim().toLowerCase() != 'completed') return '';
    final fresh = await regenerateExportSignedUrl(
      academyId: job.academyId,
      exportJobId: job.id,
      ttlSeconds: ttlSeconds,
    );
    if (fresh.isNotEmpty) return fresh;

    if (job.outputStorageBucket.isNotEmpty &&
        job.outputStoragePath.isNotEmpty) {
      try {
        final direct = await createStorageSignedUrl(
          bucket: job.outputStorageBucket,
          path: job.outputStoragePath,
          expiresInSeconds: ttlSeconds,
        );
        if (direct.isNotEmpty) return direct;
      } catch (_) {}
    }
    return job.outputUrl.trim();
  }

  Future<Map<String, dynamic>> cleanupLegacySavedSettingsClones({
    required String academyId,
    bool dryRun = true,
    int limit = 300,
  }) async {
    if (hasGateway) {
      final json = await _gatewayPost(
        '/pb/admin/cleanup-legacy-saved-settings',
        body: <String, dynamic>{
          'academyId': academyId,
          'dryRun': dryRun,
          'limit': limit.clamp(1, 5000),
        },
      );
      return _mapOrEmpty(json);
    }

    final rows = await _client
        .from('pb_documents')
        .select('id,source_filename,created_at,meta')
        .eq('academy_id', academyId)
        .order('created_at', ascending: false)
        .limit(limit.clamp(1, 2000));
    final docs = (rows as List<dynamic>).map(_mapOrEmpty).where((row) {
      final meta = _mapOrEmpty(row['meta']);
      final saved = meta['saved_settings'] ?? meta['savedSettings'];
      return saved is Map;
    }).toList(growable: false);
    final ids = docs
        .map((row) => '${row['id'] ?? ''}'.trim())
        .where((id) => id.isNotEmpty)
        .toList(growable: false);
    if (dryRun || ids.isEmpty) {
      return <String, dynamic>{
        'ok': true,
        'dryRun': dryRun,
        'legacyDocumentCount': ids.length,
        'deletedDocumentCount': 0,
        'documents': docs,
      };
    }

    for (final chunk in _chunkStrings(ids, 150)) {
      await _client
          .from('pb_documents')
          .delete()
          .eq('academy_id', academyId)
          .inFilter('id', chunk);
    }
    return <String, dynamic>{
      'ok': true,
      'dryRun': false,
      'legacyDocumentCount': ids.length,
      'deletedDocumentCount': ids.length,
      'documents': docs,
    };
  }

  Future<Uint8List> downloadPdfBytesFromUrl(String url) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null) {
      throw Exception('유효한 PDF 다운로드 URL이 없습니다.');
    }
    final res = await _http.get(uri);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('PDF 다운로드 실패(${res.statusCode})');
    }
    if (res.bodyBytes.isEmpty) {
      throw Exception('다운로드한 PDF 데이터가 비어 있습니다.');
    }
    return res.bodyBytes;
  }

  Future<String> createStorageSignedUrl({
    required String bucket,
    required String path,
    int expiresInSeconds = 60 * 60 * 24,
  }) async {
    final safeBucket = bucket.trim();
    final safePath = path.trim();
    if (safeBucket.isEmpty || safePath.isEmpty) return '';
    return _client.storage
        .from(safeBucket)
        .createSignedUrl(safePath, expiresInSeconds);
  }

  static const String _bakedSingleProfile = 'student-single-v1';
  static const String _bakedSetItemProfile = 'student-set-item-v1';
  static const String _bakedSetCommonProfile = 'student-set-common-v1';

  /// 문항 카드가 쓸 구워 둔 PDF 서명 URL.
  ///
  /// 단독 문항은 `student-single-v1`, 세트 하위 문항은 `student-set-item-v1`,
  /// 공통발문은 `student-set-common-v1`이다. 성공한 최신 산출물만 고른다.
  Future<BakedQuestionPdfPreviews> fetchBakedQuestionPdfPreviews({
    required String academyId,
    required List<LearningProblemQuestion> questions,
  }) async {
    final safeAcademyId = academyId.trim();
    if (safeAcademyId.isEmpty || questions.isEmpty) {
      return BakedQuestionPdfPreviews.empty;
    }
    final wantedIds = <String>{};
    final setItemIds = <String>{};
    final idByUid = <String, String>{};
    for (final question in questions) {
      final id = question.id.trim();
      if (id.isEmpty) continue;
      wantedIds.add(id);
      if (question.isIndependentSetItem) setItemIds.add(id);
      final uid = question.questionUid.trim();
      if (uid.isNotEmpty) idByUid[uid] = id;
    }
    if (wantedIds.isEmpty) return BakedQuestionPdfPreviews.empty;

    try {
      final questionsByCrop = <String, Set<String>>{};
      void bindCrop(String cropId, String questionId) {
        final crop = cropId.trim();
        final question = questionId.trim();
        if (crop.isEmpty || !wantedIds.contains(question)) return;
        questionsByCrop.putIfAbsent(crop, () => <String>{}).add(question);
      }

      final linkRows = await _selectInChunks(
        wantedIds.toList(growable: false),
        (chunk) => _client
            .from('textbook_crop_question_links')
            .select('crop_id, pb_question_id')
            .inFilter('pb_question_id', chunk),
      );
      for (final raw in linkRows) {
        if (raw is! Map) continue;
        bindCrop('${raw['crop_id'] ?? ''}', '${raw['pb_question_id'] ?? ''}');
      }

      if (idByUid.isNotEmpty) {
        final cropRows = await _selectInChunks(
          idByUid.keys.toList(growable: false),
          (chunk) => _client
              .from('textbook_problem_crops')
              .select('id, pb_question_uid')
              .eq('academy_id', safeAcademyId)
              .inFilter('pb_question_uid', chunk),
        );
        for (final raw in cropRows) {
          if (raw is! Map) continue;
          final questionId = idByUid['${raw['pb_question_uid'] ?? ''}'.trim()];
          if (questionId == null) continue;
          bindCrop('${raw['id'] ?? ''}', questionId);
        }
      }

      final assetRows = <dynamic>[];
      assetRows.addAll(
        await _selectInChunks(
          wantedIds.toList(growable: false),
          (chunk) => _client
              .from('question_render_assets')
              .select(
                'pb_question_id, crop_id, render_profile, storage_bucket, '
                'storage_path, rendered_at',
              )
              .eq('academy_id', safeAcademyId)
              .inFilter('pb_question_id', chunk)
              .inFilter('render_profile', const <String>[
                _bakedSingleProfile,
                _bakedSetItemProfile,
                _bakedSetCommonProfile,
              ])
              .eq('render_error', '')
              .not('rendered_at', 'is', null),
        ),
      );
      if (questionsByCrop.isNotEmpty) {
        assetRows.addAll(
          await _selectInChunks(
            questionsByCrop.keys.toList(growable: false),
            (chunk) => _client
                .from('question_render_assets')
                .select(
                  'pb_question_id, crop_id, render_profile, storage_bucket, '
                  'storage_path, rendered_at',
                )
                .eq('academy_id', safeAcademyId)
                .inFilter('crop_id', chunk)
                .inFilter('render_profile', const <String>[
                  _bakedSingleProfile,
                  _bakedSetItemProfile,
                  _bakedSetCommonProfile,
                ])
                .eq('render_error', '')
                .not('rendered_at', 'is', null),
          ),
        );
      }

      final best = <String, ({String bucket, String path, DateTime at})>{};
      void consider({
        required String questionId,
        required String profile,
        required String bucket,
        required String path,
        required DateTime at,
      }) {
        if (!wantedIds.contains(questionId) ||
            bucket.isEmpty ||
            path.isEmpty) {
          return;
        }
        final key = '$questionId|$profile';
        final previous = best[key];
        if (previous == null || at.isAfter(previous.at)) {
          best[key] = (bucket: bucket, path: path, at: at);
        }
      }

      for (final raw in assetRows) {
        if (raw is! Map) continue;
        final profile = '${raw['render_profile'] ?? ''}'.trim();
        final bucket = '${raw['storage_bucket'] ?? ''}'.trim();
        final path = '${raw['storage_path'] ?? ''}'.trim();
        final at = DateTime.tryParse('${raw['rendered_at'] ?? ''}');
        if (at == null) continue;
        final holders = <String>{};
        final directId = '${raw['pb_question_id'] ?? ''}'.trim();
        if (wantedIds.contains(directId)) holders.add(directId);
        final cropHolders = questionsByCrop['${raw['crop_id'] ?? ''}'.trim()];
        if (cropHolders != null) holders.addAll(cropHolders);
        for (final questionId in holders) {
          consider(
            questionId: questionId,
            profile: profile,
            bucket: bucket,
            path: path,
            at: at,
          );
        }
      }

      final signing = <String, Future<String>>{};
      Future<String> sign(String bucket, String path) {
        final key = '$bucket\n$path';
        return signing.putIfAbsent(key, () async {
          try {
            final url = await _client.storage.from(bucket).createSignedUrl(
                  path,
                  60 * 60,
                );
            return url.trim();
          } catch (_) {
            return '';
          }
        });
      }

      final itemPdf = <String, String>{};
      final commonPdf = <String, String>{};
      final signJobs = <Future<void>>[];
      for (final questionId in wantedIds) {
        final itemProfile = setItemIds.contains(questionId)
            ? _bakedSetItemProfile
            : _bakedSingleProfile;
        final item = best['$questionId|$itemProfile'];
        if (item != null) {
          signJobs.add(() async {
            final url = await sign(item.bucket, item.path);
            if (url.isNotEmpty) itemPdf[questionId] = url;
          }());
        }
        final common = best['$questionId|$_bakedSetCommonProfile'];
        if (common != null) {
          signJobs.add(() async {
            final url = await sign(common.bucket, common.path);
            if (url.isNotEmpty) commonPdf[questionId] = url;
          }());
        }
      }
      await Future.wait(signJobs);
      return BakedQuestionPdfPreviews(
        itemPdfByQuestionId: itemPdf,
        commonPdfByQuestionId: commonPdf,
      );
    } catch (_) {
      return BakedQuestionPdfPreviews.empty;
    }
  }

  Future<List<dynamic>> _selectInChunks(
    List<String> values,
    Future<dynamic> Function(List<String> chunk) query,
  ) async {
    if (values.isEmpty) return const <dynamic>[];
    const size = 80;
    final out = <dynamic>[];
    for (var start = 0; start < values.length; start += size) {
      final end = start + size < values.length ? start + size : values.length;
      final rows = await query(values.sublist(start, end));
      if (rows is List) out.addAll(rows);
    }
    return out;
  }

  Future<Map<String, String>> batchRenderThumbnails({
    required String academyId,
    required List<String> questionIds,
    String documentId = '',
    Map<String, dynamic>? renderConfig,
    String templateProfile = '',
    String paperSize = '',
    Map<String, String> questionModeByQuestionUid = const <String, String>{},
    // 문항 id → 모의고사 자리 id. 다른 구간의 문항을 가리키는 자리의 카드를 그 시험지의 값으로 그린다.
    Map<String, String> mockSlotItemByQuestionId = const <String, String>{},
  }) async {
    if (questionIds.isEmpty) return {};
    if (hasGateway) {
      try {
        final body = <String, dynamic>{
          'academyId': academyId,
          'questionIds': questionIds,
          'mathEngine': 'xelatex',
        };
        if (mockSlotItemByQuestionId.isNotEmpty) {
          body['mockSlotItemByQuestionId'] = mockSlotItemByQuestionId;
        }
        if (documentId.trim().isNotEmpty) {
          body['documentId'] = documentId.trim();
        }
        if (questionModeByQuestionUid.isNotEmpty) {
          body['questionModeByQuestionUid'] = questionModeByQuestionUid;
        }
        if (templateProfile.trim().isNotEmpty) {
          body['templateProfile'] = templateProfile.trim();
        }
        if (paperSize.trim().isNotEmpty) body['paperSize'] = paperSize.trim();
        if (renderConfig != null && renderConfig.isNotEmpty) {
          body['renderConfig'] = renderConfig;
        }

        final result =
            await _gatewayPost('/pb/preview/batch-render', body: body);
        final thumbnails = result['thumbnails'];
        if (thumbnails is! Map) return {};

        final out = <String, String>{};
        for (final entry in thumbnails.entries) {
          final qid = '${entry.key}'.trim();
          final value = entry.value;
          if (value is Map) {
            final url = '${value['url'] ?? ''}'.trim();
            if (qid.isNotEmpty && url.isNotEmpty) out[qid] = url;
          }
        }
        return out;
      } catch (_) {
        // Gateway가 닿지 않으면 이미 생성돼 Storage에 저장된 산출물을 찾는다.
      }
    }
    final stored = await _loadStoredBatchThumbnails(
      academyId: academyId,
      questionIds: questionIds,
    );
    final missing = questionIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty && !stored.containsKey(id))
        .toList(growable: false);
    if (missing.isEmpty || documentId.trim().isEmpty) return stored;
    final generated = await _createWorkerPreviewThumbnails(
      academyId: academyId,
      documentId: documentId,
      questionIds: missing,
      templateProfile:
          templateProfile.trim().isEmpty ? 'naesin' : templateProfile,
      paperSize: paperSize.trim().isEmpty ? 'A4' : paperSize,
      renderConfig: renderConfig ?? const <String, dynamic>{},
      questionModeByQuestionUid: questionModeByQuestionUid,
    );
    return <String, String>{...stored, ...generated};
  }

  Future<Map<String, String>> _loadStoredBatchThumbnails({
    required String academyId,
    required List<String> questionIds,
  }) async {
    final safeAcademyId = academyId.trim();
    final ids =
        questionIds.map((id) => id.trim()).where((id) => id.isNotEmpty).toSet();
    if (safeAcademyId.isEmpty || ids.isEmpty) return const <String, String>{};
    final folder = '$safeAcademyId/batch-preview/$_batchPreviewVersion/card';
    try {
      final objects = await _client.storage.from(_previewBucket).list(
            path: folder,
            searchOptions: const SearchOptions(limit: 1000),
          );
      final existing = objects.map((object) => object.name).toSet();
      final out = <String, String>{};
      for (final id in ids) {
        final name = '$id.png';
        if (!existing.contains(name)) continue;
        final url = await _client.storage
            .from(_previewBucket)
            .createSignedUrl('$folder/$name', 60 * 60);
        if (url.isNotEmpty) out[id] = url;
      }
      return out;
    } catch (_) {
      return const <String, String>{};
    }
  }

  Future<Map<String, String>> _createWorkerPreviewThumbnails({
    required String academyId,
    required String documentId,
    required List<String> questionIds,
    required String templateProfile,
    required String paperSize,
    required Map<String, dynamic> renderConfig,
    required Map<String, String> questionModeByQuestionUid,
  }) async {
    final questionIdByJobId = <String, String>{};
    for (final questionId in questionIds) {
      try {
        final mode = questionModeByQuestionUid[questionId]?.trim() ?? '';
        final job = await createExportJob(
          academyId: academyId,
          documentId: documentId,
          templateProfile: templateProfile,
          paperSize: paperSize,
          includeAnswerSheet: false,
          includeExplanation: false,
          selectedQuestionUids: <String>[questionId],
          previewOnly: true,
          options: <String, dynamic>{
            ...renderConfig,
            'mathEngine': '${renderConfig['mathEngine'] ?? 'xelatex'}',
            'layoutColumns': 1,
            'maxQuestionsPerPage': 1,
            'includeCoverPage': false,
            'includeAcademyLogo': false,
            'hidePreviewHeader': true,
            'hideQuestionNumber': true,
            if (mode.isNotEmpty)
              'questionModeByQuestionUid': <String, String>{
                questionId: mode,
              },
          },
        );
        if (job.id.isNotEmpty) questionIdByJobId[job.id] = questionId;
      } catch (_) {
        // 다른 문항의 생성과 폴링은 계속한다.
      }
    }
    if (questionIdByJobId.isEmpty) return const <String, String>{};

    final pending = questionIdByJobId.keys.toSet();
    final out = <String, String>{};
    final deadline = DateTime.now().add(const Duration(seconds: 90));
    while (pending.isNotEmpty && DateTime.now().isBefore(deadline)) {
      try {
        final rows = await _client
            .from('pb_exports')
            .select('*')
            .eq('academy_id', academyId)
            .inFilter('id', pending.toList(growable: false));
        for (final raw in rows as List<dynamic>) {
          if (raw is! Map) continue;
          final job = LearningProblemExportJob.fromMap(
            Map<String, dynamic>.from(raw),
          );
          if (!job.isTerminal) continue;
          pending.remove(job.id);
          if (job.status != 'completed') continue;
          final url = await _signedPreviewThumbnailUrl(job);
          final questionId = questionIdByJobId[job.id] ?? '';
          if (questionId.isNotEmpty && url.isNotEmpty) {
            out[questionId] = url;
          }
        }
      } catch (_) {}
      if (pending.isNotEmpty) {
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    }
    return out;
  }

  Future<String> _signedPreviewThumbnailUrl(
    LearningProblemExportJob job,
  ) async {
    final nested = _mapOrEmpty(job.resultSummary['previewThumbnail']);
    final bucket =
        '${nested['bucket'] ?? job.resultSummary['previewThumbnailBucket'] ?? ''}'
            .trim();
    final path =
        '${nested['path'] ?? job.resultSummary['previewThumbnailPath'] ?? ''}'
            .trim();
    if (bucket.isNotEmpty && path.isNotEmpty) {
      try {
        return await _client.storage.from(bucket).createSignedUrl(
              path,
              60 * 60,
            );
      } catch (_) {}
    }
    return '${nested['url'] ?? job.resultSummary['previewThumbnailUrl'] ?? ''}'
        .trim();
  }

  Future<Map<String, LearningProblemPdfPreviewArtifact>>
      fetchQuestionPdfPreviewArtifacts({
    required String academyId,
    required List<String> questionIds,
    String documentId = '',
    Map<String, dynamic>? renderConfig,
    String templateProfile = '',
    String paperSize = '',
    bool createJobs = true,
  }) async {
    if (!hasGateway || questionIds.isEmpty) {
      return <String, LearningProblemPdfPreviewArtifact>{};
    }
    try {
      final body = <String, dynamic>{
        'academyId': academyId,
        'questionIds': questionIds,
        'createJobs': createJobs,
        'mathEngine': 'xelatex',
      };
      if (documentId.trim().isNotEmpty) body['documentId'] = documentId.trim();
      if (templateProfile.trim().isNotEmpty) {
        body['templateProfile'] = templateProfile.trim();
      }
      if (paperSize.trim().isNotEmpty) body['paperSize'] = paperSize.trim();
      if (renderConfig != null && renderConfig.isNotEmpty) {
        body['renderConfig'] = renderConfig;
      }

      final result = await _gatewayPost(
        '/pb/preview/pdf-artifacts',
        body: body,
      );
      final defaultPollAfterMs = _intOrZero(result['pollAfterMs']);
      final artifacts = result['artifacts'];
      if (artifacts is! List) {
        return <String, LearningProblemPdfPreviewArtifact>{};
      }

      final out = <String, LearningProblemPdfPreviewArtifact>{};
      for (final one in artifacts) {
        if (one is! Map) continue;
        final artifact = LearningProblemPdfPreviewArtifact.fromMap(
          one.map((key, value) => MapEntry('$key', value)),
          defaultPollAfterMs: defaultPollAfterMs,
        );
        if (artifact.questionId.isEmpty) continue;
        out[artifact.questionId] = artifact;
      }
      return out;
    } catch (_) {
      return <String, LearningProblemPdfPreviewArtifact>{};
    }
  }

  Future<Map<String, LearningProblemAnswerRender>> batchRenderAnswerLatex({
    required String academyId,
    required Map<String, String> answersByKey,
    String textColor = 'EAF2F7',
    String backgroundColor = '151C21',
    int fontSize = 19,
    String engine = 'xelatex',
    bool transparent = false,
  }) async {
    if (!hasGateway || academyId.trim().isEmpty || answersByKey.isEmpty) {
      return <String, LearningProblemAnswerRender>{};
    }
    try {
      final items = <Map<String, String>>[];
      answersByKey.forEach((key, answer) {
        final safeKey = key.trim();
        if (safeKey.isEmpty) return;
        items.add(<String, String>{
          'key': safeKey,
          'answer': answer.trim().isEmpty ? '-' : answer.trim(),
        });
      });
      if (items.isEmpty) return <String, LearningProblemAnswerRender>{};

      final result = await _gatewayPost(
        '/pb/preview/answer-renders',
        body: <String, dynamic>{
          'academyId': academyId.trim(),
          'items': items,
          'engine': engine.trim().isEmpty ? 'xelatex' : engine.trim(),
          'style': <String, dynamic>{
            'textColor': textColor,
            'backgroundColor': backgroundColor,
            'fontSize': fontSize,
            'transparent': transparent,
          },
        },
      );
      final rawRenders = result['renders'];
      if (rawRenders is! List) return <String, LearningProblemAnswerRender>{};

      final out = <String, LearningProblemAnswerRender>{};
      for (final raw in rawRenders) {
        if (raw is! Map) continue;
        final render = LearningProblemAnswerRender.fromMap(
          Map<String, dynamic>.from(raw),
        );
        if (render.key.isNotEmpty) out[render.key] = render;
      }
      return out;
    } catch (_) {
      return <String, LearningProblemAnswerRender>{};
    }
  }

  /// 정답 렌더 자산의 서명 URL을 버킷당 한 번의 요청으로 발급한다.
  ///
  /// 문항별로 하나씩 발급하면 문항 수만큼 왕복이 생겨 정답리스트 로딩이
  /// 그대로 느려진다. (게이트웨이를 못 쓰는 폴백 경로에서도 동일)
  Future<Map<String, String>> _createAnswerRenderSignedUrls(
    Iterable<Map<String, dynamic>> rows,
  ) async {
    const ttlSeconds = 60 * 60 * 24 * 7;
    final pathsByBucket = <String, Set<String>>{};
    for (final row in rows) {
      final bucket = '${row['storage_bucket'] ?? ''}'.trim();
      final path = '${row['storage_path'] ?? ''}'.trim();
      if (bucket.isEmpty || path.isEmpty) continue;
      pathsByBucket.putIfAbsent(bucket, () => <String>{}).add(path);
    }
    if (pathsByBucket.isEmpty) return const <String, String>{};
    final out = <String, String>{};
    await Future.wait(pathsByBucket.entries.map((entry) async {
      final bucket = entry.key;
      final paths = entry.value.toList(growable: false);
      try {
        final signed = await _client.storage
            .from(bucket)
            .createSignedUrls(paths, ttlSeconds);
        for (final item in signed) {
          final path = item.path.trim();
          final url = item.signedUrl.trim();
          if (path.isEmpty || url.isEmpty) continue;
          out['$bucket\n$path'] = url;
        }
      } catch (_) {
        for (final path in paths) {
          try {
            final url = await _client.storage
                .from(bucket)
                .createSignedUrl(path, ttlSeconds);
            if (url.trim().isNotEmpty) out['$bucket\n$path'] = url.trim();
          } catch (_) {}
        }
      }
    }));
    return out;
  }

  /// 과제 정답 PNG 미리 굽기 요청. 게이트웨이는 대상만 예약하고 바로 답하며,
  /// 닿지 못해도 게이트웨이의 주기 스캔이 같은 과제를 다시 찾는다.
  Future<void> requestHomeworkAnswerPrebake({
    required String academyId,
    required Iterable<String> homeworkItemIds,
  }) async {
    final safeAcademyId = academyId.trim();
    final ids = homeworkItemIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (!hasGateway || safeAcademyId.isEmpty || ids.isEmpty) return;
    await _gatewayPost(
      '/answers/render-assets/prebake-homework',
      body: <String, dynamic>{
        'academyId': safeAcademyId,
        'homeworkItemIds': ids,
      },
    ).timeout(const Duration(seconds: 8));
  }

  Future<Map<String, LearningProblemAnswerRender>>
      loadUnifiedAnswerRenderAssets({
    required String academyId,
    required String sourceKind,
    required Iterable<String> sourceIds,
    String answerKind = 'subjective',
    String styleVersion = kUnifiedAnswerRenderStyleVersion,
    List<String> fallbackStyleVersions =
        kUnifiedAnswerRenderStyleVersionFallbacks,
  }) async {
    final safeAcademyId = academyId.trim();
    final safeSourceKind = sourceKind.trim();
    final ids = sourceIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (safeAcademyId.isEmpty || safeSourceKind.isEmpty || ids.isEmpty) {
      return const <String, LearningProblemAnswerRender>{};
    }
    final safeAnswerKind = _normalizeUnifiedAnswerKind(answerKind);
    final styles = <String>[
      styleVersion,
      ...fallbackStyleVersions,
    ].map((style) => style.trim()).where((style) => style.isNotEmpty).toSet();
    if (hasGateway) {
      try {
        final result = await _gatewayPost(
          '/answers/render-assets/resolve',
          body: <String, dynamic>{
            'academyId': safeAcademyId,
            'sourceKind': safeSourceKind,
            'sourceIds': ids,
            'answerKind': safeAnswerKind,
            'styleVersions': styles.toList(growable: false),
          },
        );
        final rawRenders = result['renders'];
        if (rawRenders is List) {
          final out = <String, LearningProblemAnswerRender>{};
          for (final raw in rawRenders) {
            if (raw is! Map) continue;
            final render = LearningProblemAnswerRender.fromMap(
              Map<String, dynamic>.from(raw),
            );
            if (render.key.isNotEmpty &&
                render.hasImage &&
                styles.contains(render.styleVersion)) {
              out[render.key] = render;
            }
          }
          // stale_dropped 를 주는 Gateway 는 옛 정답 PNG 를 일부러 뺀 것이라
          // 빈 결과여도 DB 직접 조회로 되살리지 않는다.
          if (out.isNotEmpty || result.containsKey('stale_dropped')) {
            return out;
          }
        }
      } catch (_) {
        // iPad에서 Gateway가 닿지 않으면 RLS가 보호하는 메타와 Storage를
        // 직접 조회한다.
      }
    }
    if (styles.isEmpty) {
      return const <String, LearningProblemAnswerRender>{};
    }
    try {
      // v11 요청 시 세트형 파트 렌더('subjective#(1)' 등)도 함께 조회한다.
      final answerKindCandidates = <String>[
        safeAnswerKind,
        if (styles.contains(kUnifiedAnswerRenderStyleVersionV11))
          for (var p = 1; p <= 12; p++) '$safeAnswerKind#($p)',
      ];
      final rows = await _client
          .from('answer_render_assets')
          .select(
            'source_id,answer_kind,engine,storage_bucket,storage_path,'
            'width_px,height_px,pixel_ratio,style_version,render_error,'
            'transparent',
          )
          .eq('academy_id', safeAcademyId)
          .eq('source_kind', safeSourceKind)
          .inFilter('answer_kind', answerKindCandidates)
          .eq('engine', 'xelatex')
          .eq('render_error', '')
          .inFilter('source_id', ids)
          .inFilter('style_version', styles.toList(growable: false));
      final styleRank = <String, int>{
        for (var i = 0; i < styles.length; i++) styles.elementAt(i): i,
      };
      final bestRows = <String, Map<String, dynamic>>{};
      for (final raw in rows as List<dynamic>) {
        if (raw is! Map) continue;
        final row = Map<String, dynamic>.from(raw);
        final sourceId = '${row['source_id'] ?? ''}'.trim();
        final style = '${row['style_version'] ?? ''}'.trim();
        final answerKind = '${row['answer_kind'] ?? ''}'.trim();
        if (sourceId.isEmpty || style.isEmpty) continue;
        final partKey = answerKind.contains('#')
            ? answerKind.substring(answerKind.indexOf('#') + 1)
            : '';
        final entryKey = partKey.isEmpty ? sourceId : '$sourceId#$partKey';
        final previous = bestRows[entryKey];
        final previousStyle = '${previous?['style_version'] ?? ''}'.trim();
        if (previous == null ||
            (styleRank[style] ?? 999) < (styleRank[previousStyle] ?? 999)) {
          bestRows[entryKey] = row;
        }
      }
      final signedUrls = await _createAnswerRenderSignedUrls(
        bestRows.values,
      );
      final out = <String, LearningProblemAnswerRender>{};
      for (final entry in bestRows.entries) {
        final row = entry.value;
        final bucket = '${row['storage_bucket'] ?? ''}'.trim();
        final path = '${row['storage_path'] ?? ''}'.trim();
        if (bucket.isEmpty || path.isEmpty) continue;
        final url = signedUrls['$bucket\n$path'] ?? '';
        if (url.isEmpty) continue;
        final width = _intOrZero(row['width_px']);
        final height = _intOrZero(row['height_px']);
        final ratio = _doubleOrZero(row['pixel_ratio']) <= 0
            ? 7.0
            : _doubleOrZero(row['pixel_ratio']);
        final displayWidth = width > 0 ? width / ratio : 48.0;
        final displayHeight = height > 0 ? height / ratio : 38.0;
        final rowStyle = '${row['style_version'] ?? ''}'.trim();
        final isV11 = rowStyle == kUnifiedAnswerRenderStyleVersionV11;
        // v11 은 게이트웨이의 양자화 규칙(base 35 / step 30)을 미러링한다.
        double rowHeight;
        if (isV11) {
          const base = 35.0;
          const step = 30.0;
          const tolerance = 3.0;
          final lines = ((displayHeight - base - tolerance) / step).ceil() + 1;
          final snapped =
              base + step * ((lines < 1 ? 1 : lines) - 1).toDouble();
          rowHeight = (snapped < displayHeight ? displayHeight : snapped) + 18;
          if (rowHeight < 46) rowHeight = 46;
        } else {
          rowHeight = displayHeight + 18 < 46 ? 46 : displayHeight + 18;
        }
        out[entry.key] = LearningProblemAnswerRender(
          key: entry.key,
          url: url,
          width: width,
          height: height,
          pixelRatio: ratio,
          cached: true,
          error: '',
          styleVersion: rowStyle,
          displayWidthDp: displayWidth,
          displayHeightDp: displayHeight,
          rowHeightDp: rowHeight,
          layoutProfile: isV11
              ? 'rightsheet_xelatex_uniform_line_v11'
              : 'rightsheet_xelatex_asset_driven',
          transparent: row['transparent'] == true,
        );
      }
      return out;
    } catch (_) {
      return const <String, LearningProblemAnswerRender>{};
    }
  }

  String _normalizeUnifiedAnswerKind(String raw) {
    final kind = raw.trim().toLowerCase();
    if (kind == 'essay' || kind.contains('서술')) return 'essay';
    if (kind == 'subjective' || kind.contains('주관')) return 'subjective';
    return 'subjective';
  }

  /// 독립형 세트문항의 공통발문만 문항 카드와 동일한 V2(xelatex) 엔진으로 찍은 썸네일 서명 URL.
  Future<String> renderIndependentSetCommonStemThumbnail({
    required String academyId,
    required LearningProblemQuestion question,
    String? commonStemOverride,
  }) async {
    final safeAcademyId = academyId.trim();
    final stemText = (commonStemOverride ?? question.setCommonStem).trim();
    if (!hasGateway || safeAcademyId.isEmpty || stemText.isEmpty) return '';

    final rawMeta = question.meta;
    final model = _mapOrEmpty(rawMeta['set_model'] ?? rawMeta['setModel']);
    final delivery =
        _mapOrEmpty(rawMeta['delivery_unit'] ?? rawMeta['deliveryUnit']);
    final deliverySource =
        _mapOrEmpty(delivery['source_meta'] ?? delivery['sourceMeta']);

    List<dynamic> listOrEmpty(Object? raw) =>
        raw is List ? List<dynamic>.from(raw) : const <dynamic>[];

    final commonFigureAssets =
        listOrEmpty(model['common_figure_assets']).isNotEmpty
            ? listOrEmpty(model['common_figure_assets'])
            : listOrEmpty(deliverySource['common_figure_assets']);
    final commonFigureLayout = _mapOrEmpty(
      model['common_figure_layout'] ?? deliverySource['common_figure_layout'],
    );
    final commonTableScales = _mapOrEmpty(
      model['common_table_scales'] ?? deliverySource['common_table_scales'],
    );
    final commonTableLayout = _mapOrEmpty(
      model['common_table_layout'] ?? deliverySource['common_table_layout'],
    );

    final figMarkerRe = RegExp(r'\[\s*(?:그림|도형|도표)\s*\]|\[\[PB_FIG_');
    final commonHasFigMarker = figMarkerRe.hasMatch(stemText);
    final fallbackAssets = listOrEmpty(rawMeta['figure_assets']);

    final cleanMeta = <String, dynamic>{
      ...rawMeta,
      'is_set_question': false,
      'set_model': const <String, dynamic>{},
      'delivery_unit': const <String, dynamic>{},
    };
    if (commonFigureAssets.isNotEmpty) {
      cleanMeta['figure_assets'] = commonFigureAssets;
    } else if (!commonHasFigMarker) {
      cleanMeta.remove('figure_assets');
      cleanMeta.remove('figure_layout');
    } else if (fallbackAssets.isEmpty) {
      cleanMeta.remove('figure_assets');
    }
    if (commonFigureLayout.isNotEmpty) {
      cleanMeta['figure_layout'] = commonFigureLayout;
    }
    if (commonTableScales.isNotEmpty) {
      cleanMeta['table_scales'] = commonTableScales;
    }
    if (commonTableLayout.isNotEmpty) {
      cleanMeta['table_layout'] = commonTableLayout;
    }

    final baseId = question.stableQuestionKey.trim();
    final commonId = '$baseId:common';
    final result = await _gatewayPost(
      '/pb/preview/custom-thumbnail',
      body: <String, dynamic>{
        'academyId': safeAcademyId,
        'question': <String, dynamic>{
          'id': commonId,
          'question_uid': commonId,
          'document_id': question.documentId,
          'question_number': '',
          'question_type': '주관식',
          'stem': stemText,
          'choices': const <Map<String, dynamic>>[],
          'objective_choices': const <Map<String, dynamic>>[],
          'allow_objective': false,
          'allow_subjective': true,
          'figure_refs': commonHasFigMarker ? question.figureRefs : const <String>[],
          'equations': question.equations
              .map(
                (e) => <String, dynamic>{
                  'token': e.token,
                  'raw': e.raw,
                  'latex': e.latex,
                },
              )
              .toList(growable: false),
          'confidence': question.confidence,
          'source_page': question.sourcePage,
          'source_order': question.sourceOrder,
          'meta': cleanMeta,
        },
      },
    );
    final thumbnail = result['thumbnail'];
    if (thumbnail is Map) {
      return '${thumbnail['url'] ?? ''}'.trim();
    }
    return '';
  }

  Future<Map<String, String>> fetchQuestionPreviews({
    required String academyId,
    required List<String> questionIds,
    Map<String, dynamic>? layout,
    Map<String, dynamic>? renderConfig,
  }) async {
    if (!hasGateway || questionIds.isEmpty) return {};
    try {
      final urlResult = await _gatewayPost(
        '/pb/preview/urls',
        body: <String, dynamic>{
          'academyId': academyId,
          'questionIds': questionIds,
          if (renderConfig != null && renderConfig.isNotEmpty)
            'renderConfig': renderConfig,
        },
      );

      final map = <String, String>{};
      final missing = <String>[];
      final previews = urlResult['previews'];
      if (previews is List) {
        for (final entry in previews) {
          if (entry is! Map) continue;
          final qId = '${entry['questionId'] ?? ''}'.trim();
          final url = '${entry['imageUrl'] ?? ''}'.trim();
          if (qId.isNotEmpty && url.isNotEmpty) {
            map[qId] = url;
          } else if (qId.isNotEmpty) {
            missing.add(qId);
          }
        }
      }

      if (missing.isNotEmpty) {
        final body = <String, dynamic>{
          'academyId': academyId,
          'questionIds': missing,
        };
        if (layout != null && layout.isNotEmpty) body['layout'] = layout;
        if (renderConfig != null && renderConfig.isNotEmpty) {
          body['renderConfig'] = renderConfig;
        }
        final genResult = await _gatewayPost(
          '/pb/preview/questions',
          body: body,
        );
        final genPreviews = genResult['previews'];
        if (genPreviews is List) {
          for (final entry in genPreviews) {
            if (entry is! Map) continue;
            final qId = '${entry['questionId'] ?? ''}'.trim();
            final url = '${entry['imageUrl'] ?? ''}'.trim();
            if (qId.isNotEmpty && url.isNotEmpty) map[qId] = url;
          }
        }
      }

      return map;
    } catch (e) {
      // ignore preview fetch errors silently
      return {};
    }
  }

  Future<Map<String, String>> fetchPreviewHtmlBatch({
    required String academyId,
    required List<String> questionIds,
    Map<String, dynamic>? layout,
  }) async {
    if (!hasGateway || questionIds.isEmpty) return {};
    try {
      final body = <String, dynamic>{
        'academyId': academyId,
        'questionIds': questionIds,
      };
      if (layout != null && layout.isNotEmpty) body['layout'] = layout;

      final result = await _gatewayPost(
        '/pb/preview/html',
        body: body,
      );

      final questions = result['questions'];
      if (questions is! List) return {};

      final map = <String, String>{};
      for (final entry in questions) {
        if (entry is! Map) continue;
        final qId = '${entry['questionId'] ?? ''}'.trim();
        final html = '${entry['html'] ?? ''}'.trim();
        if (qId.isNotEmpty && html.isNotEmpty) map[qId] = html;
      }
      return map;
    } catch (e) {
      return {};
    }
  }

  Future<String?> fetchDocumentPreviewHtml({
    required String academyId,
    required List<String> questionIds,
    Map<String, dynamic>? renderConfig,
    String profile = 'naesin',
    String paper = 'B4',
    Map<String, dynamic>? baseLayout,
    int maxQuestionsPerPage = 4,
  }) async {
    if (!hasGateway || questionIds.isEmpty) return null;
    try {
      final body = <String, dynamic>{
        'academyId': academyId,
        'questionIds': questionIds,
        'mode': 'document',
        'profile': profile,
        'paper': paper,
        'maxQuestionsPerPage': maxQuestionsPerPage,
      };
      if (renderConfig != null) body['renderConfig'] = renderConfig;
      if (baseLayout != null) body['baseLayout'] = baseLayout;

      final result = await _gatewayPost('/pb/preview/html', body: body);
      return '${result['html'] ?? ''}'.trim();
    } catch (e) {
      return null;
    }
  }
}

T _applyCurriculumCodeFilter<T>(T query, List<String> curriculumCodes) {
  final codes = curriculumCodes
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toSet()
      .toList(growable: false);
  if (codes.isEmpty) return query;
  if (codes.length == 1) {
    return (query as dynamic).eq('curriculum_code', codes.first) as T;
  }
  return (query as dynamic).inFilter('curriculum_code', codes) as T;
}

bool _matchesLevel(
  String level,
  String courseLabel,
  String gradeLabel,
  String schoolLevel,
) {
  final safeLevel = level.trim();
  if (safeLevel.isEmpty || safeLevel == '전체') return true;
  final normalizedSchoolLevel = schoolLevel.trim();
  if (normalizedSchoolLevel.isNotEmpty) {
    if (safeLevel == '초') return normalizedSchoolLevel == 'elementary';
    if (safeLevel == '중') return normalizedSchoolLevel == 'middle';
    if (safeLevel == '고') return normalizedSchoolLevel == 'high';
  }
  final merged = '$courseLabel $gradeLabel'.replaceAll(' ', '');
  if (merged.isEmpty) return true;
  final hasExplicitLevel =
      merged.contains('초') || merged.contains('중') || merged.contains('고');
  if (!hasExplicitLevel) return true;
  if (safeLevel == '초') return merged.contains('초');
  if (safeLevel == '중') return merged.contains('중');
  if (safeLevel == '고') return merged.contains('고');
  return true;
}

bool _matchesDetailedCourse(
  String detailedCourse,
  String courseLabel,
  String gradeLabel,
  String courseKey,
) {
  final selected = detailedCourse.trim();
  if (selected.isEmpty || selected == '전체') return true;
  final normalizedCourseKey = courseKey.trim();
  if (normalizedCourseKey.isNotEmpty) {
    final compactSelected = selected.replaceAll(' ', '');
    if (_courseKeyLabels(normalizedCourseKey).any(
      (label) => label.replaceAll(' ', '') == compactSelected,
    )) {
      return true;
    }
  }
  final merged = '$courseLabel $gradeLabel';
  if (merged.contains(selected)) return true;
  final compactMerged = merged.replaceAll(' ', '');
  final compactSelected = selected.replaceAll(' ', '');
  if (compactMerged.contains(compactSelected)) return true;
  final normalizedSelected =
      compactSelected.replaceAll(RegExp(r'^(초|중|고)'), '');
  if (normalizedSelected.isNotEmpty &&
      compactMerged.contains(normalizedSelected)) {
    return true;
  }
  return false;
}

List<String> _courseKeyLabels(String courseKey) {
  switch (courseKey.trim()) {
    case 'M1-1':
      return const <String>['1-1', '중1-1'];
    case 'M1-2':
      return const <String>['1-2', '중1-2'];
    case 'M2-1':
      return const <String>['2-1', '중2-1'];
    case 'M2-2':
      return const <String>['2-2', '중2-2'];
    case 'M3-1':
      return const <String>['3-1', '중3-1'];
    case 'M3-2':
      return const <String>['3-2', '중3-2'];
    case 'H1-math-upper':
      return const <String>['수학(상)', '수학상', '고1'];
    case 'H1-math-lower':
      return const <String>['수학(하)', '수학하', '고1'];
    case 'H1-c1':
      return const <String>['공통수학1', '고1'];
    case 'H1-c2':
      return const <String>['공통수학2', '고1'];
    case 'H-math1':
      return const <String>['수학1', '수학Ⅰ'];
    case 'H-math2':
      return const <String>['수학2', '수학Ⅱ'];
    case 'H-algebra':
      return const <String>['대수'];
    case 'H-calculus':
      return const <String>['미적분'];
    case 'H-calc1':
      return const <String>['미적분1'];
    case 'H-probstats':
      return const <String>['확률과 통계', '확률통계', '확통'];
    case 'H-calc2':
      return const <String>['미적분2'];
    case 'H-geometry':
      return const <String>['기하'];
    default:
      return <String>[courseKey.trim()];
  }
}

bool _isSavedSettingsDocumentRow(Map<String, dynamic> row) {
  final meta = _mapOrEmpty(row['meta']);
  if (meta.isEmpty) return false;
  return meta.containsKey('saved_settings') ||
      meta.containsKey('savedSettings');
}

bool _isMissingLiveReleaseRelationError(Object error) {
  final msg = error.toString().toLowerCase();
  return msg.contains('pb_live_releases') &&
      (msg.contains('does not exist') ||
          msg.contains('column') ||
          msg.contains('schema cache') ||
          msg.contains('relation'));
}

String _renderTextWithEquation(
  String input,
  List<LearningProblemEquation> equations,
) {
  final raw = input.trim();
  if (raw.isEmpty || equations.isEmpty) {
    return _stripPotentialWatermarkText(raw);
  }
  final tokenMap = <String, LearningProblemEquation>{};
  for (final eq in equations) {
    final key = eq.token.trim();
    if (key.isEmpty) continue;
    tokenMap[key] = eq;
  }
  var seq = 0;
  final merged = raw.replaceAllMapped(
    RegExp(r'\[\[PB_EQ_[^\]]+\]\]|\[수식\]'),
    (m) {
      final token = m.group(0) ?? '';
      LearningProblemEquation? target = tokenMap[token];
      if (target == null) {
        final idxMatch = RegExp(r'^\[\[PB_EQ_\d+_(\d+)\]\]$').firstMatch(token);
        final idx = int.tryParse(idxMatch?.group(1) ?? '');
        if (idx != null && idx >= 0 && idx < equations.length) {
          target = equations[idx];
        }
      }
      if (target == null && seq < equations.length) {
        target = equations[seq];
        seq += 1;
      }
      final out = target?.bestText.trim() ?? '';
      return out.isNotEmpty ? out : '[수식]';
    },
  );
  return _stripPotentialWatermarkText(merged);
}

String _stripPotentialWatermarkText(String value) {
  var out = value.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (out.isEmpty) return '';
  out = out
      .replaceAll(RegExp(r'(?:중등|고등)\s*내신기출\s*\d{4}\.\d{2}\.\d{2}'), '')
      .replaceAll(RegExp(r'수식입니다\.?'), '')
      .replaceAll(RegExp(r'무단\s*배포\s*금지'), '')
      .trim();
  return out;
}

List<List<String>> _chunkStrings(List<String> input, int chunkSize) {
  final safeChunkSize = chunkSize <= 0 ? 1 : chunkSize;
  if (input.isEmpty) return const <List<String>>[];
  final out = <List<String>>[];
  for (var i = 0; i < input.length; i += safeChunkSize) {
    final end =
        (i + safeChunkSize > input.length) ? input.length : i + safeChunkSize;
    out.add(input.sublist(i, end));
  }
  return out;
}

Map<String, dynamic> _mapOrEmpty(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((k, dynamic v) => MapEntry('$k', v));
  }
  return const <String, dynamic>{};
}

List<dynamic> _listOrEmpty(dynamic value) {
  if (value is List) return value;
  return const <dynamic>[];
}

Map<String, double> _scoreMapFromDynamic(dynamic value) {
  if (value is! Map) return const <String, double>{};
  final out = <String, double>{};
  for (final entry in value.entries) {
    final id = '${entry.key}'.trim();
    if (id.isEmpty) continue;
    final raw = entry.value;
    final score = raw is num ? raw.toDouble() : double.tryParse('$raw');
    if (score == null || !score.isFinite || score < 0) continue;
    out[id] = score;
  }
  return out;
}

DateTime? _dateTimeOrNull(dynamic value) {
  if (value == null) return null;
  final raw = '$value'.trim();
  if (raw.isEmpty) return null;
  return DateTime.tryParse(raw);
}

int _intOrZero(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse('$value') ?? 0;
}

int? _intOrNull(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse('$value');
}

double _doubleOrZero(dynamic value) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  return double.tryParse('$value') ?? 0;
}

double? _positiveDoubleOrNull(dynamic value) {
  final parsed = _doubleOrZero(value);
  return parsed > 0 && parsed.isFinite ? parsed : null;
}

/// 세트형 문항의 부분 답 하나.
class LearningAnswerPart {
  const LearningAnswerPart({required this.sub, required this.value});

  final String sub;
  final String value;
}

/// `meta['answer_parts']` JSON 배열을 [LearningAnswerPart] 리스트로 변환.
List<LearningAnswerPart>? learningAnswerPartsFromMetaRaw(dynamic raw) {
  if (raw is! List) return null;
  final out = <LearningAnswerPart>[];
  for (final item in raw) {
    if (item is! Map) continue;
    final sub = '${item['sub'] ?? ''}'.trim();
    final value = '${item['value'] ?? ''}'.trim();
    if (sub.isEmpty || value.isEmpty) continue;
    out.add(LearningAnswerPart(sub: sub, value: value));
  }
  return out.isEmpty ? null : out;
}

/// 세트형 문항의 하위문항별 배점 하나.
class LearningScorePart {
  const LearningScorePart({required this.sub, required this.value});

  final String sub;
  final double value;
}

/// `meta['score_parts']` JSON 배열을 [LearningScorePart] 리스트로 변환.
List<LearningScorePart>? learningScorePartsFromMetaRaw(dynamic raw) {
  if (raw is! List) return null;
  final out = <LearningScorePart>[];
  for (final item in raw) {
    if (item is! Map) continue;
    final sub = '${item['sub'] ?? ''}'.trim();
    final rawValue = item['value'];
    double? parsed;
    if (rawValue is num) {
      parsed = rawValue.toDouble();
    } else {
      parsed = double.tryParse('$rawValue');
    }
    if (sub.isEmpty || parsed == null || !parsed.isFinite || parsed <= 0) {
      continue;
    }
    out.add(LearningScorePart(sub: sub, value: parsed));
  }
  return out.isEmpty ? null : out;
}

/// [LearningProblemQuestion] 용 세트형 편의 extension.
extension LearningProblemQuestionSetExtension on LearningProblemQuestion {
  bool get isSetQuestion => meta['is_set_question'] == true;

  List<LearningAnswerPart>? get answerParts =>
      learningAnswerPartsFromMetaRaw(meta['answer_parts']);

  List<LearningScorePart>? get scoreParts =>
      learningScorePartsFromMetaRaw(meta['score_parts']);

  /// 세트형 문항의 총점(= score_parts 합).
  /// 파트가 없으면 meta['score_point'] 숫자값을 fallback 으로 사용.
  double? get totalScorePoint {
    final parts = scoreParts;
    if (parts != null && parts.isNotEmpty) {
      double sum = 0;
      for (final p in parts) {
        sum += p.value;
      }
      return sum > 0 ? sum : null;
    }
    final raw = meta['score_point'];
    if (raw is num && raw > 0) return raw.toDouble();
    final parsed = double.tryParse('$raw');
    if (parsed != null && parsed.isFinite && parsed > 0) return parsed;
    return null;
  }
}
