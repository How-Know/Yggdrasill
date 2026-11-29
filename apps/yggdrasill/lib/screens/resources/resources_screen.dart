import 'dart:async';
import 'package:flutter/material.dart';
import 'dart:io';
import 'package:uuid/uuid.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter/gestures.dart';
import '../design_preview/yggdrasill/settings/fab_tab_bar_preview.dart';
import '../../widgets/animated_reorderable_grid.dart';
import '../../services/data_manager.dart';
import '../../services/tenant_service.dart';
import '../../services/textbook_concept_units.dart';
import 'package:file_selector/file_selector.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:open_filex/open_filex.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:pdfrx/pdfrx.dart';
import 'dart:ui' as ui;
import 'dart:math' as math;
import 'package:mneme_flutter/utils/ime_aware_text_editing_controller.dart';
import '../../widgets/pdf/pdf_editor_dialog.dart';
import '../../widgets/pdf/textbook_viewer_dialog.dart';
import '../../widgets/resource_file_meta_dialog.dart';
import 'textbook_explorer_view.dart';
import 'textbook_print_dialog.dart';
import 'exam_print_paper_dialog.dart';
import 'exam_resource_print.dart';
import '../../widgets/latex_text_renderer.dart';
import '../../models/education_level.dart';
import '../../models/textbook_drag_payload.dart';
import '../../models/exam_preset_drag_payload.dart';
import '../../utils/naesin_exam_context.dart';
import '../../app_overlays.dart';
import '../../services/print_routing_service.dart';
import '../../services/textbook_pdf_service.dart';
import '../../services/resource_service.dart';
import '../../services/textbook_download_progress_service.dart';
import '../../services/textbook_viewer_preference.dart';
import '../../services/learning_problem_bank_service.dart';
import '../../services/mock_exam_resource_service.dart';
import '../../theme/ygg_semantic_colors.dart';
import '../../widgets/app_snackbar.dart';
import '../../widgets/dialog_tokens.dart';
import '../../widgets/shared_folder_tree.dart';
import 'exam_preset_card.dart';
import 'exam_preset_preview_launcher.dart';
import 'exam_preset_support.dart';
import 'other_resource_card.dart';

class _ResColors {
  static const Color container1 = Color(0xFF263238);
  static const Color container2 = Color(0xFF37474F);
  static const Color container3 = Color(0xFF455A64);
  static const Color container4 = Color(0xFF546E7A);
  static const Color container5 = Color(0xFF607D8B);
  static const Color blue1 = Color(0xFF166ABD);
  static const Color blue2 = Color(0xFF145EA8);
  static const Color blue3 = Color(0xFF115293);
  static const Color blue4 = Color(0xFF0F467D);
  static const Color blue5 = Color(0xFF0C3A69);
}

const Color _rsPanelBg = Color(0xFF10171A);
const Color _rsFieldBg = Color(0xFF15171C);
const Color _rsBorder = Color(0xFF223131);
const Color _rsText = Color(0xFFEAF2F2);
const Color _rsTextSub = Color(0xFF9FB3B3);
const Color _rsAccent = Color(0xFF33A373);
const bool _kShowBookPrintTestControls = false; // 임시 품질 점검용

class _CourseOption {
  final String key;
  final String label;
  final int orderIndex;
  const _CourseOption(
      {required this.key, required this.label, required this.orderIndex});
}

Future<List<_CourseOption>> _loadAnswerKeyGradeOptions() async {
  try {
    final rows = await DataManager.instance.loadAnswerKeyGrades();
    final out = <_CourseOption>[];
    for (final r in rows) {
      final key = (r['grade_key'] as String?)?.trim() ?? '';
      final label = (r['label'] as String?)?.trim() ?? '';
      if (key.isEmpty || label.isEmpty) continue;
      final ord = (r['order_index'] as num?)?.toInt() ?? 0;
      out.add(_CourseOption(key: key, label: label, orderIndex: ord));
    }
    out.sort((a, b) {
      final t = a.orderIndex.compareTo(b.orderIndex);
      if (t != 0) return t;
      return a.label.compareTo(b.label);
    });
    return out;
  } catch (_) {
    return <_CourseOption>[];
  }
}

Future<List<String>> _loadAnswerKeyGradeLabels() async {
  final options = await _loadAnswerKeyGradeOptions();
  return options.map((e) => e.label).toList();
}

bool _isRemoteUrl(String path) {
  return path.startsWith('http://') || path.startsWith('https://');
}

bool _isStorageBackedTextbookLink(String path) {
  return path.trim().toLowerCase().startsWith('storage://textbook/');
}

String _normalizeLocalPath(String path) {
  if (path.startsWith('file://')) {
    final uri = Uri.tryParse(path);
    if (uri != null) return uri.toFilePath();
  }
  return path;
}

ImageProvider? _coverImageProvider(String rawPath) {
  final path = rawPath.trim();
  if (path.isEmpty) return null;
  if (_isRemoteUrl(path)) return NetworkImage(path);
  final localPath = _normalizeLocalPath(path);
  final file = File(localPath);
  if (!file.existsSync()) return null;
  return FileImage(file);
}

const List<IconData> _gradeIconPack = [
  Icons.school,
  Icons.menu_book,
  Icons.bookmark,
  Icons.star,
  Icons.favorite,
  Icons.lightbulb,
  Icons.flag,
  Icons.language,
  Icons.calculate,
  Icons.science,
  Icons.psychology,
  Icons.code,
  Icons.draw,
  Icons.piano,
  Icons.sports_basketball,
  Icons.public,
  Icons.attach_file,
  Icons.folder,
  Icons.create,
  Icons.edit_note,
  Icons.auto_graph,
  Icons.palette,
  Icons.extension,
  Icons.history_edu,
];

class ResourcesPrintController extends ChangeNotifier {
  Future<void> Function()? _startPrintFlow;
  bool Function()? _isPrintPickMode;

  bool get isPrintPickMode => _isPrintPickMode?.call() ?? false;

  Future<void> startPrintFlow() async {
    final action = _startPrintFlow;
    if (action == null) return;
    await action();
  }

  void _attach({
    required Future<void> Function() startPrintFlow,
    required bool Function() isPrintPickMode,
  }) {
    _startPrintFlow = startPrintFlow;
    _isPrintPickMode = isPrintPickMode;
    notifyListeners();
  }

  void _detach({bool notify = true}) {
    _startPrintFlow = null;
    _isPrintPickMode = null;
    if (notify) notifyListeners();
  }

  void _notifyStateChanged() => notifyListeners();
}

class ResourcesScreen extends StatefulWidget {
  final ResourcesPrintController? printController;

  const ResourcesScreen({super.key, this.printController});

  @override
  State<ResourcesScreen> createState() => _ResourcesScreenState();
}

class _ResourcesScreenState extends State<ResourcesScreen> {
  static const List<String> _resourceTabLabels = ['교재', '시험', '기타'];

  int _customTabIndex = 0;
  TextbookExplorerController? _explorer;
  final TextbookExplorerFabOverlay _explorerFabOverlay =
      TextbookExplorerFabOverlay();
  final GlobalKey _dropdownButtonKey = GlobalKey();
  OverlayEntry? _dropdownOverlay;
  bool _isDropdownOpen = false;
  bool _resizeMode = false;
  bool _editMode = false;
  bool _printPickMode = false;
  final List<ScrollController> _gridScrollCtrls =
      List<ScrollController>.generate(3, (_) => ScrollController());

  final List<_ResourceFolder> _folders = [];
  final List<_ResourceFile> _files = [];

  // 학년 관리 상태
  final GlobalKey _gradeButtonKey = GlobalKey();
  final GlobalKey _gradePanelKey = GlobalKey();
  Rect? _gradePanelRect;
  OverlayEntry? _gradeOverlay;
  bool _isGradeMenuOpen = false;
  bool _isInlineActionMenuOpen = false; // 학년 항목 점세개 메뉴 토글 상태
  OverlayEntry? _inlineActionMenuEntry;
  bool _inlineActionInProgress = false;
  bool _isDialogOpen = false;
  final Map<String, LayerLink> _gradeItemLayerLinks = {};
  Offset? _lastPointerGlobal;
  List<String> _grades = [];
  Map<String, int> _gradeIconCodes = {};
  int _selectedGradeIndex = 0;
  final Map<String, String> _fileGradeLabels = <String, String>{};

  // 트리 레이아웃 상태
  String? _selectedFolderIdForTree; // null = 루트
  final Set<String> _expandedFolderIds = <String>{};
  Set<String> _favoriteFileIds = <String>{};
  String? _fileDropTargetFolderId;
  final Map<String, Future<bool>> _textbookCacheStatusFutures =
      <String, Future<bool>>{};

  final LearningProblemBankService _examPresetService =
      LearningProblemBankService();
  List<LearningProblemDocumentExportPreset> _examPresets =
      const <LearningProblemDocumentExportPreset>[];
  bool _examPresetsLoading = false;
  String? _examPresetsLoadedForFolderId;
  String? _examPresetOpeningId;
  final MockExamResourceService _mockExamService = MockExamResourceService();
  List<MockExamResourceCard> _mockExamCards = const <MockExamResourceCard>[];
  Map<String, LearningProblemDocumentExportPreset> _mockExamPresetByLinkKey =
      const <String, LearningProblemDocumentExportPreset>{};
  Map<String, List<int>> _mockExamMonthsByGrade = const <String, List<int>>{};
  String? _otherDocumentOpeningId;

  double _folderTreePanelWidth(BuildContext context) {
    return sharedFolderTreePanelWidthFor(context);
  }

  String get _currentCategory => _customTabIndex == 0
      ? 'textbook'
      : (_customTabIndex == 1 ? 'exam' : 'other');

  String _textbookCacheStatusKey({
    required String fileId,
    required String gradeLabel,
    required String kind,
  }) {
    return '$fileId#$gradeLabel#$kind';
  }

  Future<bool> _isTextbookPdfCached({
    required String fileId,
    required String gradeLabel,
    required String kind,
  }) {
    final key = _textbookCacheStatusKey(
      fileId: fileId,
      gradeLabel: gradeLabel,
      kind: kind,
    );
    return _textbookCacheStatusFutures.putIfAbsent(key, () async {
      final academyId = await TenantService.instance.getActiveAcademyId();
      if (academyId == null || academyId.trim().isEmpty) return false;
      return TextbookPdfService.instance.isCached(
        TextbookPdfRef(
          academyId: academyId,
          fileId: fileId,
          gradeLabel: gradeLabel,
          kind: kind,
        ),
      );
    });
  }

  void _invalidateTextbookCacheStatus({
    required String fileId,
    required String gradeLabel,
    required String kind,
  }) {
    _textbookCacheStatusFutures.remove(
      _textbookCacheStatusKey(
        fileId: fileId,
        gradeLabel: gradeLabel,
        kind: kind,
      ),
    );
    if (mounted) setState(() {});
  }

  List<_ResourceFolder> _childFoldersOf(String? parentId) {
    final list =
        _folders.where((f) => (f.parentId ?? '') == (parentId ?? '')).toList();
    if (_currentCategory == 'exam') {
      list.addAll(_mockMonthFoldersOf(parentId));
    }
    list.sort((a, b) {
      final ai = a.orderIndex ?? 1 << 20; // nulls last
      final bi = b.orderIndex ?? 1 << 20;
      if (ai != bi) return ai.compareTo(bi);
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  List<_ResourceFolder> _mockMonthFoldersOf(String? parentId) {
    if (parentId == null) return const <_ResourceFolder>[];
    final selection = parseExamFolderSelection(parentId);
    if (selection == null || !selection.isMock || selection.month != null) {
      return const <_ResourceFolder>[];
    }
    final months = _mockExamMonthsByGrade[selection.gradeKey] ?? const <int>[];
    return [
      for (final month in months)
        _ResourceFolder(
          id: mockExamMonthFolderId(selection.gradeKey, month),
          name: '$month월',
          color: null,
          description: '',
          position: Offset.zero,
          size: _defaultFolderSize,
          shape: 'rect',
          parentId: parentId,
          orderIndex: month,
        ),
    ];
  }

  bool _acceptsResourceFileDrop(String folderId) {
    return parseExamFolderSelection(folderId)?.month == null;
  }

  List<_ResourceFile> _childFilesOf(String? parentId) {
    if (parentId == '__FAVORITES__') {
      final favs =
          _files.where((fi) => _favoriteFileIds.contains(fi.id)).toList();
      favs.sort((a, b) {
        final ai = a.orderIndex ?? 1 << 20;
        final bi = b.orderIndex ?? 1 << 20;
        if (ai != bi) return ai.compareTo(bi);
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
      return favs;
    }
    final list =
        _files.where((fi) => (fi.parentId ?? '') == (parentId ?? '')).toList();
    list.sort((a, b) {
      final ai = a.orderIndex ?? 1 << 20;
      final bi = b.orderIndex ?? 1 << 20;
      if (ai != bi) return ai.compareTo(bi);
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  static const Size _defaultFolderSize = Size(220, 120);
  static const List<String> kFolderShapes = ['rect', 'parallelogram', 'pill'];
  String _addType = '폴더';

  Rect _rectOfFolder(_ResourceFolder f) =>
      Rect.fromLTWH(f.position.dx, f.position.dy, f.size.width, f.size.height);

  bool _isOverlapping(String id, Rect candidate) {
    for (final other in _folders) {
      if (other.id == id) continue;
      if (candidate.overlaps(_rectOfFolder(other))) return true;
    }
    return false;
  }

  // 아래 전역 함수 정의를 제거하기 위해 클래스 내부로 이동시킨 동일 시그니처

  Offset _clampPosition(Offset pos, Size size, Size canvasSize) {
    final maxX = (canvasSize.width - size.width).clamp(0.0, double.infinity);
    final maxY = (canvasSize.height - size.height).clamp(0.0, double.infinity);
    return Offset(
      pos.dx.clamp(0.0, maxX),
      pos.dy.clamp(0.0, maxY),
    );
  }

  Future<T?> _showOneDialog<T>(
      {required WidgetBuilder builder, bool barrierDismissible = true}) async {
    _isDialogOpen = true;
    try {
      return await showDialog<T>(
        context: context,
        useRootNavigator: true,
        barrierDismissible: barrierDismissible,
        builder: builder,
      );
    } finally {
      _isDialogOpen = false;
    }
  }

  void _showDropdownMenu() {
    final RenderBox buttonRenderBox =
        _dropdownButtonKey.currentContext!.findRenderObject() as RenderBox;
    final Offset buttonPosition = buttonRenderBox.localToGlobal(Offset.zero);
    final Size buttonSize = buttonRenderBox.size;
    _dropdownOverlay = OverlayEntry(
      builder: (context) {
        return Positioned(
          left: buttonPosition.dx,
          top: buttonPosition.dy - 8 - 80, // 버튼 위쪽 살짝
          child: Material(
            color: Colors.transparent,
            child: Container(
              width: 160,
              decoration: BoxDecoration(
                color: const Color(0xFF2A2A2A),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFF2A2A2A), width: 1),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.18),
                    blurRadius: 16,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _DropdownMenuHoverItem(
                    label: '폴더',
                    selected: _addType == '폴더',
                    onTap: () async {
                      _removeDropdownMenu();
                      setState(() => _addType = '폴더');
                    },
                  ),
                  _DropdownMenuHoverItem(
                    label: '파일',
                    selected: _addType == '파일',
                    onTap: () async {
                      _removeDropdownMenu();
                      setState(() => _addType = '파일');
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    Overlay.of(context).insert(_dropdownOverlay!);
    setState(() => _isDropdownOpen = true);
  }

  void _removeDropdownMenu() {
    _dropdownOverlay?.remove();
    _dropdownOverlay = null;
    if (mounted) {
      setState(() => _isDropdownOpen = false);
    }
  }

  Future<void> _openCoursePicker() async {
    await _ensureGradesLoaded();
    if (!mounted) return;
    if (_grades.isEmpty) {
      showAppSnackBar(context, '과정이 없습니다. 오른쪽 슬라이드에서 과정을 먼저 추가하세요.');
      return;
    }
    final selected = await showDialog<int>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: context.yggSurfaceBase,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          title: const Text('과정 선택',
              style: TextStyle(color: _rsText, fontWeight: FontWeight.w900)),
          content: SizedBox(
            width: 360,
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: _grades.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final name = _grades[index];
                final selected = index == _selectedGradeIndex;
                return Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () => Navigator.of(context).pop(index),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: _rsPanelBg,
                        borderRadius: BorderRadius.circular(12),
                        border:
                            Border.all(color: selected ? _rsAccent : _rsBorder),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.school, color: _rsTextSub, size: 18),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              name,
                              style: const TextStyle(
                                  color: _rsText,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w900),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (selected)
                            const Icon(Icons.check, color: _rsAccent, size: 18),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('닫기', style: TextStyle(color: _rsTextSub)),
            ),
          ],
        );
      },
    );
    if (selected != null && mounted) {
      setState(() => _selectedGradeIndex = selected);
    }
  }

  Future<void> _ensureGradesLoaded() async {
    try {
      final list = await _loadAnswerKeyGradeLabels();
      _grades = list;
      _selectedGradeIndex = _grades.isEmpty
          ? 0
          : _selectedGradeIndex.clamp(0, _grades.length - 1);
    } catch (_) {
      _grades = [];
      _selectedGradeIndex = 0;
    }
    if (mounted) setState(() {});
  }

  static const String _printTempPrefix = 'res_print_';

  Future<void> _openPrintDialogForPath(
    String path, {
    bool skipRawTcpFirst = false,
    String preferredPaperSize = '',
    String debugSource = 'resources.book_print',
  }) async {
    await PrintRoutingService.instance.printFile(
      path: path,
      channel: PrintRoutingChannel.general,
      debugSource: debugSource,
      preferredPaperSize: preferredPaperSize,
      skipRawTcpFirst: skipRawTcpFirst,
    );
  }

  List<int> _parsePageRange(String input, int pageCount) {
    final cleaned = input.trim();
    if (cleaned.isEmpty) {
      return List<int>.generate(pageCount, (i) => i);
    }
    final normalized = cleaned
        .replaceAll(RegExp(r'\\s+'), '')
        .replaceAll('~', '-')
        .replaceAll('–', '-')
        .replaceAll('—', '-');
    final tokens = normalized.split(',');
    final seen = <int>{};
    final out = <int>[];
    for (final raw in tokens) {
      if (raw.isEmpty) continue;
      if (raw.contains('-')) {
        final parts = raw.split('-');
        if (parts.length != 2) continue;
        final start = int.tryParse(parts[0]);
        final end = int.tryParse(parts[1]);
        if (start == null || end == null) continue;
        var a = start;
        var b = end;
        if (a > b) {
          final tmp = a;
          a = b;
          b = tmp;
        }
        a = a.clamp(1, pageCount);
        b = b.clamp(1, pageCount);
        for (int i = a; i <= b; i++) {
          final idx = i - 1;
          if (seen.add(idx)) out.add(idx);
        }
      } else {
        final v = int.tryParse(raw);
        if (v == null) continue;
        if (v < 1 || v > pageCount) continue;
        final idx = v - 1;
        if (seen.add(idx)) out.add(idx);
      }
    }
    return out;
  }

  Future<String?> _buildPdfForPrintRange({
    required String inputPath,
    required String pageRange,
  }) async {
    final inPath = inputPath.trim();
    if (inPath.isEmpty) return null;
    if (!inPath.toLowerCase().endsWith('.pdf')) return null;
    final srcBytes = await File(inPath).readAsBytes();
    final src = sf.PdfDocument(inputBytes: srcBytes);
    final dst = sf.PdfDocument();
    try {
      try {
        dst.pageSettings.margins.all = 0;
      } catch (_) {}
      final pageCount = src.pages.count;
      final indices = _parsePageRange(pageRange, pageCount);
      if (indices.isEmpty) return null;
      for (final i in indices) {
        if (i < 0 || i >= pageCount) continue;
        final srcPage = src.pages[i];
        final srcSize = srcPage.size;
        try {
          dst.pageSettings.size = srcSize;
          dst.pageSettings.margins.all = 0;
        } catch (_) {}
        final tmpl = srcPage.createTemplate();
        final newPage = dst.pages.add();
        final tw = srcSize.width;
        final th = srcSize.height;
        final sw = srcSize.width;
        final sh = srcSize.height;
        if (tw <= 0 || th <= 0 || sw <= 0 || sh <= 0) {
          try {
            newPage.graphics.drawPdfTemplate(tmpl, const Offset(0, 0));
          } catch (_) {
            newPage.graphics.drawPdfTemplate(tmpl, const Offset(0, 0));
          }
          continue;
        }
        // 왜곡 채움(stretch): 가로/세로를 독립 스케일로 늘려 페이지를 꽉 채움
        final scaleX = tw / sw;
        final scaleY = th / sh;
        final w = sw * scaleX;
        final h = sh * scaleY;
        try {
          newPage.graphics
              .drawPdfTemplate(tmpl, const Offset(0, 0), Size(w, h));
        } catch (_) {
          newPage.graphics.drawPdfTemplate(tmpl, const Offset(0, 0));
        }
      }
      final outBytes = await dst.save();
      final dir = await getTemporaryDirectory();
      final outPath = p.join(
        dir.path,
        '${_printTempPrefix}${DateTime.now().millisecondsSinceEpoch}.pdf',
      );
      await File(outPath).writeAsBytes(outBytes, flush: true);
      return outPath;
    } finally {
      src.dispose();
      dst.dispose();
    }
  }

  void _scheduleTempDelete(String path) {
    Future<void>.delayed(const Duration(minutes: 10), () async {
      try {
        final f = File(path);
        if (await f.exists()) {
          await f.delete();
        }
      } catch (_) {}
    });
  }

  Future<void> _runWithPrintProgressDialog({
    required Future<void> Function(ValueNotifier<String> progressText) run,
  }) async {
    if (!mounted) return;
    final progressText = ValueNotifier<String>('인쇄 파일을 준비하는 중입니다...');
    final dialogContextCompleter = Completer<BuildContext>();

    unawaited(
      showDialog<void>(
        context: context,
        useRootNavigator: true,
        barrierDismissible: false,
        builder: (dialogContext) {
          if (!dialogContextCompleter.isCompleted) {
            dialogContextCompleter.complete(dialogContext);
          }
          return PopScope(
            canPop: false,
            child: AlertDialog(
              backgroundColor: context.yggSurfaceBase,
              contentPadding: const EdgeInsets.fromLTRB(24, 22, 24, 22),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: _rsBorder),
              ),
              content: SizedBox(
                width: 360,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const YggLoadingIndicator(),
                    const SizedBox(width: 14),
                    Expanded(
                      child: ValueListenableBuilder<String>(
                        valueListenable: progressText,
                        builder: (context, text, _) {
                          return SizedBox(
                            height: 24,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                text,
                                style: const TextStyle(
                                  color: _rsText,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );

    BuildContext? dialogContext;
    try {
      dialogContext = await dialogContextCompleter.future;
      await run(progressText);
    } finally {
      if (dialogContext != null && dialogContext.mounted) {
        Navigator.of(dialogContext, rootNavigator: true).pop();
      }
      progressText.dispose();
    }
  }

  Future<void> _printBookRange(
    _ResourceFile file,
    String range, {
    ValueNotifier<String>? progressText,
  }) async {
    final grade = _effectiveGradeLabelForFile(file);
    if (grade == null || grade.isEmpty) {
      if (!mounted) return;
      showAppSnackBar(context, '과정이 없습니다.');
      return;
    }
    final raw = file.linksByGrade['${grade}#body']?.trim() ?? '';
    if (raw.isEmpty) {
      if (!mounted) return;
      showAppSnackBar(context, '해당 과정에 본문 링크가 없습니다.');
      return;
    }
    if (raw.startsWith('http://') || raw.startsWith('https://')) {
      if (!mounted) return;
      showAppSnackBar(context, 'URL 인쇄는 지원하지 않습니다. 파일 경로를 사용하세요.');
      return;
    }
    final isPdf = raw.toLowerCase().endsWith('.pdf');
    final trimmedRange = range.trim();
    if (trimmedRange.isNotEmpty && !isPdf) {
      if (!mounted) return;
      showAppSnackBar(context, '페이지 범위는 PDF에서만 지원합니다.');
      return;
    }
    String pathToPrint = raw;
    if (isPdf && trimmedRange.isNotEmpty) {
      progressText?.value = '선택한 페이지를 인쇄 파일로 만드는 중입니다...';
      final out = await _buildPdfForPrintRange(
        inputPath: raw,
        pageRange: trimmedRange,
      );
      if (out == null || out.isEmpty) {
        if (!mounted) return;
        showAppSnackBar(context, '페이지 범위를 확인하세요. (예: 10-15, 20)');
        return;
      }
      pathToPrint = out;
      _scheduleTempDelete(pathToPrint);
    }
    progressText?.value = '프린터로 전송 중입니다...';
    await _openPrintDialogForPath(pathToPrint);
  }

  String _pdfPageRangeText(Iterable<int> pages) {
    final sorted = pages.where((page) => page > 0).toSet().toList()..sort();
    if (sorted.isEmpty) return '';
    final chunks = <String>[];
    var start = sorted.first;
    var prev = sorted.first;
    for (var i = 1; i < sorted.length; i++) {
      final cur = sorted[i];
      if (cur == prev + 1) {
        prev = cur;
        continue;
      }
      chunks.add(start == prev ? '$start' : '$start-$prev');
      start = cur;
      prev = cur;
    }
    chunks.add(start == prev ? '$start' : '$start-$prev');
    return chunks.join(',');
  }

  Future<String?> _localTextbookPdfPath({
    required _ResourceFile file,
    required String grade,
    required String kind,
    required void Function(String message) onProgress,
  }) async {
    final raw = file.linksByGrade['$grade#$kind']?.trim() ?? '';
    final lower = raw.toLowerCase();
    final looksLocal = raw.isNotEmpty &&
        !lower.startsWith('http://') &&
        !lower.startsWith('https://') &&
        !lower.startsWith('storage:');
    if (looksLocal && lower.endsWith('.pdf') && await File(raw).exists()) {
      return raw;
    }
    final academyId = await TenantService.instance.getActiveAcademyId();
    if (academyId == null || academyId.trim().isEmpty) return null;
    onProgress('PDF를 준비하는 중입니다...');
    final source = await TextbookPdfService.instance.resolve(
      TextbookPdfRef(
        academyId: academyId,
        fileId: file.id,
        gradeLabel: grade,
        kind: kind,
      ),
    );
    final path = source.localPath?.trim() ?? '';
    if (path.isNotEmpty && await File(path).exists()) return path;
    return null;
  }

  Future<void> _printOriginalTextbookPart({
    required _ResourceFile file,
    required String grade,
    required String kind,
    required String label,
    required List<int> rawPages,
    required PrintDuplexMode duplexMode,
    required ValueNotifier<String> progressText,
  }) async {
    if (rawPages.isEmpty) {
      throw StateError('$label PDF에서 인쇄할 페이지를 찾지 못했습니다.');
    }
    progressText.value = '$label PDF를 준비하는 중입니다...';
    final sourcePath = await _localTextbookPdfPath(
      file: file,
      grade: grade,
      kind: kind,
      onProgress: (message) => progressText.value = '$label $message',
    );
    if (sourcePath == null || sourcePath.isEmpty) {
      throw StateError('$label PDF를 찾지 못했습니다.');
    }
    final out = await _buildPdfForPrintRange(
      inputPath: sourcePath,
      pageRange: _pdfPageRangeText(rawPages),
    );
    if (out == null || out.isEmpty) {
      throw StateError('$label 페이지 범위를 확인하세요.');
    }
    _scheduleTempDelete(out);
    progressText.value = '$label을 프린터로 전송 중입니다...';
    final sent = await PrintRoutingService.instance.printFile(
      path: out,
      channel: PrintRoutingChannel.general,
      debugSource: 'resources.textbook_$kind',
      duplexMode: duplexMode,
      skipRawTcpFirst: true,
    );
    if (!sent) {
      throw StateError('$label 인쇄 요청을 프린터로 넘기지 못했습니다.');
    }
  }

  Future<void> _printOriginalTextbook({
    required _ResourceFile file,
    required String grade,
    required TextbookOriginalPrintRequest request,
    required ValueNotifier<String> progressText,
  }) async {
    await _printOriginalTextbookPart(
      file: file,
      grade: grade,
      kind: 'body',
      label: '본문',
      rawPages: request.bodyRawPages,
      duplexMode: request.duplexMode,
      progressText: progressText,
    );
    if (!request.includeAnswer && !request.includeSolution) return;
    progressText.value = '정답·해설 페이지를 찾는 중입니다...';
    final companion =
        await ResourceService.instance.loadTextbookCompanionPdfPages(
      bookId: file.id,
      gradeLabel: grade,
      bodyRawPages: request.bodyRawPages,
    );
    final notes = <String>[];
    if (request.includeAnswer) {
      if (companion.answerRawPages.isEmpty) {
        notes.add('고른 페이지에서 정답 PDF 페이지를 찾지 못했습니다.');
      } else {
        await _printOriginalTextbookPart(
          file: file,
          grade: grade,
          kind: 'ans',
          label: '정답',
          rawPages: companion.answerRawPages,
          duplexMode: request.duplexMode,
          progressText: progressText,
        );
      }
    }
    if (request.includeSolution) {
      if (companion.solutionRawPages.isEmpty) {
        notes.add('고른 페이지에서 해설 PDF 페이지를 찾지 못했습니다.');
      } else {
        await _printOriginalTextbookPart(
          file: file,
          grade: grade,
          kind: 'sol',
          label: '해설',
          rawPages: companion.solutionRawPages,
          duplexMode: request.duplexMode,
          progressText: progressText,
        );
      }
    }
    if (notes.isNotEmpty) {
      throw StateError(notes.join(' '));
    }
  }

  void _setResourcePrintPickMode(bool value) {
    if (_printPickMode == value) return;
    if (!mounted) {
      _printPickMode = value;
      widget.printController?._notifyStateChanged();
      return;
    }
    setState(() => _printPickMode = value);
    widget.printController?._notifyStateChanged();
  }

  Future<void> _openHeaderPrintFlow() async {
    if (_printPickMode) {
      _setResourcePrintPickMode(false);
      return;
    }
    if (_currentCategory == 'exam') {
      final selection = parseExamFolderSelection(_selectedFolderIdForTree);
      if (selection == null) {
        showAppSnackBar(context, '인쇄할 시험 폴더를 선택하세요.');
        return;
      }
      final hasCards = selection.isMock
          ? _mockExamCards.isNotEmpty
          : _examPresets.isNotEmpty;
      if (_examPresetsLoading) {
        showAppSnackBar(context, '시험 목록을 불러오는 중입니다.');
        return;
      }
      if (!hasCards) {
        showAppSnackBar(context, '인쇄할 시험이 없습니다.');
        return;
      }
      _setResourcePrintPickMode(true);
      return;
    }
    if (_currentCategory != 'textbook') {
      if (!mounted) return;
      showAppSnackBar(context, '교재와 시험 탭에서만 인쇄를 지원합니다.');
      return;
    }
    await _ensureGradesLoaded();
    if (!mounted) return;
    if (_grades.isEmpty) {
      showAppSnackBar(context, '과정이 없습니다. 오른쪽 슬라이드에서 과정을 먼저 추가하세요.');
      return;
    }
    final files = _childFilesOf(_selectedFolderIdForTree);
    if (files.isEmpty) {
      showAppSnackBar(context, '인쇄할 파일이 없습니다.');
      return;
    }
    final anyPrintable = files.any((f) {
      final grade = _effectiveGradeLabelForFile(f);
      final body =
          grade == null ? '' : (f.linksByGrade['$grade#body']?.trim() ?? '');
      return body.isNotEmpty;
    });
    if (!anyPrintable) {
      showAppSnackBar(context, '인쇄 가능한 본문 링크가 없습니다.');
      return;
    }
    _setResourcePrintPickMode(true);
  }

  Future<void> _handlePrintPick(_ResourceFile file) async {
    if (!_printPickMode) return;
    final grade = _effectiveGradeLabelForFile(file);
    final body =
        grade == null ? '' : (file.linksByGrade['$grade#body']?.trim() ?? '');
    if (grade == null || grade.isEmpty) {
      if (!mounted) return;
      showAppSnackBar(context, '과정이 없습니다.');
      return;
    }
    if (body.isEmpty) {
      if (!mounted) return;
      showAppSnackBar(context, '해당 과정에 본문 링크가 없습니다.');
      return;
    }
    var academyId = '';
    try {
      academyId = await TenantService.instance.getActiveAcademyId() ?? '';
    } catch (_) {}
    if (!mounted) return;
    final request = await showDialog<TextbookOriginalPrintRequest>(
      context: context,
      barrierColor: Colors.black54,
      builder: (ctx) => TextbookOriginalPrintDialog(
        academyId: academyId,
        bookId: file.id,
        gradeLabel: grade,
        bookTitle: file.name,
      ),
    );
    if (request == null || !mounted) return;
    try {
      await _runWithPrintProgressDialog(
        run: (progressText) async {
          await _printOriginalTextbook(
            file: file,
            grade: grade,
            request: request,
            progressText: progressText,
          );
        },
      );
    } on StateError catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, e.message);
    } catch (_) {
      if (!mounted) return;
      showAppSnackBar(context, '인쇄 요청 중 오류가 발생했습니다.');
    }
  }

  Future<ExamPrintSelection?> _pickExamPrintPaper({
    required String documentTitle,
    required ExamPrintPaper initial,
    bool showAnswerOptions = false,
    bool extractedAnswers = false,
  }) {
    return showDialog<ExamPrintSelection>(
      context: context,
      barrierColor: Colors.black54,
      builder: (ctx) => ExamPrintPaperDialog(
        documentTitle: documentTitle,
        initial: initial,
        showAnswerOptions: showAnswerOptions,
        extractedAnswers: extractedAnswers,
      ),
    );
  }

  Future<void> _sendExamPdf({
    required String path,
    required String paperSize,
    required PrintDuplexMode duplexMode,
    required String debugSource,
    required ValueNotifier<String> progressText,
  }) async {
    progressText.value = '선택한 용지에 맞추는 중입니다...';
    final fitted = await ExamResourcePrint().fitPdfToPaper(
      inputPath: path,
      paperSize: paperSize,
    );
    if (fitted != path) _scheduleTempDelete(fitted);
    progressText.value = '$paperSize 용지로 프린터에 전송 중입니다...';
    final sent = await PrintRoutingService.instance.printFile(
      path: fitted,
      channel: PrintRoutingChannel.general,
      debugSource: debugSource,
      preferredPaperSize: paperSize,
      duplexMode: duplexMode,
    );
    if (!sent) {
      throw StateError('인쇄 요청을 프린터로 넘기지 못했습니다.');
    }
  }

  Future<void> _handleExamPresetPrint(
    LearningProblemDocumentExportPreset preset,
  ) async {
    if (!_printPickMode) return;
    final paper = await _pickExamPrintPaper(
      documentTitle: preset.displayName,
      initial: examPrintPaperDefault(mockExam: false),
    );
    if (paper == null || !mounted) return;
    try {
      await _runWithPrintProgressDialog(
        run: (progressText) async {
          final prepared = await ExamResourcePrint().preparePresetPdf(
            preset: preset,
            onProgress: (message) => progressText.value = message,
          );
          _scheduleTempDelete(prepared.path);
          await _sendExamPdf(
            path: prepared.path,
            paperSize: paper.paper.label,
            duplexMode: paper.duplexMode,
            debugSource: 'resources.exam_preset',
            progressText: progressText,
          );
        },
      );
    } on StateError catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, e.message);
    } catch (_) {
      if (!mounted) return;
      showAppSnackBar(context, '인쇄 요청 중 오류가 발생했습니다.');
    }
  }

  Future<void> _handleMockExamPrint(MockExamResourceCard card) async {
    if (!_printPickMode) return;
    final preset = _mockExamPresetByLinkKey[card.presetLinkKey];
    if (preset != null) {
      await _handleMockExamPresetPrint(card, preset);
      return;
    }
    final title =
        card.line2.trim().isEmpty ? card.line1 : '${card.line1} ${card.line2}';
    final paper = await _pickExamPrintPaper(
      documentTitle: title,
      initial: examPrintPaperDefault(mockExam: true),
      showAnswerOptions: true,
    );
    if (paper == null || !mounted) return;
    try {
      await _runWithPrintProgressDialog(
        run: (progressText) async {
          final path = await ExamResourcePrint().prepareMockExamOriginalPdf(
            card: card,
            onProgress: (message) => progressText.value = message,
          );
          _scheduleTempDelete(path);
          await _sendExamPdf(
            path: path,
            paperSize: paper.paper.label,
            duplexMode: paper.duplexMode,
            debugSource: 'resources.exam_mock_original',
            progressText: progressText,
          );
          if (!paper.includeAnswer && !paper.includeSolution) return;
          final solution = await ExamResourcePrint().prepareMockExamSolutionPdf(
            card: card,
            onProgress: (message) => progressText.value = message,
          );
          if (solution == null || solution.isEmpty) {
            throw StateError('정답·해설 원본 PDF가 없습니다.');
          }
          _scheduleTempDelete(solution);
          await _sendExamPdf(
            path: solution,
            paperSize: 'A4',
            duplexMode: paper.duplexMode,
            debugSource: 'resources.exam_mock_solution',
            progressText: progressText,
          );
        },
      );
    } on StateError catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, e.message);
    } catch (_) {
      if (!mounted) return;
      showAppSnackBar(context, '인쇄 요청 중 오류가 발생했습니다.');
    }
  }

  Future<void> _handleMockExamPresetPrint(
    MockExamResourceCard card,
    LearningProblemDocumentExportPreset preset,
  ) async {
    final title =
        card.line2.trim().isEmpty ? card.line1 : '${card.line1} ${card.line2}';
    final paper = await _pickExamPrintPaper(
      documentTitle: title,
      initial: examPrintPaperDefault(mockExam: true),
      showAnswerOptions: true,
      extractedAnswers: true,
    );
    if (paper == null || !mounted) return;
    try {
      await _runWithPrintProgressDialog(
        run: (progressText) async {
          final prepared = await ExamResourcePrint().preparePresetPdf(
            preset: preset,
            includeAnswerSheet: paper.includeAnswer,
            includeExplanation: paper.includeSolution,
            onProgress: (message) => progressText.value = message,
          );
          _scheduleTempDelete(prepared.path);
          await _sendExamPdf(
            path: prepared.path,
            paperSize: paper.paper.label,
            duplexMode: paper.duplexMode,
            debugSource: 'resources.exam_mock_preset',
            progressText: progressText,
          );
        },
      );
    } on StateError catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, e.message);
    } catch (_) {
      if (!mounted) return;
      showAppSnackBar(context, '인쇄 요청 중 오류가 발생했습니다.');
    }
  }

  List<String> _linkedGradeLabelsForFile(_ResourceFile file) {
    if (_currentCategory == 'other') return <String>[];
    final linked = <String>[];
    final seen = <String>{};
    for (final g in _grades) {
      final body = file.linksByGrade['$g#body']?.trim() ?? '';
      final ans = file.linksByGrade['$g#ans']?.trim() ?? '';
      final sol = file.linksByGrade['$g#sol']?.trim() ?? '';
      if ((body.isNotEmpty || ans.isNotEmpty || sol.isNotEmpty) &&
          seen.add(g)) {
        linked.add(g);
      }
    }
    for (final entry in file.linksByGrade.entries) {
      if (entry.value.trim().isEmpty) continue;
      final key = entry.key.trim();
      final sep = key.indexOf('#');
      if (sep <= 0) continue;
      final grade = key.substring(0, sep).trim();
      final kind = key.substring(sep + 1).trim();
      if (grade.isEmpty || !const {'body', 'ans', 'sol'}.contains(kind)) {
        continue;
      }
      if (seen.add(grade)) linked.add(grade);
    }
    return linked;
  }

  String? _defaultGradeLabel() {
    if (_grades.isEmpty) return null;
    final idx = _selectedGradeIndex.clamp(0, _grades.length - 1);
    return _grades[idx];
  }

  String? _effectiveGradeLabelForFile(_ResourceFile file) {
    if (_currentCategory == 'other') return null;
    final linked = _linkedGradeLabelsForFile(file);
    final fallback = _fileGradeLabels[file.id] ?? _defaultGradeLabel();
    if (linked.isEmpty) return fallback;
    if (fallback != null && linked.contains(fallback)) return fallback;
    return linked.first;
  }

  void _changeFileGradeByDelta(_ResourceFile file, int delta) {
    if (_currentCategory == 'other') return;
    final linked = _linkedGradeLabelsForFile(file);
    if (linked.isEmpty) return;
    final current = _effectiveGradeLabelForFile(file) ?? linked.first;
    var pos = linked.indexOf(current);
    if (pos == -1) pos = 0;
    final nextPos = (pos + delta).clamp(0, linked.length - 1) as int;
    final nextLabel = linked[nextPos];
    if (nextLabel == current) return;
    setState(() => _fileGradeLabels[file.id] = nextLabel);
  }

  TextbookDragPayload? _buildTextbookDragPayload(_ResourceFile file) {
    if (_currentCategory != 'textbook') return null;
    final gradeLabel =
        (_effectiveGradeLabelForFile(file) ?? file.primaryGrade ?? '').trim();
    return TextbookDragPayload(
      bookId: file.id,
      bookName: file.name,
      gradeLabel: gradeLabel,
    );
  }

  void _setActiveTextbookDragPayload(_ResourceFile file) {
    activeTextbookDragPayload.value = _buildTextbookDragPayload(file);
    isTextbookDraggingOverLeftSideSheet.value = false;
  }

  void _clearActiveTextbookDragPayload() {
    activeTextbookDragPayload.value = null;
    isTextbookDraggingOverLeftSideSheet.value = false;
  }

  void _setActiveExamPresetDragPayload(
      LearningProblemDocumentExportPreset preset) {
    activeExamPresetDragPayload.value = ExamPresetDragPayload(preset: preset);
    isExamPresetDraggingOverLeftSideSheet.value = false;
  }

  void _clearActiveExamPresetDragPayload() {
    activeExamPresetDragPayload.value = null;
    isExamPresetDraggingOverLeftSideSheet.value = false;
  }

  Widget _buildCompactExamPresetDragFeedback(
    LearningProblemDocumentExportPreset preset, {
    required double maxWidth,
  }) {
    final parsed = parsedNaesinLinkOfPreset(preset);
    final double width = math.min(maxWidth * 0.7, 188.0);
    final line1 =
        parsed == null ? preset.displayName : examPresetCardLine1(parsed);
    final line2 = parsed == null ? '' : examPresetCardLine2(parsed);
    return Container(
      width: width,
      height: 54,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFF141E22),
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.28),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          const Icon(
            Icons.picture_as_pdf_outlined,
            size: 17,
            color: Color(0xFF7FB8D8),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line1,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _rsText,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (line2.isNotEmpty)
                  Text(
                    line2,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: _rsTextSub,
                      fontSize: 11.2,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExamPresetDragCell({
    required LearningProblemDocumentExportPreset preset,
    required double gridCardWidth,
    required double gridCardHeight,
    required bool busy,
    required VoidCallback onTap,
    VoidCallback? onOriginalTap,
    required bool printPick,
  }) {
    final card = ExamPresetCard(
      preset: preset,
      busy: busy,
      printPick: printPick,
      onTap: onTap,
      onOriginalTap: onOriginalTap,
    );
    if (busy || printPick) return card;

    Widget buildFeedbackContent({required bool compact}) {
      if (compact) {
        return Align(
          alignment: Alignment.topLeft,
          child: _buildCompactExamPresetDragFeedback(
            preset,
            maxWidth: gridCardWidth,
          ),
        );
      }
      return card;
    }

    return LongPressDraggable<ExamPresetDragPayload>(
      data: ExamPresetDragPayload(preset: preset),
      hapticFeedbackOnStart: true,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      onDragStarted: () => _setActiveExamPresetDragPayload(preset),
      onDragEnd: (_) => _clearActiveExamPresetDragPayload(),
      onDraggableCanceled: (_, __) => _clearActiveExamPresetDragPayload(),
      feedback: Material(
        color: Colors.transparent,
        child: Opacity(
          opacity: 0.9,
          child: SizedBox(
            width: gridCardWidth,
            height: gridCardHeight,
            child: ValueListenableBuilder<bool>(
              valueListenable: isExamPresetDraggingOverLeftSideSheet,
              builder: (context, hoveringSideSheet, _) {
                final payload = activeExamPresetDragPayload.value;
                final compact = hoveringSideSheet &&
                    payload != null &&
                    payload.preset.id == preset.id;
                return buildFeedbackContent(compact: compact);
              },
            ),
          ),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.35, child: card),
      child: card,
    );
  }

  Widget _buildCompactTextbookDragFeedback(
    _ResourceFile file, {
    required double maxWidth,
  }) {
    final double width = math.min(maxWidth * 0.7, 188.0);
    final String grade =
        (_effectiveGradeLabelForFile(file) ?? file.primaryGrade ?? '-').trim();
    return Container(
      width: width,
      height: 54,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFF141E22),
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.28),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          Icon(
            file.icon ?? Icons.menu_book_rounded,
            size: 17,
            color: const Color(0xFF8FD0B5),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: LatexTextRenderer(
              file.name,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: _rsText,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            grade.isEmpty ? '-' : grade,
            style: const TextStyle(
              color: _rsTextSub,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _persistFileOrderForParent(String? parentId) async {
    if (parentId == '__FAVORITES__') return;
    final ordered = _childFilesOf(parentId);
    final orderRows = <Map<String, dynamic>>[];
    for (int i = 0; i < ordered.length; i++) {
      final file = ordered[i];
      final gIdx = _files.indexWhere((x) => x.id == file.id);
      if (gIdx != -1 && _files[gIdx].orderIndex != i) {
        _files[gIdx] = _files[gIdx].copyWith(orderIndex: i);
      }
      orderRows.add({
        'file_id': file.id,
        'order_index': i,
      });
    }
    await DataManager.instance.saveResourceFileOrders(
      scopeType: 'resources',
      category: _currentCategory,
      parentId: parentId,
      rows: orderRows,
    );
  }

  Future<void> _loadGradeIcons() async {
    try {
      final map = await DataManager.instance.getResourceGradeIcons();
      if (mounted) setState(() => _gradeIconCodes = Map<String, int>.from(map));
    } catch (_) {
      if (mounted) setState(() => _gradeIconCodes = {});
    }
  }

  void _openGradeMenu() {
    if (_isGradeMenuOpen) return;
    final box =
        _gradeButtonKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final pos = box.localToGlobal(Offset.zero);
    final size = box.size;
    final overlayLeft = pos.dx;
    final overlayTop = pos.dy + size.height + 6;
    // ignore: avoid_print
    print(
        '[GRADE][overlay-open] left=$overlayLeft top=$overlayTop button=(${pos.dx}, ${pos.dy}) size=(${size.width}, ${size.height})');
    _gradeOverlay = OverlayEntry(
      builder: (context) {
        final overlayRB =
            Overlay.of(context).context.findRenderObject() as RenderBox?;
        if (overlayRB != null) {
          // ignore: avoid_print
          print('[GRADE][overlay-builder] overlaySize=${overlayRB.size}');
        }
        return Stack(children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: _closeGradeMenu,
            ),
          ),
          Positioned(
            left: overlayLeft,
            top: overlayTop,
            child: Material(
              color: Colors.transparent,
              child: Container(
                key: _gradePanelKey,
                width: 252,
                constraints: const BoxConstraints(maxHeight: 360),
                decoration: BoxDecoration(
                  color: const Color(0xFF2A2A2A),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white10, width: 1),
                  boxShadow: [
                    BoxShadow(
                        color: Colors.black.withOpacity(0.25),
                        blurRadius: 18,
                        offset: const Offset(0, 8))
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      child: Row(
                        children: [
                          const Text('과정',
                              style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15)),
                          const Spacer(),
                          IconButton(
                            tooltip: '추가',
                            onPressed: () async {
                              if (_isGradeMenuOpen) {
                                // ignore: avoid_print
                                print('[GRADE] + 버튼: 먼저 오버레이 닫기');
                                _closeGradeMenu();
                              }
                              final result =
                                  await _showOneDialog<Map<String, dynamic>>(
                                barrierDismissible: true,
                                builder: (ctx) {
                                  final controller =
                                      ImeAwareTextEditingController();
                                  final icons = <IconData>[
                                    Icons.school,
                                    Icons.menu_book,
                                    Icons.bookmark,
                                    Icons.star,
                                    Icons.favorite,
                                    Icons.lightbulb,
                                    Icons.flag,
                                    Icons.language,
                                    Icons.calculate,
                                    Icons.science,
                                    Icons.psychology,
                                    Icons.code,
                                    Icons.draw,
                                    Icons.piano,
                                    Icons.sports_basketball,
                                    Icons.public,
                                    Icons.attach_file,
                                    Icons.folder,
                                    Icons.create,
                                    Icons.edit_note,
                                  ];
                                  int selectedIconIndex = 0;
                                  return AlertDialog(
                                    backgroundColor: kDlgBg,
                                    shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(12)),
                                    title: const Text('학년 추가',
                                        style: TextStyle(
                                            color: Colors.white, fontSize: 20)),
                                    content: SizedBox(
                                      width: 520,
                                      child: SingleChildScrollView(
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            TextField(
                                              controller: controller,
                                              style: const TextStyle(
                                                  color: Colors.white),
                                              decoration: const InputDecoration(
                                                hintText: '과정명을 입력하세요',
                                                hintStyle: TextStyle(
                                                    color: Colors.white38),
                                                enabledBorder:
                                                    OutlineInputBorder(
                                                        borderSide: BorderSide(
                                                            color: Colors
                                                                .white24)),
                                                focusedBorder:
                                                    OutlineInputBorder(
                                                        borderSide: BorderSide(
                                                            color: Color(
                                                                0xFF1976D2))),
                                              ),
                                            ),
                                            const SizedBox(height: 12),
                                            // 아이콘 선택 그리드
                                            SizedBox(
                                              height: 120,
                                              child: StatefulBuilder(
                                                builder: (ctx2, setState2) =>
                                                    GridView.builder(
                                                  gridDelegate:
                                                      const SliverGridDelegateWithFixedCrossAxisCount(
                                                    crossAxisCount: 10,
                                                    mainAxisSpacing: 6,
                                                    crossAxisSpacing: 6,
                                                  ),
                                                  itemCount: icons.length,
                                                  shrinkWrap: true,
                                                  primary: false,
                                                  physics:
                                                      const NeverScrollableScrollPhysics(),
                                                  itemBuilder: (c, i) {
                                                    final selected =
                                                        i == selectedIconIndex;
                                                    return InkWell(
                                                      onTap: () => setState2(
                                                          () =>
                                                              selectedIconIndex =
                                                                  i),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              8),
                                                      child: Container(
                                                        decoration:
                                                            BoxDecoration(
                                                          color: selected
                                                              ? const Color(
                                                                      0xFF1976D2)
                                                                  .withOpacity(
                                                                      0.25)
                                                              : const Color(
                                                                  0xFF2A2A2A),
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(8),
                                                          border: Border.all(
                                                              color: selected
                                                                  ? const Color(
                                                                      0xFF1976D2)
                                                                  : Colors
                                                                      .white24),
                                                        ),
                                                        alignment:
                                                            Alignment.center,
                                                        child: Icon(icons[i],
                                                            color:
                                                                Colors.white70,
                                                            size: 18),
                                                      ),
                                                    );
                                                  },
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    actionsPadding: const EdgeInsets.fromLTRB(
                                        16, 8, 16, 16),
                                    actions: [
                                      TextButton(
                                          onPressed: () => Navigator.pop(ctx),
                                          child: const Text('취소',
                                              style: TextStyle(
                                                  color: Colors.white70))),
                                      const SizedBox(width: 8),
                                      FilledButton(
                                        style: FilledButton.styleFrom(
                                            backgroundColor:
                                                const Color(0xFF1976D2)),
                                        onPressed: () => Navigator.pop(ctx, {
                                          'name': controller.text.trim(),
                                          'icon': icons[selectedIconIndex]
                                              .codePoint,
                                        }),
                                        child: const Text('추가'),
                                      ),
                                    ],
                                  );
                                },
                              );
                              if (result != null) {
                                final name =
                                    (result['name'] as String?)?.trim() ?? '';
                                final icon = (result['icon'] as int?) ?? 0;
                                if (name.isNotEmpty) {
                                  setState(() => _grades.add(name));
                                  await DataManager.instance
                                      .saveResourceGrades(_grades);
                                  if (icon != 0) {
                                    await DataManager.instance
                                        .setResourceGradeIcon(name, icon);
                                  }
                                  await _loadGradeIcons();
                                  Overlay.of(context).setState(() {});
                                  // 다이얼로그 종료 후 다시 메뉴를 열어 사용 흐름 유지
                                  _openGradeMenu();
                                }
                              }
                            },
                            icon: const Icon(Icons.add, color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1, color: Colors.white12),
                    SizedBox(
                      height: 280,
                      child: ReorderableListView.builder(
                        shrinkWrap: true,
                        itemCount: _grades.length,
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        buildDefaultDragHandles: false,
                        proxyDecorator: (child, index, animation) {
                          return Material(
                            color: Colors.transparent,
                            child: Container(
                              decoration: BoxDecoration(
                                color: const Color(0xFF2A2A2A),
                                borderRadius: BorderRadius.circular(10),
                                border:
                                    Border.all(color: Colors.white10, width: 1),
                                boxShadow: [
                                  BoxShadow(
                                      color: Colors.black.withOpacity(0.35),
                                      blurRadius: 12,
                                      offset: const Offset(0, 6)),
                                ],
                              ),
                              child: child,
                            ),
                          );
                        },
                        onReorder: (oldIndex, newIndex) async {
                          if (newIndex > oldIndex) newIndex -= 1;
                          setState(() {
                            final item = _grades.removeAt(oldIndex);
                            _grades.insert(newIndex, item);
                            _selectedGradeIndex = _selectedGradeIndex.clamp(
                                0, _grades.length - 1);
                          });
                          await DataManager.instance
                              .saveResourceGrades(_grades);
                        },
                        itemBuilder: (context, index) {
                          final g = _grades[index];
                          final selected = index == _selectedGradeIndex;
                          return ListTile(
                            key: ValueKey('grade_${index}_$g'),
                            onTap: null,
                            dense: true,
                            selected: selected,
                            selectedTileColor: const Color(0xFF333333),
                            title: InkWell(
                              onTap: () {
                                setState(() => _selectedGradeIndex = index);
                                _closeGradeMenu();
                              },
                              borderRadius: BorderRadius.circular(6),
                              child: Row(
                                children: [
                                  if (_gradeIconCodes[g] != null) ...[
                                    Icon(
                                        IconData(_gradeIconCodes[g]!,
                                            fontFamily: 'MaterialIcons'),
                                        color: Colors.white60,
                                        size: 16),
                                    const SizedBox(width: 8),
                                  ],
                                  Expanded(
                                    child: Text(
                                      g,
                                      style: TextStyle(
                                        color: selected
                                            ? Colors.white
                                            : Colors.white70,
                                        fontWeight: selected
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        fontSize: 16,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Builder(builder: (rowCtx) {
                                  final layerLink = _gradeItemLayerLinks
                                      .putIfAbsent(g, () => LayerLink());
                                  return Listener(
                                    onPointerDown: (e) =>
                                        _lastPointerGlobal = e.position,
                                    onPointerHover: (e) =>
                                        _lastPointerGlobal = e.position,
                                    child: IconButton(
                                      tooltip: '메뉴',
                                      icon: const Icon(Icons.more_vert,
                                          color: Colors.white60, size: 18),
                                      onPressed: () async {
                                        // 토글: 열려있으면 닫기
                                        if (_isInlineActionMenuOpen) {
                                          _closeInlineActionMenu();
                                          return;
                                        }
                                        _isInlineActionMenuOpen = true;
                                        final overlayBox = Overlay.of(context,
                                                rootOverlay: true)
                                            .context
                                            .findRenderObject() as RenderBox?;
                                        final buttonBox = rowCtx
                                            .findRenderObject() as RenderBox?;
                                        if (overlayBox == null ||
                                            buttonBox == null) {
                                          _isInlineActionMenuOpen = false;
                                          return;
                                        }
                                        final overlaySize = overlayBox.size;
                                        final fallbackGlobal = buttonBox
                                            .localToGlobal(buttonBox.size
                                                .bottomRight(Offset.zero));
                                        final baseGlobal = _lastPointerGlobal ??
                                            fallbackGlobal;
                                        final baseLocal = overlayBox
                                            .globalToLocal(baseGlobal);
                                        const double menuWidth = 180.0;
                                        const double menuHeight =
                                            112.0; // 2 items + padding
                                        double left = (baseLocal.dx + 8.0)
                                            .clamp(
                                                8.0,
                                                overlaySize.width -
                                                    menuWidth -
                                                    8.0);
                                        double top = (baseLocal.dy + 8.0).clamp(
                                            8.0,
                                            overlaySize.height -
                                                menuHeight -
                                                8.0);
                                        _inlineActionMenuEntry =
                                            OverlayEntry(builder: (ctx) {
                                          return Stack(children: [
                                            // 바깥 클릭으로 닫기
                                            Positioned.fill(
                                                child: GestureDetector(
                                                    onTap:
                                                        _closeInlineActionMenu,
                                                    behavior: HitTestBehavior
                                                        .opaque)),
                                            Positioned(
                                              left: left,
                                              top: top,
                                              child: Material(
                                                color: Colors.transparent,
                                                child: Container(
                                                  width: 180.0,
                                                  decoration: BoxDecoration(
                                                    color:
                                                        const Color(0xFF2A2A2A),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            10),
                                                    border: Border.all(
                                                        color: const Color(
                                                            0xFF3A3A3A)),
                                                    boxShadow: [
                                                      BoxShadow(
                                                          color: Colors.black
                                                              .withOpacity(
                                                                  0.35),
                                                          blurRadius: 16,
                                                          offset: const Offset(
                                                              0, 8))
                                                    ],
                                                  ),
                                                  child: Column(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        InkWell(
                                                          onTap: () async {
                                                            // ignore: avoid_print
                                                            print(
                                                                '[INLINE][edit] tapped for idx=$index name="$g" inProgress=$_inlineActionInProgress open=$_isDialogOpen');
                                                            if (_inlineActionInProgress)
                                                              return;
                                                            _inlineActionInProgress =
                                                                true;
                                                            try {
                                                              _closeInlineActionMenu();
                                                              await WidgetsBinding
                                                                  .instance
                                                                  .endOfFrame;
                                                              if (_isGradeMenuOpen) {
                                                                _closeGradeMenu();
                                                                await WidgetsBinding
                                                                    .instance
                                                                    .endOfFrame;
                                                              }
                                                              final controller =
                                                                  ImeAwareTextEditingController(
                                                                      text: g);
                                                              final icons =
                                                                  <IconData>[
                                                                Icons.school,
                                                                Icons.menu_book,
                                                                Icons.bookmark,
                                                                Icons.star,
                                                                Icons.favorite,
                                                                Icons.lightbulb,
                                                                Icons.flag,
                                                                Icons.language,
                                                                Icons.calculate,
                                                                Icons.science,
                                                                Icons
                                                                    .psychology,
                                                                Icons.code,
                                                                Icons.draw,
                                                                Icons.piano,
                                                                Icons
                                                                    .sports_basketball,
                                                                Icons.public,
                                                                Icons
                                                                    .attach_file,
                                                                Icons.folder,
                                                                Icons.create,
                                                                Icons.edit_note,
                                                              ];
                                                              final newResult =
                                                                  await _showOneDialog<
                                                                      Map<String,
                                                                          dynamic>>(
                                                                barrierDismissible:
                                                                    true,
                                                                builder: (ctx) {
                                                                  // ignore: avoid_print
                                                                  print(
                                                                      '[INLINE][edit-dialog] build for "$g"');
                                                                  return StatefulBuilder(
                                                                    builder: (ctx2,
                                                                        setState2) {
                                                                      int selectedIconIndex =
                                                                          0;
                                                                      return AlertDialog(
                                                                        backgroundColor:
                                                                            const Color(0xFF1F1F1F),
                                                                        shape: RoundedRectangleBorder(
                                                                            borderRadius:
                                                                                BorderRadius.circular(12)),
                                                                        title: const Text(
                                                                            '학년 정보 수정',
                                                                            style:
                                                                                TextStyle(color: Colors.white, fontSize: 20)),
                                                                        content:
                                                                            SizedBox(
                                                                          width:
                                                                              520,
                                                                          child:
                                                                              SingleChildScrollView(
                                                                            child:
                                                                                Column(
                                                                              mainAxisSize: MainAxisSize.min,
                                                                              children: [
                                                                                TextField(
                                                                                  controller: controller,
                                                                                  style: const TextStyle(color: Colors.white),
                                                                                  decoration: const InputDecoration(
                                                                                    hintText: '새 학년명',
                                                                                    hintStyle: TextStyle(color: Colors.white38),
                                                                                    enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                                                                                    focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: Color(0xFF1976D2))),
                                                                                  ),
                                                                                ),
                                                                                const SizedBox(height: 12),
                                                                                SizedBox(
                                                                                  height: 120,
                                                                                  child: GridView.builder(
                                                                                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                                                                      crossAxisCount: 10,
                                                                                      mainAxisSpacing: 6,
                                                                                      crossAxisSpacing: 6,
                                                                                    ),
                                                                                    itemCount: icons.length,
                                                                                    shrinkWrap: true,
                                                                                    primary: false,
                                                                                    physics: const NeverScrollableScrollPhysics(),
                                                                                    itemBuilder: (c, i) {
                                                                                      final selected = i == selectedIconIndex;
                                                                                      return InkWell(
                                                                                        onTap: () => setState2(() => selectedIconIndex = i),
                                                                                        borderRadius: BorderRadius.circular(8),
                                                                                        child: Container(
                                                                                          decoration: BoxDecoration(
                                                                                            color: selected ? const Color(0xFF1976D2).withOpacity(0.25) : const Color(0xFF2A2A2A),
                                                                                            borderRadius: BorderRadius.circular(8),
                                                                                            border: Border.all(color: selected ? const Color(0xFF1976D2) : Colors.white24),
                                                                                          ),
                                                                                          alignment: Alignment.center,
                                                                                          child: Icon(icons[i], color: Colors.white70, size: 18),
                                                                                        ),
                                                                                      );
                                                                                    },
                                                                                  ),
                                                                                ),
                                                                              ],
                                                                            ),
                                                                          ),
                                                                        ),
                                                                        actions: [
                                                                          TextButton(
                                                                              onPressed: () => Navigator.pop(ctx2),
                                                                              child: const Text('취소', style: TextStyle(color: Colors.white70))),
                                                                          FilledButton(
                                                                            style:
                                                                                FilledButton.styleFrom(backgroundColor: const Color(0xFF1976D2)),
                                                                            onPressed: () =>
                                                                                Navigator.pop(ctx2, {
                                                                              'name': controller.text.trim(),
                                                                              'icon': icons[selectedIconIndex].codePoint,
                                                                            }),
                                                                            child:
                                                                                const Text('저장'),
                                                                          ),
                                                                        ],
                                                                      );
                                                                    },
                                                                  );
                                                                },
                                                              );
                                                              // ignore: avoid_print
                                                              print(
                                                                  '[INLINE][edit] result=${newResult != null} newName="${(newResult?['name'] as String?)?.trim()}"');
                                                              if (newResult !=
                                                                  null) {
                                                                final newName =
                                                                    (newResult['name']
                                                                                as String?)
                                                                            ?.trim() ??
                                                                        '';
                                                                final icon =
                                                                    (newResult['icon']
                                                                            as int?) ??
                                                                        0;
                                                                if (newName
                                                                    .isNotEmpty) {
                                                                  setState(() =>
                                                                      _grades[index] =
                                                                          newName);
                                                                  await DataManager
                                                                      .instance
                                                                      .saveResourceGrades(
                                                                          _grades);
                                                                  if (icon !=
                                                                      0) {
                                                                    await DataManager
                                                                        .instance
                                                                        .setResourceGradeIcon(
                                                                            newName,
                                                                            icon);
                                                                  }
                                                                  await _loadGradeIcons();
                                                                  Overlay.of(
                                                                          context)
                                                                      .setState(
                                                                          () {});
                                                                }
                                                              }
                                                            } finally {
                                                              _inlineActionInProgress =
                                                                  false;
                                                            }
                                                          },
                                                          child: const ListTile(
                                                            dense: true,
                                                            leading: Icon(
                                                                Icons.edit,
                                                                color: Colors
                                                                    .white70,
                                                                size: 18),
                                                            title: Text('이름 변경',
                                                                style: TextStyle(
                                                                    color: Colors
                                                                        .white)),
                                                          ),
                                                        ),
                                                        const Divider(
                                                            height: 1,
                                                            color:
                                                                Colors.white12),
                                                        InkWell(
                                                          onTap: () async {
                                                            // ignore: avoid_print
                                                            print(
                                                                '[INLINE][delete] tapped for idx=$index name="$g" inProgress=$_inlineActionInProgress open=$_isDialogOpen');
                                                            if (_inlineActionInProgress)
                                                              return;
                                                            _inlineActionInProgress =
                                                                true;
                                                            try {
                                                              _closeInlineActionMenu();
                                                              await WidgetsBinding
                                                                  .instance
                                                                  .endOfFrame;
                                                              if (_isGradeMenuOpen) {
                                                                _closeGradeMenu();
                                                                await WidgetsBinding
                                                                    .instance
                                                                    .endOfFrame;
                                                              }
                                                              final confirm =
                                                                  await _showOneDialog<
                                                                      bool>(
                                                                builder: (ctx) {
                                                                  // ignore: avoid_print
                                                                  print(
                                                                      '[INLINE][delete-dialog] build for "$g"');
                                                                  return AlertDialog(
                                                                    backgroundColor:
                                                                        const Color(
                                                                            0xFF1F1F1F),
                                                                    shape: RoundedRectangleBorder(
                                                                        borderRadius:
                                                                            BorderRadius.circular(12)),
                                                                    title: const Text(
                                                                        '삭제 확인',
                                                                        style: TextStyle(
                                                                            color:
                                                                                Colors.white,
                                                                            fontSize: 20)),
                                                                    content: Text(
                                                                        '\"$g\" 학년을 삭제할까요?',
                                                                        style: const TextStyle(
                                                                            color:
                                                                                Colors.white70)),
                                                                    actions: [
                                                                      TextButton(
                                                                          onPressed: () => Navigator.pop(
                                                                              ctx,
                                                                              false),
                                                                          child: const Text(
                                                                              '취소',
                                                                              style: TextStyle(color: Colors.white70))),
                                                                      FilledButton(
                                                                        style: FilledButton.styleFrom(
                                                                            backgroundColor:
                                                                                const Color(0xFF1976D2)),
                                                                        onPressed: () => Navigator.pop(
                                                                            ctx,
                                                                            true),
                                                                        child: const Text(
                                                                            '삭제'),
                                                                      ),
                                                                    ],
                                                                  );
                                                                },
                                                              );
                                                              // ignore: avoid_print
                                                              print(
                                                                  '[INLINE][delete] confirm=$confirm for "$g"');
                                                              if (confirm ==
                                                                  true) {
                                                                setState(() =>
                                                                    _grades.removeAt(
                                                                        index));
                                                                if (_grades
                                                                    .isEmpty) {
                                                                  _selectedGradeIndex =
                                                                      0;
                                                                } else {
                                                                  _selectedGradeIndex =
                                                                      _selectedGradeIndex.clamp(
                                                                          0,
                                                                          _grades.length -
                                                                              1);
                                                                }
                                                                await DataManager
                                                                    .instance
                                                                    .saveResourceGrades(
                                                                        _grades);
                                                                await _loadGradeIcons();
                                                                Overlay.of(
                                                                        context)
                                                                    .setState(
                                                                        () {});
                                                              }
                                                            } finally {
                                                              _inlineActionInProgress =
                                                                  false;
                                                            }
                                                          },
                                                          child: const ListTile(
                                                            dense: true,
                                                            leading: Icon(
                                                                Icons.delete,
                                                                color: Colors
                                                                    .white70,
                                                                size: 18),
                                                            title: Text('삭제',
                                                                style: TextStyle(
                                                                    color: Colors
                                                                        .white)),
                                                          ),
                                                        ),
                                                      ]),
                                                ),
                                              ),
                                            ),
                                          ]);
                                        });
                                        Overlay.of(context, rootOverlay: true)
                                            .insert(_inlineActionMenuEntry!);
                                      },
                                    ),
                                  );
                                }),
                                const SizedBox(width: 6),
                                ReorderableDragStartListener(
                                  index: index,
                                  child: const Icon(Icons.drag_handle,
                                      color: Colors.white38),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ]);
      },
    );
    Overlay.of(context).insert(_gradeOverlay!);
    setState(() => _isGradeMenuOpen = true);
    // 외부 클릭/포커스 이동 시 자동 닫기
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // 패널 실제 렌더 크기로 패널 사각형 저장
      final rb =
          _gradePanelKey.currentContext?.findRenderObject() as RenderBox?;
      if (rb != null) {
        final topLeft = rb.localToGlobal(Offset.zero);
        final sz = rb.size;
        _gradePanelRect =
            Rect.fromLTWH(topLeft.dx, topLeft.dy, sz.width, sz.height);
        // ignore: avoid_print
        print('[GRADE][panel-rect] $_gradePanelRect');
      }
      FocusScope.of(context).unfocus();
      // Route 변화 감지하여 닫기
      ModalRoute.of(context)
          ?.addLocalHistoryEntry(LocalHistoryEntry(onRemove: () {
        if (_isGradeMenuOpen) _closeGradeMenu();
      }));
    });
  }

  void _closeGradeMenu() {
    _gradeOverlay?.remove();
    _gradeOverlay = null;
    setState(() => _isGradeMenuOpen = false);
    _gradePanelRect = null;
  }

  void _closeInlineActionMenu() {
    _inlineActionMenuEntry?.remove();
    _inlineActionMenuEntry = null;
    _isInlineActionMenuOpen = false;
    // ignore: avoid_print
    print('[INLINE][close]');
  }

  // ignore: unused_element
  Future<void> _onAddFolderWithParent(String? parentId) async {
    // 매니저 앱/백엔드 연동 시 재사용. 사용자 앱 UI에서는 호출하지 않음.
    // 정책: RESOURCE_TEXTBOOK_FOLDER_MANAGEMENT.md
    final result = await showDialog<_ResourceFolder>(
      context: context,
      builder: (context) => const _FolderCreateDialog(),
    );
    if (result == null) return;
    // 기본 위치를 간단한 그리드 규칙으로 배치 (겹침 방지)
    final double stepX = _defaultFolderSize.width + 20.0;
    final double stepY = _defaultFolderSize.height + 20.0;
    double baseX = 24.0 + (_folders.length % 4) * stepX;
    double baseY = 24.0 + (_folders.length ~/ 4) * stepY;
    Rect candidate = Rect.fromLTWH(
        baseX, baseY, _defaultFolderSize.width, _defaultFolderSize.height);
    int guard = 0;
    while (_isOverlapping(result.id, candidate) && guard < 100) {
      baseX += stepX;
      if (baseX + _defaultFolderSize.width >
          MediaQuery.of(context).size.width - 24.0) {
        baseX = 24.0;
        baseY += stepY;
      }
      candidate = Rect.fromLTWH(
          baseX, baseY, _defaultFolderSize.width, _defaultFolderSize.height);
      guard++;
    }
    setState(() {
      _folders.add(
        _ResourceFolder(
          id: result.id,
          name: result.name,
          color: result.color,
          description: result.description,
          position: Offset(baseX, baseY),
          size: _ResourcesScreenState._defaultFolderSize,
          shape: result.shape,
          parentId: parentId,
          orderIndex: (_childFoldersOf(parentId).isNotEmpty
              ? (_childFoldersOf(parentId)
                      .map((e) => e.orderIndex ?? 0)
                      .reduce((a, b) => a > b ? a : b) +
                  1)
              : 0),
        ),
      );
      // 컨텍스트 메뉴로 생성 시, 방금 추가한 부모를 확장
      if (parentId != null) _expandedFolderIds.add(parentId);
    });
    await _saveLayout();
  }

  Future<void> _onAddFile() async {
    final addLabel = _currentCategory == 'textbook' ? '책 추가' : '파일 추가';
    final nameLabel = _currentCategory == 'textbook' ? '책 이름' : '파일 이름';
    if (_currentCategory == 'textbook' &&
        (_selectedFolderIdForTree == null ||
            _selectedFolderIdForTree == '__FAVORITES__')) {
      showAppSnackBar(context, '폴더를 먼저 선택하세요.');
      return;
    }
    if (_currentCategory == 'other' &&
        (_selectedFolderIdForTree == null ||
            _selectedFolderIdForTree == '__FAVORITES__')) {
      showAppSnackBar(context, '폴더를 먼저 선택하세요.');
      return;
    }
    // 1단계: 메타 입력
    final metaResult = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => _FileCreateDialog(
        title: addLabel,
        nameLabel: nameLabel,
        allowColor: _currentCategory == 'other',
      ),
    );
    if (metaResult == null || metaResult['meta'] is! _ResourceFile)
      return; // 취소 시 중단
    final meta = metaResult['meta'] as _ResourceFile;
    // 2단계: 링크 등록(정답/해설 또는 기타 PDF/HWP)
    final linksResult = await showDialog<Map<String, Map<String, String>>>(
      context: context,
      builder: (context) => _currentCategory == 'other'
          ? _OtherFileLinksDialog(meta: meta)
          : _FileLinksDialog(meta: meta),
    );
    if (linksResult == null) return; // 취소 시 생성 중단 (버그 수정)
    final finalLinks = linksResult['links'] ?? <String, String>{};
    final merged = meta.copyWith(linksByGrade: finalLinks);
    final merged2 = merged.copyWith(parentId: _selectedFolderIdForTree);
    // 파일 메타 저장 (탭 카테고리 부여)
    await DataManager.instance.saveResourceFileWithCategory({
      'id': merged2.id,
      'name': merged2.name,
      'url': '',
      'grade': merged2.primaryGrade ?? '',
      'parent_id': merged2.parentId,
      'pos_x': merged2.position.dx,
      'pos_y': merged2.position.dy,
      'width': merged2.size.width,
      'height': merged2.size.height,
      'color': merged2.color?.value.toSigned(32),
      'icon_code': merged2.icon?.codePoint,
      'icon_image_path': merged2.iconImagePath,
      'description': merged2.description,
    }, _currentCategory);
    // 학년별 링크 저장
    await DataManager.instance
        .saveResourceFileLinks(merged2.id, merged2.linksByGrade);
    // 상태 반영
    setState(() {
      _files.add(merged2);
    });
  }

  @override
  void initState() {
    super.initState();
    widget.printController?._attach(
      startPrintFlow: _openHeaderPrintFlow,
      isPrintPickMode: () => _printPickMode,
    );
    _loadLayout();
    _ensureGradesLoaded();
    _initFavoritesAndDefaultSelection();
    unawaited(TextbookViewerPreference.instance.ensureLoaded());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncFabTabBarOverlay();
    });
  }

  @override
  void reassemble() {
    super.reassemble();
    final explorerOpen = _explorer != null;
    hideGlobalMemoFloatingBanners.value = explorerOpen;
    hideGlobalMainFab.value = explorerOpen;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncFabTabBarOverlay();
    });
  }

  void _syncFabTabBarOverlay() {
    if (_explorer != null) {
      sharedScreenTabBar.bind(
        menuIndex: 4,
        selectedIndex: _customTabIndex,
        onSelected: _selectResourcesTab,
        forceHidden: true,
      );
      _syncExplorerFabOverlay();
      return;
    }
    sharedScreenTabBar.bind(
      menuIndex: 4,
      selectedIndex: _customTabIndex,
      onSelected: _selectResourcesTab,
    );
    _syncExplorerFabOverlay();
  }

  void _syncExplorerFabOverlay() {
    final explorer = _explorer;
    if (explorer == null) {
      _explorerFabOverlay.hide();
      return;
    }
    final railWidth = NavigationRailTheme.of(context).minWidth ??
        FabTabBarTokens.fabBarNavRailDefaultWidth;
    const treePanelOuterPadding = 12.0;
    const contentRightPadding = 12.0;
    _explorerFabOverlay.sync(
      context,
      controller: explorer,
      left: railWidth + treePanelOuterPadding + _folderTreePanelWidth(context),
      right: contentRightPadding,
    );
  }

  void _openTextbookExplorer({
    required String academyId,
    required String bookId,
    required String gradeLabel,
    required String bookTitle,
    String? description,
    String? categoryLabel,
    String? folderLabel,
  }) {
    _explorer?.dispose();
    final controller = TextbookExplorerController(
      academyId: academyId,
      bookId: bookId,
      gradeLabel: gradeLabel,
      bookTitle: bookTitle,
      description: description,
      categoryLabel: categoryLabel,
      folderLabel: folderLabel,
    );
    controller.onClose = _closeTextbookExplorer;
    setState(() {
      _explorer = controller;
    });
    hideGlobalMemoFloatingBanners.value = true;
    hideGlobalMainFab.value = true;
    _syncFabTabBarOverlay();
    unawaited(controller.load());
  }

  void _closeTextbookExplorer() {
    final controller = _explorer;
    if (controller == null) return;
    setState(() {
      _explorer = null;
    });
    controller.dispose();
    hideGlobalMemoFloatingBanners.value = false;
    hideGlobalMainFab.value = false;
    _explorerFabOverlay.hide();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncFabTabBarOverlay();
    });
  }

  void _selectResourcesTab(int index) {
    final explorer = _explorer;
    setState(() {
      _explorer = null;
      _customTabIndex = index;
      _expandedFolderIds.clear();
      _selectedFolderIdForTree =
          _favoriteFileIds.isNotEmpty ? '__FAVORITES__' : null;
      _printPickMode = false;
      _folders.clear();
      _files.clear();
    });
    explorer?.dispose();
    if (explorer != null) {
      hideGlobalMemoFloatingBanners.value = false;
      hideGlobalMainFab.value = false;
    }
    widget.printController?._notifyStateChanged();
    _syncFabTabBarOverlay();
    _loadLayout();
  }

  @override
  void dispose() {
    widget.printController?._detach(notify: false);
    _explorer?.dispose();
    hideGlobalMemoFloatingBanners.value = false;
    hideGlobalMainFab.value = false;
    sharedScreenTabBar.unbindMenu(4);
    _explorerFabOverlay.dispose();
    for (final c in _gridScrollCtrls) {
      c.dispose();
    }
    _clearActiveTextbookDragPayload();
    _clearActiveExamPresetDragPayload();
    super.dispose();
  }

  Future<void> _initFavoritesAndDefaultSelection() async {
    _favoriteFileIds = await DataManager.instance.loadResourceFavorites();
    // 교재탭 첫 진입: 즐겨찾기가 있으면 즐겨찾기, 없으면 루트(전체)
    setState(() {
      _selectedFolderIdForTree =
          _favoriteFileIds.isNotEmpty ? '__FAVORITES__' : null;
    });
  }

  Future<void> _saveLayout() async {
    try {
      // DB 저장으로 변경
      final rows = _folders
          .map((f) => {
                'id': f.id,
                'name': f.name,
                'description': f.description,
                'color': f.color?.value,
                'pos_x': f.position.dx,
                'pos_y': f.position.dy,
                'width': f.size.width,
                'height': f.size.height,
                'shape': f.shape,
                'parent_id': f.parentId,
                'order_index': f.orderIndex,
              })
          .toList();
      await DataManager.instance
          .saveResourceFoldersForCategory(_currentCategory, rows);
    } catch (e) {
      // ignore errors silently for now
    }
  }

  Future<void> _loadLayout() async {
    try {
      final rows = await DataManager.instance
          .loadResourceFoldersForCategory(_currentCategory);
      var loaded = rows
          .map<_ResourceFolder>((r) => _ResourceFolder(
                id: r['id'] as String,
                name: (r['name'] as String?) ?? '',
                description: (r['description'] as String?) ?? '',
                color: (r['color'] as int?) != null
                    ? Color(r['color'] as int)
                    : null,
                position: Offset((r['pos_x'] as num?)?.toDouble() ?? 0.0,
                    (r['pos_y'] as num?)?.toDouble() ?? 0.0),
                size: Size(
                    (r['width'] as num?)?.toDouble() ??
                        _defaultFolderSize.width,
                    (r['height'] as num?)?.toDouble() ??
                        _defaultFolderSize.height),
                shape: (r['shape'] as String?) ?? 'rect',
                parentId: r['parent_id'] as String?,
                orderIndex: (r['order_index'] as num?)?.toInt(),
              ))
          .toList();
      loaded = await _bootstrapExamFoldersIfNeeded(loaded);
      final fileRows = await DataManager.instance
          .loadResourceFilesForCategory(_currentCategory);
      final List<_ResourceFile> loadedFiles = [];
      for (final r in fileRows) {
        final id = r['id'] as String;
        final links = await DataManager.instance.loadResourceFileLinks(id);
        loadedFiles.add(_ResourceFile(
          id: id,
          name: (r['name'] as String?) ?? '',
          color: (r['color'] as int?) != null ? Color(r['color'] as int) : null,
          icon: (r['icon_code'] as int?) != null
              ? IconData(r['icon_code'] as int, fontFamily: 'MaterialIcons')
              : null,
          textColor: (r['text_color'] as int?) != null
              ? Color(r['text_color'] as int)
              : null,
          iconImagePath: (r['icon_image_path'] as String?),
          description: (r['description'] as String?),
          parentId: r['parent_id'] as String?,
          position: Offset((r['pos_x'] as num?)?.toDouble() ?? 0.0,
              (r['pos_y'] as num?)?.toDouble() ?? 0.0),
          size: Size((r['width'] as num?)?.toDouble() ?? 200.0,
              (r['height'] as num?)?.toDouble() ?? 60.0),
          linksByGrade: links,
          orderIndex: (r['order_index'] as num?)?.toInt(),
        ));
      }
      if (_currentCategory == 'other' && loaded.isNotEmpty) {
        final folderIds = loaded.map((f) => f.id).toSet();
        final orphanIds = loadedFiles
            .where((f) {
              final pid = (f.parentId ?? '').trim();
              if (pid.isEmpty) return true;
              return !folderIds.contains(pid);
            })
            .map((f) => f.id)
            .toList();
        if (orphanIds.isNotEmpty) {
          await Future.wait(orphanIds.map((id) async {
            try {
              await DataManager.instance.deleteResourceFile(id);
            } catch (_) {}
          }));
          loadedFiles.removeWhere((f) => orphanIds.contains(f.id));
        }
      }
      if (mounted) {
        setState(() {
          _folders
            ..clear()
            ..addAll(loaded);
          _files
            ..clear()
            ..addAll(loadedFiles);
          if (_currentCategory == 'other' && loaded.isNotEmpty) {
            final showingFavorites =
                _selectedFolderIdForTree == '__FAVORITES__';
            final hasFavoritesInCategory =
                _childFilesOf('__FAVORITES__').isNotEmpty;
            if ((_selectedFolderIdForTree == null || showingFavorites) &&
                (!showingFavorites || !hasFavoritesInCategory)) {
              _selectedFolderIdForTree = loaded.first.id;
            }
          }
          if (_currentCategory == 'exam' && loaded.isNotEmpty) {
            if (_selectedFolderIdForTree == null ||
                _selectedFolderIdForTree == '__FAVORITES__') {
              _selectedFolderIdForTree = _examM1RootId;
            }
          }
        });
        if (_currentCategory == 'exam') {
          unawaited(_reloadExamPresetsForSelectedFolder());
          unawaited(_loadMockExamMonthFolders());
        }
      }
    } catch (_) {
      // file not found or parse error: ignore
    }
  }

  Future<void> _reloadExamPresetsForSelectedFolder() async {
    if (_currentCategory != 'exam') return;
    final folderId = _selectedFolderIdForTree;
    if (folderId == _examPresetsLoadedForFolderId && !_examPresetsLoading) {
      return;
    }
    final selection = parseExamFolderSelection(folderId);
    if (!mounted) return;
    setState(() {
      _examPresetsLoading = true;
      _examPresetsLoadedForFolderId = folderId;
      _mockExamCards = const <MockExamResourceCard>[];
      _mockExamPresetByLinkKey =
          const <String, LearningProblemDocumentExportPreset>{};
      if (selection == null) {
        _examPresets = const <LearningProblemDocumentExportPreset>[];
        _examPresetsLoading = false;
      }
    });
    if (selection == null) return;
    if (selection.isMock) {
      await _reloadMockExamCards(folderId, selection);
      return;
    }

    try {
      final academyId = await TenantService.instance.getActiveAcademyId();
      final safeAcademyId = (academyId ?? '').trim();
      if (safeAcademyId.isEmpty) {
        if (!mounted || _selectedFolderIdForTree != folderId) return;
        setState(() {
          _examPresets = const <LearningProblemDocumentExportPreset>[];
          _examPresetsLoading = false;
        });
        return;
      }
      final all = await _examPresetService.listExportPresets(
        academyId: safeAcademyId,
        limit: 500,
      );
      final filtered = filterAndSortExamPresets(
        presets: all,
        selection: selection,
      );
      if (!mounted || _selectedFolderIdForTree != folderId) return;
      setState(() {
        _examPresets = filtered;
        _examPresetsLoading = false;
      });
    } catch (_) {
      if (!mounted || _selectedFolderIdForTree != folderId) return;
      setState(() {
        _examPresets = const <LearningProblemDocumentExportPreset>[];
        _examPresetsLoading = false;
      });
    }
  }

  Future<void> _reloadMockExamCards(
    String? folderId,
    ExamFolderSelection selection,
  ) async {
    final grade =
        int.tryParse(selection.gradeKey.replaceAll(RegExp(r'\D'), ''));
    var cards = const <MockExamResourceCard>[];
    var presets = const <String, LearningProblemDocumentExportPreset>{};
    final academyId =
        (await TenantService.instance.getActiveAcademyId() ?? '').trim();
    if (academyId.isNotEmpty && grade != null) {
      try {
        cards = await _mockExamService.listCards(
          academyId: academyId,
          grade: grade,
        );
      } catch (_) {
        cards = const <MockExamResourceCard>[];
      }
      try {
        presets = await _mockExamService.listPresetsByLinkKey(
          academyId: academyId,
        );
      } catch (_) {
        presets = const <String, LearningProblemDocumentExportPreset>{};
      }
    }
    if (!mounted || _selectedFolderIdForTree != folderId) return;
    final months = cards.map((card) => card.month).toSet().toList()..sort();
    final shown = selection.month == null
        ? cards
        : cards
            .where((card) => card.month == selection.month)
            .toList(growable: false);
    setState(() {
      _examPresets = const <LearningProblemDocumentExportPreset>[];
      _mockExamCards = shown;
      _mockExamPresetByLinkKey = presets;
      _mockExamMonthsByGrade = <String, List<int>>{
        ..._mockExamMonthsByGrade,
        selection.gradeKey: months,
      };
      _examPresetsLoading = false;
    });
  }

  Future<void> _loadMockExamMonthFolders() async {
    if (_currentCategory != 'exam') return;
    final academyId =
        (await TenantService.instance.getActiveAcademyId() ?? '').trim();
    if (academyId.isEmpty) return;
    final months = <String, List<int>>{};
    for (final grade in <int>[1, 2, 3]) {
      try {
        final cards = await _mockExamService.listCards(
          academyId: academyId,
          grade: grade,
        );
        final values = cards.map((card) => card.month).toSet().toList()..sort();
        if (values.isNotEmpty) months['H$grade'] = values;
      } catch (_) {}
    }
    if (!mounted || _currentCategory != 'exam') return;
    setState(() => _mockExamMonthsByGrade = months);
  }

  Future<void> _openMockExamExplorer(MockExamResourceCard card) async {
    if (_explorer != null || _examPresetOpeningId != null) return;
    setState(() => _examPresetOpeningId = card.id);
    final academyId = await TenantService.instance.getActiveAcademyId();
    if (!mounted || _examPresetOpeningId != card.id) return;
    final safeAcademyId = (academyId ?? '').trim();
    if (safeAcademyId.isEmpty || _currentCategory != 'exam') {
      setState(() => _examPresetOpeningId = null);
      if (safeAcademyId.isEmpty) {
        showAppSnackBar(context, '학원 정보가 없어 시험을 열 수 없습니다.');
      }
      return;
    }
    final controller = TextbookExplorerController(
      academyId: safeAcademyId,
      bookId: card.id,
      gradeLabel: '',
      bookTitle: card.title,
      mockExamCard: card,
    );
    controller.onClose = _closeTextbookExplorer;
    setState(() {
      _explorer = controller;
      _examPresetOpeningId = null;
    });
    hideGlobalMemoFloatingBanners.value = true;
    hideGlobalMainFab.value = true;
    _syncFabTabBarOverlay();
    unawaited(controller.loadMockExam());
  }

  Future<void> _openMockExamStoredPdf(
    MockExamResourceCard card, {
    required String kind,
  }) async {
    if (_explorer != null || _examPresetOpeningId != null) return;
    setState(() => _examPresetOpeningId = card.id);
    try {
      final String url;
      final int page;
      final String titleSuffix;
      if (kind == 'problem') {
        if (card.storagePath.trim().isEmpty) {
          showAppSnackBar(context, '모의고사 원본 PDF가 없습니다.');
          return;
        }
        url = await _mockExamService.signedPaperUrl(card);
        page = 1;
        titleSuffix = '원본';
      } else {
        final solutionUrl = await _mockExamService.signedSolutionUrl(card);
        if (!mounted) return;
        if (solutionUrl == null || solutionUrl.trim().isEmpty) {
          showAppSnackBar(context, '해설 원본이 없습니다.');
          return;
        }
        url = solutionUrl;
        page = 1;
        titleSuffix = '해설';
      }
      if (!mounted) return;
      final title = '${card.title} $titleSuffix';
      await openTextbookViewerDialog(
        context,
        ref: TextbookPdfRef(
          fileId: card.paperId,
          gradeLabel: '',
          kind: kind,
          displayName: title,
        ),
        title: title,
        cacheKey: 'mock|${card.examId}|${card.elective}|$kind',
        initialPage: page,
        tapDetectionMode: false,
        fitWholePage: true,
        showFileActions: true,
        source: TextbookPdfSource.remoteUrl(
          url: url,
          migrationStatus: 'mock_exam',
          linkId: '${card.paperId}|$kind',
        ),
      );
    } catch (_) {
      if (mounted) {
        showAppSnackBar(context, '원본을 열 수 없습니다.');
      }
    } finally {
      if (mounted && _examPresetOpeningId == card.id) {
        setState(() => _examPresetOpeningId = null);
      }
    }
  }

  Future<void> _openExamPresetExplorer(
    LearningProblemDocumentExportPreset preset,
  ) async {
    if (_explorer != null || _examPresetOpeningId != null) return;
    setState(() => _examPresetOpeningId = preset.id);
    final academyId = await TenantService.instance.getActiveAcademyId();
    if (!mounted || _examPresetOpeningId != preset.id) return;
    final safeAcademyId = (academyId ?? '').trim();
    if (safeAcademyId.isEmpty || _currentCategory != 'exam') {
      setState(() => _examPresetOpeningId = null);
      if (safeAcademyId.isEmpty) {
        showAppSnackBar(context, '학원 정보가 없어 시험을 열 수 없습니다.');
      }
      return;
    }
    final title = preset.displayName.trim();
    final controller = TextbookExplorerController(
      academyId: safeAcademyId,
      bookId: preset.id,
      gradeLabel: '',
      bookTitle: title.isEmpty ? '시험' : title,
      examPaperMode: true,
    );
    controller.onClose = _closeTextbookExplorer;
                    setState(() {
      _explorer = controller;
      _examPresetOpeningId = null;
    });
    hideGlobalMemoFloatingBanners.value = true;
    hideGlobalMainFab.value = true;
    _syncFabTabBarOverlay();
    unawaited(controller.loadExamPreset(preset));
  }

  Future<void> _openExamPresetOriginalPreview(
    LearningProblemDocumentExportPreset preset,
  ) async {
    if (_explorer != null || _examPresetOpeningId != null) return;
    setState(() => _examPresetOpeningId = preset.id);
    try {
      final academyId = await TenantService.instance.getActiveAcademyId();
      if (!mounted) return;
      final safeAcademyId = (academyId ?? '').trim();
      if (safeAcademyId.isEmpty || _currentCategory != 'exam') {
        if (safeAcademyId.isEmpty) {
          showAppSnackBar(context, '학원 정보가 없어 프리셋을 열 수 없습니다.');
        }
        return;
      }
      final launcher = ExamPresetPreviewLauncher(service: _examPresetService);
      await launcher.openPresetPreview(
        context: context,
        academyId: safeAcademyId,
        preset: preset,
      );
      if (mounted) {
        unawaited(_reloadExamPresetsForSelectedFolder());
      }
    } finally {
      if (mounted) {
        setState(() => _examPresetOpeningId = null);
      }
    }
  }

  Future<void> _openOtherResourceLink(String link) async {
    final raw = link.trim();
    if (raw.isEmpty) return;
    if (raw.startsWith('http://') || raw.startsWith('https://')) {
      final uri = Uri.parse(raw);
      await launchUrl(uri, mode: LaunchMode.platformDefault);
      return;
    }
    await OpenFilex.open(raw);
  }

  Future<void> _openOtherDocumentPdf(_ResourceFile file) async {
    if (_otherDocumentOpeningId != null) return;
    final pdf = file.linksByGrade['pdf']?.trim() ?? '';
    if (pdf.isEmpty) {
      if (!mounted) return;
      showAppSnackBar(context, 'PDF 링크가 없습니다.');
      return;
    }
    setState(() => _otherDocumentOpeningId = file.id);
    try {
      await _openOtherResourceLink(pdf);
    } catch (_) {
      if (mounted) {
        showAppSnackBar(context, 'PDF를 열 수 없습니다.');
      }
    } finally {
      if (mounted) {
        setState(() => _otherDocumentOpeningId = null);
      }
    }
  }

  Future<void> _openOtherDocumentHwp(_ResourceFile file) async {
    if (_otherDocumentOpeningId != null) return;
    final hwp = file.linksByGrade['hwp']?.trim() ?? '';
    if (hwp.isEmpty) return;
    setState(() => _otherDocumentOpeningId = file.id);
    try {
      await _openOtherResourceLink(hwp);
    } catch (_) {
      if (mounted) {
        showAppSnackBar(context, 'HWP를 열 수 없습니다.');
      }
    } finally {
      if (mounted) {
        setState(() => _otherDocumentOpeningId = null);
      }
    }
  }

  Widget _buildOtherDocumentCard(_ResourceFile file) {
    final pdf = file.linksByGrade['pdf']?.trim() ?? '';
    final hwp = file.linksByGrade['hwp']?.trim() ?? '';
    final busy = _otherDocumentOpeningId == file.id;
    return OtherResourceCard(
      title: file.name,
      subtitle: (file.description ?? '').trim(),
      hasPdf: pdf.isNotEmpty,
      hasHwp: hwp.isNotEmpty,
      busy: busy,
      onTap: pdf.isEmpty ? null : () => unawaited(_openOtherDocumentPdf(file)),
      onHwpTap:
          hwp.isEmpty ? null : () => unawaited(_openOtherDocumentHwp(file)),
    );
  }

  Widget _buildOtherTabListHeader() {
                            String desc = '';
                            if (_selectedFolderIdForTree == '__FAVORITES__') {
                              desc = '';
                            } else {
      final idx = _folders.indexWhere((x) => x.id == _selectedFolderIdForTree);
                              if (idx != -1) {
                                desc = _folders[idx].description;
                              }
                            }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                              child: Row(
                                children: [
                                  Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(left: 4),
                                    child: Text(
                                      desc,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 15,
                    ),
                  ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  SizedBox(
                                    height: 44,
                                    child: OutlinedButton.icon(
                                      onPressed: () async {
                    if (_selectedFolderIdForTree == null ||
                        _selectedFolderIdForTree == '__FAVORITES__') {
                      showAppSnackBar(context, '폴더를 먼저 선택하세요.');
                                          return;
                                        }
                    final meta = await showDialog<Map<String, dynamic>>(
                                          context: context,
                                          builder: (ctx) => _FileCreateDialog(
                        title: '파일 추가',
                        nameLabel: '파일 이름',
                        allowColor: true,
                      ),
                    );
                    if (meta == null || meta['meta'] is! _ResourceFile) {
                                          return;
                    }
                    var created = meta['meta'] as _ResourceFile;
                    final parentId = _selectedFolderIdForTree;
                    final childList = _childFilesOf(parentId);
                                        final nextIndex = childList.isEmpty
                                            ? 0
                                            : (childList
                                .map((e) => e.orderIndex ?? 0)
                                .reduce((a, b) => a > b ? a : b) +
                                                1);
                                        created = created.copyWith(
                                            parentId: parentId,
                      orderIndex: nextIndex,
                    );

                    final linksRes = await showDialog<Map<String, dynamic>>(
                                          context: context,
                      builder: (ctx) => _OtherFileLinksDialog(
                                                      meta: created,
                        initialLinks: const {},
                      ),
                                        );
                                        Map<String, String> links = {};
                                        if (linksRes != null &&
                        linksRes['links'] is Map<String, String>) {
                      links =
                          Map<String, String>.from(linksRes['links'] as Map);
                    }
                    created = created.copyWith(linksByGrade: links);

                                        setState(() {
                                          _files.add(created);
                                        });
                    await DataManager.instance.saveResourceFileWithCategory({
                                          'id': created.id,
                                          'name': created.name,
                                          'description': created.description,
                                          'parent_id': created.parentId,
                                          'pos_x': created.position.dx,
                                          'pos_y': created.position.dy,
                                          'width': created.size.width,
                                          'height': created.size.height,
                      'color': created.color?.value.toSigned(32),
                                          'icon_code': created.icon?.codePoint,
                      'icon_image_path': created.iconImagePath,
                                        }, _currentCategory);
                                        await DataManager.instance
                        .saveResourceFileLinks(created.id, links);
                    await _persistFileOrderForParent(parentId);
                                      },
                                      icon: const Icon(Icons.add, size: 20),
                  label: const Text(
                    '파일 추가',
                    style: TextStyle(
                                              fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: Colors.white70,
                    side: const BorderSide(color: Colors.white24),
                                        shape: const StadiumBorder(),
                                        padding: const EdgeInsets.symmetric(
                      horizontal: 22,
                      vertical: 16,
                    ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
        ),
        const Divider(height: 1, color: Colors.white12),
      ],
    );
  }

  bool _rectsHorizontallyOverlap(Rect a, Rect b) =>
      !(a.right < b.left || b.right < a.left);
  bool _rectsVerticallyOverlap(Rect a, Rect b) =>
      !(a.bottom < b.top || b.bottom < a.top);
  double _gapX(Rect a, Rect b) {
    if (a.right < b.left) return b.left - a.right;
    if (b.right < a.left) return a.left - b.right;
    return 0.0;
  }

  double _gapY(Rect a, Rect b) {
    if (a.bottom < b.top) return b.top - a.bottom;
    if (b.bottom < a.top) return a.top - b.bottom;
    return 0.0;
  }

  bool _isNear(Rect a, Rect b, double threshold) {
    final gx = _gapX(a, b);
    final gy = _gapY(a, b);
    final overlapX = _rectsHorizontallyOverlap(a, b);
    final overlapY = _rectsVerticallyOverlap(a, b);
    return (gx <= threshold && overlapY) || (gy <= threshold && overlapX);
  }

  void _moveNeighborsTogether(
      {required String movedId,
      required Rect movedRect,
      required Offset delta,
      required Size canvasSize,
      double threshold = 20}) async {
    // ignore: avoid_print
    print(
        '[GROUP][start] id=$movedId delta=$delta movedRect=$movedRect threshold=$threshold');
    // 폴더 이동
    for (int j = 0; j < _folders.length; j++) {
      final other = _folders[j];
      if (other.id == movedId) continue;
      final otherRect = Rect.fromLTWH(other.position.dx, other.position.dy,
          other.size.width, other.size.height);
      // Disable push-away behavior; keep neighbors fixed
    }
    // 파일 이동 + 즉시 저장
    for (int j = 0; j < _files.length; j++) {
      final other = _files[j];
      if (other.id == movedId) continue; // 주체 파일은 제외
      final otherRect = Rect.fromLTWH(other.position.dx, other.position.dy,
          other.size.width, other.size.height);
      // Disable push-away behavior; keep neighbors fixed
    }
    // ignore: avoid_print
    print('[GROUP][end]');
  }

  @override
  Widget build(BuildContext context) {
    // ignore: avoid_print
    print('[RES] ResourcesScreen build');
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        if (!_printPickMode) return;
        if (event.buttons & kSecondaryMouseButton == 0) return;
        _setResourcePrintPickMode(false);
      },
      child: Scaffold(
        backgroundColor: context.yggSurfaceBase,
        body: Stack(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 좌측 폴더 트리: 너비 220~330 (화면 비례). 좌우·위 12, 아래는 탭바와 같은 24.
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                  child: SizedBox(
                    width: _folderTreePanelWidth(context),
                    child: _explorer != null
                        ? TextbookExplorerTreePanel(controller: _explorer!)
                        : _buildFolderTreeDecoratedPanel(),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      0,
                      12,
                      12,
                      _explorer != null ? 0 : 12,
                    ),
                    child: _explorer != null
                        ? TextbookExplorerContent(controller: _explorer!)
                        : Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
              Expanded(
                                    child: Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        Positioned.fill(
                child: IndexedStack(
                  index: _customTabIndex,
                  children: [
                    _buildTextbooksTreeLayout(0),
                    _buildTextbooksTreeLayout(1),
                    _buildTextbooksTreeLayout(2),
                  ],
                ),
              ),
                                        if (_currentCategory == 'other')
                                          Positioned(
                                            top: _resourcesPageTitleBandHeight -
                                                _otherTabListHeaderHeight,
                                            left: 0,
                                            right: 0,
                                            child: _buildOtherTabListHeader(),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              Positioned(
                                top:
                                    FabTabBarTokens.previewAcademyTopInset - 12,
                                left: 24,
                                right: 12,
                                child: IgnorePointer(
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      _resourceTabLabels[_customTabIndex],
                                      style: FabTabBarTokens
                                          .previewAcademyMainTitleStyle(
                                        FabTabBarTokens
                                            .previewAcademyPanelStyleFor(
                                          Theme.of(context).brightness,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
            ],
          ),
          if (_printPickMode)
            Positioned(
              top: 86,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: _rsPanelBg,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: _rsAccent.withOpacity(0.8)),
                    boxShadow: [
                      BoxShadow(
                          color: Colors.black.withOpacity(0.35),
                          blurRadius: 10,
                          offset: const Offset(0, 6)),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.print, size: 16, color: _rsAccent),
                      const SizedBox(width: 6),
                      const Text('인쇄할 파일을 고르세요',
                          style: TextStyle(
                              color: _rsText,
                              fontSize: 13,
                              fontWeight: FontWeight.w800)),
                      const SizedBox(width: 8),
                      InkWell(
                          onTap: () => _setResourcePrintPickMode(false),
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          width: 20,
                          height: 20,
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.25),
                            shape: BoxShape.circle,
                            border: Border.all(color: _rsBorder),
                          ),
                          alignment: Alignment.center,
                          child: const Icon(Icons.close,
                              size: 12, color: _rsTextSub),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
        ),
      ),
    );
  }
}

const double _folderTreePanelWidthMin = 220;
const double _folderTreePanelWidthMax = 330;
const double _folderTreeItemSpacing = 4;
const double _folderTreeTitleListGap = 20;
const double _folderTreeNavRowPaddingVertical = 12;
const double _folderTreeLeadingWidth = 18.0;
const Duration _folderTreeExpandDuration = Duration(milliseconds: 220);
const Curve _folderTreeExpandCurve = Curves.easeOutCubic;
const double _folderTreeHighlightInsetVertical = 0;
const double _textbookCoverA4Ratio = 1.414;
const double _textbookCardMetaHeight = 77.0;
const double _textbookCardCoverMetaGap = 14.0;
const double _textbookGridMaxCardWidth = 240.0;
const double _textbookGridSpacing = 20.0;

/// 자원 그리드(교재·기타) — 카드 폭을 [maxCardWidth]로 고정한다.
///
/// 남는 가로 여백은 채우지 않는다. 폭을 나눠 주면 창 크기에 따라
/// 카드가 커졌다 작아졌다 한다.
({int columns, double cardWidth}) _fillWidthResourceGridLayout(
  double availableWidth, {
  double maxCardWidth = _textbookGridMaxCardWidth,
  double spacing = _textbookGridSpacing,
}) {
  if (availableWidth <= maxCardWidth) {
    return (
      columns: 1,
      cardWidth: math.max(0.0, availableWidth),
    );
  }
  final columns = math.max(
    1,
    ((availableWidth + spacing) / (maxCardWidth + spacing)).floor(),
  );
  return (columns: columns, cardWidth: maxCardWidth);
}

const String _examM1RootId = 'exam-folder-M1-naesin';
const String _examLegacyMiddleSchoolRootId = 'exam-folder-middle-school';
const List<String> _examCanonicalRootIds = <String>[
  'exam-folder-M1-naesin',
  'exam-folder-M2-naesin',
  'exam-folder-M3-naesin',
  'exam-folder-H1-naesin',
  'exam-folder-H2-naesin',
  'exam-folder-H1-mock',
  'exam-folder-H2-mock',
  'exam-folder-H3-mock',
];

List<BoxShadow> _textbookCoverBoxShadows() => [
            BoxShadow(
        color: Colors.black.withOpacity(0.10),
                blurRadius: 14,
        spreadRadius: 0,
      ),
      BoxShadow(
        color: Colors.black.withOpacity(0.16),
        blurRadius: 18,
        spreadRadius: -2,
        offset: const Offset(3, 7),
      ),
    ];

/// 우측 FAB 스타일 페이지 타이틀이 차지하는 세로 밴드(시험·기타 헤더 밀어내기·그리드 상단 여백).
const double _resourcesPageTitleBandHeight =
    (FabTabBarTokens.previewAcademyTopInset - 12) +
        FabTabBarTokens.previewAcademyMainTitleFontSize * 1.15 +
        12;

/// 기타 탭 상단 설명·파일 추가 행 — 타이틀 밴드 하단에 오버레이(그리드 밀지 않음).
const double _otherTabListHeaderHeight = 57.0;

// --- 교재 탭: 좌측 트리 + 우측 그리드 ---
// 폴더 트리는 읽기 전용(2026-06). 정책·너비: RESOURCE_TEXTBOOK_FOLDER_MANAGEMENT.md
extension _ResourcesScreenTree on _ResourcesScreenState {
  Future<List<_ResourceFolder>> _bootstrapExamFoldersIfNeeded(
    List<_ResourceFolder> loaded,
  ) async {
    if (_currentCategory != 'exam') return loaded;

    final hasCanonical = _examCanonicalRootIds.every(
      (id) => loaded.any((f) => f.id == id),
    );
    final hasLegacy = loaded.any((f) => f.id == _examLegacyMiddleSchoolRootId);
    if (hasCanonical && !hasLegacy) return loaded;

    final created = <_ResourceFolder>[];
    var order = 0;

    void addRoot({
      required String id,
      required String name,
      required String? parentId,
      required int orderIndex,
    }) {
      created.add(
        _ResourceFolder(
          id: id,
          name: name,
          color: null,
          description: '',
          position: Offset.zero,
          size: _ResourcesScreenState._defaultFolderSize,
          shape: 'rect',
          parentId: parentId,
          orderIndex: orderIndex,
      ),
    );
  }

    void addNaesinGradeRoot({
      required String gradeKey,
      required String label,
      required List<String> schools,
    }) {
      final gradeRootId = 'exam-folder-$gradeKey-naesin';
      addRoot(
        id: gradeRootId,
        name: '$label 내신',
        parentId: null,
        orderIndex: order++,
      );
      var schoolOrder = 0;
      for (final school in schools) {
        addRoot(
          id: 'exam-folder-$gradeKey-$school',
          name: school,
          parentId: gradeRootId,
          orderIndex: schoolOrder++,
        );
      }
    }

    for (final grade
        in NaesinExamContext.gradeOptionsForLevel(EducationLevel.middle)) {
      addNaesinGradeRoot(
        gradeKey: grade.key,
        label: grade.label,
        schools: NaesinExamContext.middleSchools,
      );
    }

    for (final grade
        in NaesinExamContext.gradeOptionsForLevel(EducationLevel.high)) {
      if (grade.grade > 2) continue;
      addNaesinGradeRoot(
        gradeKey: grade.key,
        label: grade.label,
        schools: NaesinExamContext.highSchools,
      );
    }

    for (final grade
        in NaesinExamContext.gradeOptionsForLevel(EducationLevel.high)) {
      addRoot(
        id: 'exam-folder-${grade.key}-mock',
        name: '${grade.label} 모의고사',
        parentId: null,
        orderIndex: order++,
      );
    }

    final rows = created
        .map(
          (f) => {
            'id': f.id,
            'name': f.name,
            'description': f.description,
            'color': f.color?.value,
            'pos_x': f.position.dx,
            'pos_y': f.position.dy,
            'width': f.size.width,
            'height': f.size.height,
            'shape': f.shape,
            'parent_id': f.parentId,
            'order_index': f.orderIndex,
          },
        )
        .toList();
    await DataManager.instance.saveResourceFoldersForCategory('exam', rows);
    return created;
  }

  double _folderTreeLeftInset(int depth) {
    return depth * 10.0;
  }

  double _folderTreeNavRowLeftInset(int depth) {
    if (_currentCategory == 'exam') return 0;
    return _folderTreeLeftInset(depth);
  }

  double _folderTreeRowOuterPaddingLeft([double leftInset = 0]) {
    return FabTabBarTokens.previewAcademyGroupedRowPaddingHorizontal -
        18 +
        leftInset;
  }

  IconData _folderTreeIcon({
    required int depth,
    required bool selected,
    required bool hasChildren,
  }) {
    return selected ? Icons.folder : Icons.folder_outlined;
  }

  TextStyle _folderTreeLabelStyle({
    required PreviewAcademyPanelStyle panelStyle,
    required bool selected,
    required int depth,
  }) {
    final color = selected ? _rsAccent : panelStyle.title;
    return TextStyle(
      color: color,
      fontWeight: FontWeight.w600,
      fontSize: FabTabBarTokens.fabBarLabelFontSize,
      letterSpacing: -0.1,
    );
  }

  // ignore: unused_element
  void _reorderSiblings(
      {required _ResourceFolder target, required _ResourceFolder incoming}) {
    // 매니저 앱/백엔드 연동 시 재사용. 사용자 앱 UI에서는 호출하지 않음.
    final parent = target.parentId;
    final siblings = _childFoldersOf(parent);
    final minIndex = siblings
        .map((e) => e.orderIndex ?? 0)
        .fold<int>(0, (a, b) => a < b ? a : b);
    final maxIndex = siblings
        .map((e) => e.orderIndex ?? 0)
        .fold<int>(0, (a, b) => a > b ? a : b);
    // 기본 인덱스 부여
    for (int i = 0; i < siblings.length; i++) {
      final idx = _folders.indexWhere((x) => x.id == siblings[i].id);
      if (idx != -1) _folders[idx] = _folders[idx].copyWith(orderIndex: i);
    }
    // incoming을 target 위치로 이동
    final from = siblings.indexWhere((x) => x.id == incoming.id);
    final to = siblings.indexWhere((x) => x.id == target.id);
    if (from == -1 || to == -1) return;
    final ordered = List<_ResourceFolder>.from(siblings);
    final moved = ordered.removeAt(from);
    ordered.insert(to, moved);
    // 반영
    for (int i = 0; i < ordered.length; i++) {
      final idx = _folders.indexWhere((x) => x.id == ordered[i].id);
      if (idx != -1) _folders[idx] = _folders[idx].copyWith(orderIndex: i);
    }
    setState(() {});
    _saveLayout();
  }

  // ignore: unused_element
  void _moveToAsChild(
      {required _ResourceFolder targetParent,
      required _ResourceFolder incoming}) {
    // 매니저 앱/백엔드 연동 시 재사용. 사용자 앱 UI에서는 호출하지 않음.
    // 부모만 바꾸고, 마지막 인덱스로 부여
    final childList = _childFoldersOf(targetParent.id);
    final nextIndex = childList.isEmpty
        ? 0
        : (childList
                .map((e) => e.orderIndex ?? 0)
                .reduce((a, b) => a > b ? a : b) +
            1);
    final idx = _folders.indexWhere((x) => x.id == incoming.id);
    if (idx != -1) {
      _folders[idx] = _folders[idx]
          .copyWith(parentId: targetParent.id, orderIndex: nextIndex);
    }
    setState(() {});
    _saveLayout();
  }

  // ignore: unused_element
  Future<void> _handleEditFolder(_ResourceFolder folder) async {
    // 매니저 앱/백엔드 연동 시 재사용. 사용자 앱 UI에서는 호출하지 않음.
    final result = await showDialog<_ResourceFolder>(
      context: context,
      builder: (ctx) => _FolderEditDialog(initial: folder),
    );
    if (result != null) {
      setState(() {
        final idx = _folders.indexWhere((x) => x.id == folder.id);
        if (idx != -1) {
          _folders[idx] = result.copyWith(
              parentId: folder.parentId, orderIndex: folder.orderIndex);
        }
      });
      await _saveLayout();
    }
  }

  // ignore: unused_element
  Future<void> _handleDeleteFolder(_ResourceFolder folder) async {
    // 매니저 앱/백엔드 연동 시 재사용. 사용자 앱 UI에서는 호출하지 않음.
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: context.yggSurfaceBase,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: const Text('삭제 확인',
            style: TextStyle(color: _rsText, fontWeight: FontWeight.w900)),
        content: Text('"${folder.name}" 폴더를 삭제할까요?',
            style: const TextStyle(color: _rsTextSub)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            style: TextButton.styleFrom(foregroundColor: _rsTextSub),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFB74C4C)),
            child: const Text('삭제', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirm == true) {
      setState(() {
        _folders.removeWhere((x) => x.id == folder.id);
      });
      await _saveLayout();
    }
  }

  Widget _buildFolderTreeDecoratedPanel() {
    final rootFolders = _childFoldersOf(null);
    return SharedFolderTreePanel(
      title: '폴더',
      nodes: _buildSharedFolderTreeNodes(null, 0),
      trailingNodes: [
        SharedFolderTreeNode(
          id: '__FAVORITES__',
          label: '즐겨찾기',
          icon: Icons.bookmark_border,
          selectedIcon: Icons.bookmark,
        ),
      ],
      selectedNodeId: _selectedFolderIdForTree,
      expandedNodeIds: _expandedFolderIds,
      accentColor: _rsAccent,
      onToggleExpanded: (node) {
        if (node.children.isEmpty) return;
        setState(() {
          if (_expandedFolderIds.contains(node.id)) {
            _expandedFolderIds.remove(node.id);
          } else {
            _expandedFolderIds.add(node.id);
          }
        });
      },
      onNodeTap: _handleSharedFolderTreeNodeTap,
      wrapNodeRow: _wrapSharedFolderTreeNodeRow,
      listBottomPadding: 8,
      emptyMessage: rootFolders.isEmpty ? '표시할 폴더가 없습니다.' : null,
    );
  }

  List<SharedFolderTreeNode> _buildSharedFolderTreeNodes(
    String? parentId,
    int depth,
  ) {
    final folders = _childFoldersOf(parentId);
    final isExam = _currentCategory == 'exam';
    return [
      for (var i = 0; i < folders.length; i++)
        SharedFolderTreeNode(
          id: folders[i].id,
          label: folders[i].name,
          icon: Icons.folder_outlined,
          selectedIcon: Icons.folder,
          rowStyle: isExam && depth == 0
              ? SharedFolderTreeRowStyle.section
              : SharedFolderTreeRowStyle.pill,
          showDividerWhenCollapsed: isExam && depth == 0,
          showDividerAfter: isExam && depth > 0 && i == folders.length - 1,
          rowHeight: isExam && depth == 0 ? 56 : null,
          data: folders[i],
          children: _buildSharedFolderTreeNodes(folders[i].id, depth + 1),
        ),
    ];
  }

  void _handleSharedFolderTreeNodeTap(SharedFolderTreeNode node) {
                          setState(() {
      _selectedFolderIdForTree = node.id;
      if (node.children.isNotEmpty) {
        if (_expandedFolderIds.contains(node.id)) {
          _expandedFolderIds.remove(node.id);
                              } else {
          _expandedFolderIds.add(node.id);
        }
      }
    });
    if (_currentCategory == 'exam') {
      unawaited(_reloadExamPresetsForSelectedFolder());
    }
  }

  Widget _wrapSharedFolderTreeNodeRow(
    BuildContext context,
    SharedFolderTreeNode node,
    int depth,
    Widget row,
  ) {
    final folder = node.data;
    if (folder is! _ResourceFolder) return row;

                            return DragTarget<_ResourceFile>(
                              onWillAccept: (incomingFile) {
        final ok = incomingFile != null && _acceptsResourceFileDrop(folder.id);
        if (ok) {
          setState(() => _fileDropTargetFolderId = folder.id);
        }
                                return ok;
                              },
                              onAcceptWithDetails: (details) async {
        if (!_acceptsResourceFileDrop(folder.id)) return;
                                final incoming = details.data;
        final idx = _files.indexWhere((x) => x.id == incoming.id);
                                if (idx != -1) {
                                  final prevParent = _files[idx].parentId;
          final childList = _childFilesOf(folder.id);
                                  final nextIndex = childList.isEmpty
                                      ? 0
                                      : (childList
                                              .map((e) => e.orderIndex ?? 0)
                                              .reduce((a, b) => a > b ? a : b) +
                                          1);
                                  setState(() {
                                    _files[idx] = _files[idx].copyWith(
              parentId: folder.id,
              orderIndex: nextIndex,
            );
                                    _fileDropTargetFolderId = null;
                                  });
          await DataManager.instance
              .saveResourceFile({'id': incoming.id, 'parent_id': folder.id});
          await _persistFileOrderForParent(folder.id);
          if (prevParent != folder.id) {
            await _persistFileOrderForParent(prevParent);
                                  }
                                }
                              },
                              onLeave: (_) => setState(() {
        if (_fileDropTargetFolderId == folder.id) {
                                  _fileDropTargetFolderId = null;
        }
                              }),
                              builder: (context, candFiles, rejFiles) {
        final active = _fileDropTargetFolderId == folder.id &&
            candFiles.isNotEmpty &&
            node.rowStyle == SharedFolderTreeRowStyle.pill;
        if (!active) return row;
                                return Stack(
                                  children: [
            row,
            Positioned.fill(
              child: IgnorePointer(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    FabTabBarTokens.previewAcademyGroupedRowPaddingHorizontal -
                        18 +
                        depth * 10.0,
                    0,
                    12,
                    0,
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: _rsAccent.withOpacity(0.55),
                        width: 1.5,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildExamFolderTreeRow({
    required PreviewAcademyPanelStyle panelStyle,
    required bool selected,
    required String label,
    required VoidCallback onTap,
    required bool hasChildren,
    required bool isExpanded,
    double leftInset = 0,
    bool showDivider = true,
  }) {
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;
    final dividerColor =
        isDark ? Colors.white.withOpacity(0.08) : const Color(0xFFE5E5E5);
    final labelColor = selected
        ? (isDark ? Colors.white : const Color(0xFF1A1A1A))
        : (isDark ? panelStyle.hint : const Color(0xFF666666));
    final chevronColor =
        isDark ? Colors.white.withOpacity(0.72) : const Color(0xFF1A1A1A);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            _folderTreeRowOuterPaddingLeft(leftInset),
            0,
            12,
            showDivider ? 0 : _folderTreeItemSpacing,
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              hoverColor: Colors.transparent,
              splashColor: Colors.transparent,
              highlightColor: Colors.transparent,
              child: Padding(
                                        padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: _folderTreeNavRowPaddingVertical,
                ),
                                        child: Row(
                                          children: [
                    const SizedBox(width: _folderTreeLeadingWidth),
                    const SizedBox(width: 2),
                                            Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: labelColor,
                          fontWeight: FontWeight.w400,
                          fontSize: FabTabBarTokens.fabBarLabelFontSize,
                          letterSpacing: -0.1,
                                                      ),
                                                    ),
                                                  ),
                    if (hasChildren)
                      Icon(
                        isExpanded ? Icons.expand_more : Icons.chevron_right,
                        size: 20,
                        color: chevronColor,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (showDivider) Divider(height: 1, thickness: 1, color: dividerColor),
      ],
    );
  }

  Widget _buildFolderTreeNavRow({
    required PreviewAcademyPanelStyle panelStyle,
    required bool selected,
    required String label,
    required IconData icon,
    required VoidCallback onTap,
    double leftInset = 0,
    int depth = 0,
    Widget? leading,
  }) {
    final brightness = Theme.of(context).brightness;
    final iconColor = selected ? _rsAccent : panelStyle.title.withOpacity(0.92);
    final labelStyle = _folderTreeLabelStyle(
      panelStyle: panelStyle,
      selected: selected,
      depth: depth,
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        _folderTreeRowOuterPaddingLeft(leftInset),
        0,
        12,
        _folderTreeItemSpacing,
      ),
                                              child: Material(
        color: Colors.transparent,
                                                child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          hoverColor: Colors.transparent,
          splashColor: Colors.transparent,
          child: Ink(
            decoration: BoxDecoration(
              color: selected
                  ? FabTabBarTokens.fabHighlightPillFill(brightness)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(999),
            ),
            padding: const EdgeInsets.symmetric(
              horizontal: 8,
              vertical: _folderTreeNavRowPaddingVertical,
            ),
            child: Row(
              children: [
                if (leading != null) ...[
                  leading,
                  const SizedBox(width: 2),
                ],
                Icon(icon, size: 20, color: iconColor),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: labelStyle,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTextbookStyleFolderTreeRow({
    required PreviewAcademyPanelStyle panelStyle,
    required _ResourceFolder folder,
    required int depth,
    required bool isSelected,
    required bool isExpanded,
    required bool hasChildren,
    required List<_ResourceFile?> candFiles,
    bool trailingSectionDivider = false,
  }) {
    final active = _fileDropTargetFolderId == folder.id && candFiles.isNotEmpty;
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;
    final dividerColor =
        isDark ? Colors.white.withOpacity(0.08) : const Color(0xFFE5E5E5);

    Widget row = Stack(
                                            children: [
        _buildFolderTreeNavRow(
          panelStyle: panelStyle,
          selected: isSelected,
          label: folder.name,
          icon: _folderTreeIcon(
            depth: depth,
            selected: isSelected,
            hasChildren: hasChildren,
          ),
          leftInset: _folderTreeNavRowLeftInset(depth),
          depth: depth,
          leading: hasChildren
              ? InkWell(
                                                  onTap: () => setState(() {
                                                    if (isExpanded) {
                      _expandedFolderIds.remove(folder.id);
                                                    } else {
                      _expandedFolderIds.add(folder.id);
                                                    }
                                                  }),
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                                                  child: Icon(
                      isExpanded ? Icons.expand_more : Icons.chevron_right,
                      size: 16,
                      color: panelStyle.icon,
                    ),
                  ),
                )
              : const SizedBox(width: _folderTreeLeadingWidth),
          onTap: () {
            setState(() {
              _selectedFolderIdForTree = folder.id;
              if (hasChildren) {
                if (isExpanded) {
                  _expandedFolderIds.remove(folder.id);
                } else {
                  _expandedFolderIds.add(folder.id);
                }
              }
            });
            if (_currentCategory == 'exam') {
              unawaited(_reloadExamPresetsForSelectedFolder());
            }
          },
        ),
        if (active)
          Positioned.fill(
            child: IgnorePointer(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  _folderTreeRowOuterPaddingLeft(
                    _folderTreeNavRowLeftInset(depth),
                  ),
                  _folderTreeHighlightInsetVertical,
                  12,
                  _folderTreeHighlightInsetVertical,
                ),
                                            child: DecoratedBox(
                                                decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                                              border: Border.all(
                      color: _rsAccent.withOpacity(0.55),
                      width: 1.5,
                    ),
                  ),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                );

    if (!trailingSectionDivider) return row;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        row,
        Divider(height: 1, thickness: 1, color: dividerColor),
      ],
    );
  }

  List<Widget> _buildFolderTreeFolderEntries({
    required String? parentId,
    required int depth,
    required PreviewAcademyPanelStyle panelStyle,
  }) {
    final folders = _childFoldersOf(parentId);
    return [
      for (var i = 0; i < folders.length; i++)
        _buildFolderTreeFolderEntry(
          folder: folders[i],
          depth: depth,
          panelStyle: panelStyle,
          isLastAmongSiblings: i == folders.length - 1,
        ),
    ];
  }

  Widget _buildFolderTreeFolderEntry({
    required _ResourceFolder folder,
    required int depth,
    required PreviewAcademyPanelStyle panelStyle,
    required bool isLastAmongSiblings,
  }) {
    final childFolders = _childFoldersOf(folder.id);
    final isExpanded = _expandedFolderIds.contains(folder.id);
    final isSelected = _selectedFolderIdForTree == folder.id;
    final isExam = _currentCategory == 'exam';
    final useExamTopLevelStyle = isExam && depth == 0;
    final hasChildren = childFolders.isNotEmpty;

    void onFolderRowTap() {
      setState(() {
        _selectedFolderIdForTree = folder.id;
        if (hasChildren) {
          if (isExpanded) {
            _expandedFolderIds.remove(folder.id);
          } else {
            _expandedFolderIds.add(folder.id);
          }
        }
      });
      if (_currentCategory == 'exam') {
        unawaited(_reloadExamPresetsForSelectedFolder());
      }
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DragTarget<_ResourceFile>(
          onWillAccept: (incomingFile) {
            final ok =
                incomingFile != null && _acceptsResourceFileDrop(folder.id);
            if (ok) {
              setState(() => _fileDropTargetFolderId = folder.id);
            }
            return ok;
          },
          onAcceptWithDetails: (details) async {
            if (!_acceptsResourceFileDrop(folder.id)) return;
            final incoming = details.data;
            final idx = _files.indexWhere((x) => x.id == incoming.id);
            if (idx != -1) {
              final prevParent = _files[idx].parentId;
              final childList = _childFilesOf(folder.id);
              final nextIndex = childList.isEmpty
                  ? 0
                  : (childList
                          .map((e) => e.orderIndex ?? 0)
                          .reduce((a, b) => a > b ? a : b) +
                      1);
              setState(() {
                _files[idx] = _files[idx].copyWith(
                  parentId: folder.id,
                  orderIndex: nextIndex,
                );
                _fileDropTargetFolderId = null;
              });
              await DataManager.instance.saveResourceFile(
                  {'id': incoming.id, 'parent_id': folder.id});
              await _persistFileOrderForParent(folder.id);
              if (prevParent != folder.id) {
                await _persistFileOrderForParent(prevParent);
              }
            }
          },
          onLeave: (_) => setState(() {
            if (_fileDropTargetFolderId == folder.id) {
              _fileDropTargetFolderId = null;
            }
          }),
          builder: (context, candFiles, rejFiles) {
            if (useExamTopLevelStyle) {
              return _buildExamFolderTreeRow(
                panelStyle: panelStyle,
                selected: isSelected,
                label: folder.name,
                hasChildren: hasChildren,
                isExpanded: isExpanded,
                showDivider: isExam && !isExpanded,
                onTap: onFolderRowTap,
              );
            }

            return _buildTextbookStyleFolderTreeRow(
              panelStyle: panelStyle,
              folder: folder,
              depth: depth,
              isSelected: isSelected,
              isExpanded: isExpanded,
              hasChildren: hasChildren,
              candFiles: candFiles,
              trailingSectionDivider:
                  isExam && depth > 0 && isLastAmongSiblings,
              );
            },
          ),
        if (hasChildren)
          AnimatedSize(
            duration: _folderTreeExpandDuration,
            curve: _folderTreeExpandCurve,
            alignment: Alignment.topCenter,
            clipBehavior: Clip.hardEdge,
            child: isExpanded
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _buildFolderTreeFolderEntries(
                      parentId: folder.id,
                      depth: depth + 1,
                      panelStyle: panelStyle,
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
      ],
    );
  }

  Widget _buildTextbooksTreeLayout(int tabSlot) {
    return _buildFolderContentGrid(tabSlot);
  }

  Widget _buildFolderTreePanel(PreviewAcademyPanelStyle panelStyle) {
    final rootFolders = _childFoldersOf(null);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            FabTabBarTokens.previewAcademyGroupedRowPaddingHorizontal - 6,
            20,
            FabTabBarTokens.previewAcademyGroupedRowPaddingHorizontal,
            _folderTreeTitleListGap,
          ),
                  child: Text(
            '폴더',
                    style: TextStyle(
              color: panelStyle.title,
              fontWeight: FontWeight.w600,
              fontSize: FabTabBarTokens.fabBarLabelFontSize,
            ),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(bottom: 8),
            children: [
              ..._buildFolderTreeFolderEntries(
                parentId: null,
                depth: 0,
                panelStyle: panelStyle,
              ),
              if (rootFolders.isNotEmpty)
                const SizedBox(height: _folderTreeItemSpacing),
              _buildFolderTreeNavRow(
                panelStyle: panelStyle,
                selected: _selectedFolderIdForTree == '__FAVORITES__',
                label: '즐겨찾기',
                icon: _selectedFolderIdForTree == '__FAVORITES__'
                    ? Icons.bookmark
                    : Icons.bookmark_border,
                leading: const SizedBox(width: _folderTreeLeadingWidth),
                onTap: () {
                  setState(() => _selectedFolderIdForTree = '__FAVORITES__');
                  if (_currentCategory == 'exam') {
                    unawaited(_reloadExamPresetsForSelectedFolder());
                  }
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildFolderContentGrid(int tabSlot) {
    if (_currentCategory == 'exam') {
      return _buildExamPresetGrid(tabSlot);
    }
    final files = _childFilesOf(_selectedFolderIdForTree);
    final gridScrollCtrl = _gridScrollCtrls[tabSlot];
    final isOther = _currentCategory == 'other';
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 16, 0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isTextbook = _currentCategory == 'textbook';
          final double spacing =
              isTextbook || isOther ? _textbookGridSpacing : 16.0;
          final int cols;
          final double gridCardWidth;
          final double gridWidth;
          if (isTextbook || isOther) {
            final layout = _fillWidthResourceGridLayout(constraints.maxWidth);
            cols = layout.columns;
            gridCardWidth = layout.cardWidth;
            gridWidth = constraints.maxWidth;
          } else {
            gridCardWidth = 290.0;
            cols = (constraints.maxWidth / (gridCardWidth + spacing))
                .floor()
                .clamp(1, 999);
            gridWidth = (cols * gridCardWidth) + ((cols - 1) * spacing);
          }
          final double baseCardHeight = isTextbook
              ? (gridCardWidth * _textbookCoverA4Ratio +
                  _textbookCardMetaHeight)
              : (isOther ? gridCardWidth : 170.0);
          final bool showPrintTest = isTextbook && _kShowBookPrintTestControls;
          final double printBarHeight = showPrintTest ? 36.0 : 0.0;
          final double printBarGap = showPrintTest ? 8.0 : 0.0;
          final double gridCardHeight =
              baseCardHeight + printBarGap + printBarHeight;
          Widget buildCardCell(_ResourceFile fi) {
            if (isOther) {
              return SizedBox(
                width: double.infinity,
                height: baseCardHeight,
                child: _buildOtherDocumentCard(fi),
              );
            }
            final card = SizedBox(
              width: double.infinity,
              height: baseCardHeight,
              child: _GridFileCard(file: fi, resStateOverride: this),
            );
            if (!showPrintTest) return card;
            return Column(
              children: [
                card,
                SizedBox(height: printBarGap),
                _BookPrintTestBar(
                  key: ValueKey('${fi.id}#print'),
                  width: gridCardWidth,
                  height: printBarHeight,
                  onPrint: (range) => _printBookRange(fi, range),
                ),
              ],
            );
          }

          Widget buildFeedbackCell(_ResourceFile fi) {
            final normal = buildCardCell(fi);
            return ValueListenableBuilder<bool>(
              valueListenable: isTextbookDraggingOverLeftSideSheet,
              builder: (context, hoveringSideSheet, _) {
                final payload = activeTextbookDragPayload.value;
                final bool compact = hoveringSideSheet &&
                    payload != null &&
                    payload.bookId == fi.id;
                if (!compact) return normal;
                return Align(
                  alignment: Alignment.topLeft,
                    child: _buildCompactTextbookDragFeedback(
                      fi,
                      maxWidth: gridCardWidth,
                  ),
                );
              },
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 폴더 설명은 상단 행(과정 버튼 옆)으로 이동했으므로 여기서는 렌더링하지 않음
              Expanded(
                child: Align(
                  alignment: Alignment.topLeft,
                  child: MouseRegion(
                    cursor: _printPickMode
                        ? SystemMouseCursors.copy
                        : SystemMouseCursors.basic,
                    child: SizedBox(
                      width: gridWidth,
                      child: ScrollConfiguration(
                        behavior: ScrollConfiguration.of(context)
                            .copyWith(scrollbars: false),
                        child: AnimatedReorderableGrid<_ResourceFile>(
                          items: files,
                          itemId: (file) => file.id,
                          itemBuilder: (context, file) => buildCardCell(file),
                          feedbackBuilder: (context, file) =>
                              buildFeedbackCell(file),
                          cardWidth: gridCardWidth,
                          cardHeight: gridCardHeight,
                          spacing: spacing,
                          columns: cols,
                          dragAnchorStrategy: pointerDragAnchorStrategy,
                          scrollController: gridScrollCtrl,
                          scrollTopPadding: (_currentCategory == 'textbook' ||
                                  _currentCategory == 'other')
                              ? _resourcesPageTitleBandHeight
                              : 0,
                          scrollBottomPadding:
                              FabTabBarTokens.fabStyleScreenTabBarBottomPadding,
                          animationDuration: const Duration(milliseconds: 180),
                          animationCurve: Curves.easeOutCubic,
                          onDragStarted: (file) =>
                              _setActiveTextbookDragPayload(file),
                          onDragEnded: (_) => _clearActiveTextbookDragPayload(),
                          onReorder: (file, targetIndex) async {
                            if (files.isEmpty) return;
                            final ordered = List<_ResourceFile>.from(files);
                            final fromIdx =
                                ordered.indexWhere((x) => x.id == file.id);
                            if (fromIdx == -1) return;
                            final moved = ordered.removeAt(fromIdx);
                            final insertAt =
                                targetIndex.clamp(0, ordered.length);
                            ordered.insert(insertAt, moved);
                            for (int i = 0; i < ordered.length; i++) {
                              final gIdx = _files
                                  .indexWhere((x) => x.id == ordered[i].id);
                              if (gIdx != -1 && _files[gIdx].orderIndex != i) {
                                _files[gIdx] =
                                    _files[gIdx].copyWith(orderIndex: i);
                              }
                            }
                            setState(() {});
                            if (_selectedFolderIdForTree != '__FAVORITES__') {
                              await _persistFileOrderForParent(
                                  _selectedFolderIdForTree);
                            }
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildExamPresetGrid(int tabSlot) {
    final gridScrollCtrl = _gridScrollCtrls[tabSlot];
    const double spacing = _textbookGridSpacing;
    final selection = parseExamFolderSelection(_selectedFolderIdForTree);

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 16, 0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final layout = _fillWidthResourceGridLayout(constraints.maxWidth);
          final cols = layout.columns;
          final gridCardWidth = layout.cardWidth;
          final gridCardHeight = gridCardWidth;
          final gridWidth = constraints.maxWidth;
          final presets = _examPresets;
          final mock = selection?.isMock == true;
          final mockCards = _mockExamCards;
          final cardCount = mock ? mockCards.length : presets.length;
          final rowCount = cardCount == 0 ? 0 : (cardCount / cols).ceil();
          final baseContentHeight = rowCount == 0
              ? gridCardHeight
              : (rowCount * gridCardHeight) + ((rowCount - 1) * spacing);
          final contentHeight = baseContentHeight +
              _resourcesPageTitleBandHeight +
              FabTabBarTokens.fabStyleScreenTabBarBottomPadding;

          Widget buildScrollChild() {
            if (selection == null) {
              return SizedBox(
                width: gridWidth,
                height: contentHeight,
                child: Padding(
                  padding:
                      EdgeInsets.only(top: _resourcesPageTitleBandHeight + 48),
                  child: const Align(
                    alignment: Alignment.topCenter,
                    child: Text(
                      '폴더를 선택하세요.',
                      style: TextStyle(
                        color: Colors.white70,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              );
            }
            if (_examPresetsLoading) {
              return SizedBox(
                width: gridWidth,
                height: contentHeight,
                child: Padding(
                  padding:
                      EdgeInsets.only(top: _resourcesPageTitleBandHeight + 48),
                  child: const Align(
                    alignment: Alignment.topCenter,
                    child: YggLoadingIndicator(),
                  ),
                ),
              );
            }
            if (cardCount == 0) {
              return SizedBox(
                width: gridWidth,
                height: contentHeight,
                child: Padding(
                  padding:
                      EdgeInsets.only(top: _resourcesPageTitleBandHeight + 48),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: Text(
                      mock ? '등록된 모의고사가 없습니다.' : '연결된 프리셋이 없습니다.',
                      style: TextStyle(
                        color: Colors.white70,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              );
            }
            return SizedBox(
              width: gridWidth,
              height: contentHeight,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  if (mock)
                    for (int i = 0; i < mockCards.length; i++)
                      Positioned(
                        left: (i % cols) * (gridCardWidth + spacing),
                        top: _resourcesPageTitleBandHeight +
                            (i ~/ cols) * (gridCardHeight + spacing),
                        width: gridCardWidth,
                        height: gridCardHeight,
                        child: ExamPaperCard(
                          line1: mockCards[i].line1,
                          line2: mockCards[i].line2,
                          footer: _printPickMode
                              ? (_mockExamPresetByLinkKey
                                      .containsKey(mockCards[i].presetLinkKey)
                                  ? '탭하여 프리셋 인쇄'
                                  : '탭하여 원본 인쇄')
                              : kExamPaperCardFooter,
                          busy: _examPresetOpeningId == mockCards[i].id,
                          printPick: _printPickMode,
                          onTap: _printPickMode
                              ? () => unawaited(
                                    _handleMockExamPrint(mockCards[i]),
                                  )
                              : (mockCards[i].extracted
                                  ? () => unawaited(
                                        _openMockExamExplorer(mockCards[i]),
                                      )
                                  : null),
                          onOriginalTap: _printPickMode
                              ? null
                              : () => unawaited(
                                    _openMockExamStoredPdf(
                                      mockCards[i],
                                      kind: 'problem',
                                    ),
                                  ),
                          onSolutionTap: _printPickMode
                              ? null
                              : () => unawaited(
                                    _openMockExamStoredPdf(
                                      mockCards[i],
                                      kind: 'solution',
                                    ),
                                  ),
                        ),
                      ),
                  if (!mock)
                    for (int i = 0; i < presets.length; i++)
                      Positioned(
                        left: (i % cols) * (gridCardWidth + spacing),
                        top: _resourcesPageTitleBandHeight +
                            (i ~/ cols) * (gridCardHeight + spacing),
                        width: gridCardWidth,
                        height: gridCardHeight,
                        child: _buildExamPresetDragCell(
                          preset: presets[i],
                          gridCardWidth: gridCardWidth,
                          gridCardHeight: gridCardHeight,
                          busy: _examPresetOpeningId == presets[i].id,
                          printPick: _printPickMode,
                          onTap: () => unawaited(
                            _printPickMode
                                ? _handleExamPresetPrint(presets[i])
                                : _openExamPresetExplorer(presets[i]),
                          ),
                          onOriginalTap: _printPickMode
                              ? null
                              : () => unawaited(
                                    _openExamPresetOriginalPreview(presets[i]),
                                  ),
                        ),
                      ),
                ],
              ),
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: gridWidth,
                    child: ScrollConfiguration(
                      behavior: ScrollConfiguration.of(context)
                          .copyWith(scrollbars: false),
                      child: SingleChildScrollView(
                        clipBehavior: Clip.none,
                        controller: gridScrollCtrl,
                        child: buildScrollChild(),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _FileLinksDialog extends StatefulWidget {
  final _ResourceFile meta;
  final Map<String, String>? initialLinks;
  const _FileLinksDialog({required this.meta, this.initialLinks});
  @override
  State<_FileLinksDialog> createState() => _FileLinksDialogState();
}

class _FileLinksDialogState extends State<_FileLinksDialog> {
  List<String> _grades = [];
  final Map<String, TextEditingController> _bodyCtrls = {}; // 본문
  final Map<String, TextEditingController> _solutionCtrls = {}; // 해설
  final Map<String, TextEditingController> _answerCtrls = {}; // 정답
  final Map<String, String> _coverPaths = {}; // 표지 경로
  final Set<String> _coverUploadingGrades = <String>{};
  final Set<String> _expandedGrades = <String>{};
  bool _isLoadingGrades = true;
  String? _coverDragGrade;
  bool get _isCoverUploading => _coverUploadingGrades.isNotEmpty;
  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    var list = await _loadAnswerKeyGradeLabels();
    if (list.isEmpty &&
        widget.initialLinks != null &&
        widget.initialLinks!.isNotEmpty) {
      final derived = <String>{};
      for (final k in widget.initialLinks!.keys) {
        final i = k.indexOf('#');
        final name = (i > 0 ? k.substring(0, i) : k).trim();
        if (name.isNotEmpty) derived.add(name);
      }
      list = derived.toList();
      list.sort();
    }
    _grades = list;
    for (final c in _bodyCtrls.values) {
      c.dispose();
    }
    for (final c in _solutionCtrls.values) {
      c.dispose();
    }
    for (final c in _answerCtrls.values) {
      c.dispose();
    }
    _bodyCtrls.clear();
    _solutionCtrls.clear();
    _answerCtrls.clear();
    _expandedGrades.clear();
    _coverPaths.clear();
    for (final g in _grades) {
      final body = widget.initialLinks?['$g#body'] ?? '';
      final sol = widget.initialLinks?['$g#sol'] ?? '';
      final ans = widget.initialLinks?['$g#ans'] ?? '';
      final cover = widget.initialLinks?['$g#cover'] ?? '';
      _bodyCtrls[g] = ImeAwareTextEditingController(text: body);
      _solutionCtrls[g] = ImeAwareTextEditingController(text: sol);
      _answerCtrls[g] = ImeAwareTextEditingController(text: ans);
      final coverTrim = cover.trim();
      if (coverTrim.isNotEmpty) {
        if (_isRemoteUrl(coverTrim) ||
            File(_normalizeLocalPath(coverTrim)).existsSync()) {
          _coverPaths[g] = coverTrim;
        }
      }
      if (body.trim().isNotEmpty ||
          sol.trim().isNotEmpty ||
          ans.trim().isNotEmpty) {
        _expandedGrades.add(g);
      }
    }
    _isLoadingGrades = false;
    if (mounted) setState(() {});
  }

  bool _isImagePath(String path) {
    if (_isRemoteUrl(path)) return true;
    final ext = p.extension(_normalizeLocalPath(path)).toLowerCase();
    const allowed = ['.png', '.jpg', '.jpeg', '.webp', '.gif'];
    return allowed.contains(ext);
  }

  static const String _coverBucket = 'resource-covers';

  Future<String?> _uploadCoverToSupabase(
      {required String grade, required String path}) async {
    try {
      final academyId = await TenantService.instance.getActiveAcademyId() ??
          await TenantService.instance.ensureActiveAcademy();
      final ext = p.extension(path).toLowerCase();
      final safeGrade = grade.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final safeExt = ext.isNotEmpty ? ext : '.png';
      final object =
          '$academyId/resource-covers/${widget.meta.id}_${safeGrade}_${DateTime.now().millisecondsSinceEpoch}$safeExt';
      final supa = Supabase.instance.client;
      await supa.storage.from(_coverBucket).upload(object, File(path));
      return supa.storage.from(_coverBucket).getPublicUrl(object);
    } catch (e, st) {
      // ignore: avoid_print
      print('[RES][cover upload] failed: $e\n$st');
      return null;
    }
  }

  Future<void> _setCoverForGrade(String grade, String path) async {
    final raw = path.trim();
    if (raw.isEmpty) return;
    if (_coverUploadingGrades.contains(grade)) {
      showAppSnackBar(context, '표지 업로드가 진행 중입니다.');
      return;
    }
    if (_isRemoteUrl(raw)) {
      setState(() {
        _coverPaths[grade] = raw;
      });
      return;
    }
    final localPath = _normalizeLocalPath(raw);
    if (!_isImagePath(localPath)) {
      showAppSnackBar(context, '이미지 파일만 등록할 수 있어요.');
      return;
    }
    setState(() {
      _coverPaths[grade] = localPath;
      _coverUploadingGrades.add(grade);
    });
    final uploadedUrl =
        await _uploadCoverToSupabase(grade: grade, path: localPath);
    if (!mounted) return;
    setState(() {
      _coverUploadingGrades.remove(grade);
      if (uploadedUrl != null && uploadedUrl.isNotEmpty) {
        _coverPaths[grade] = uploadedUrl;
      }
    });
    if (uploadedUrl == null || uploadedUrl.isEmpty) {
      showAppSnackBar(context, '표지 업로드 실패: 로컬 경로로 유지됩니다.');
    } else {
      showAppSnackBar(context, '표지 업로드 완료');
    }
  }

  Future<void> _pickCoverForGrade(String grade) async {
    final typeGroup = XTypeGroup(
        label: 'image', extensions: ['png', 'jpg', 'jpeg', 'webp', 'gif']);
    final f = await openFile(acceptedTypeGroups: [typeGroup]);
    if (f == null) return;
    await _setCoverForGrade(grade, f.path);
  }

  @override
  void dispose() {
    for (final c in _bodyCtrls.values) {
      c.dispose();
    }
    for (final c in _solutionCtrls.values) {
      c.dispose();
    }
    for (final c in _answerCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: context.yggSurfaceBase,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      title: const Text('링크 등록',
          style: TextStyle(color: _rsText, fontWeight: FontWeight.w900)),
      content: SizedBox(
        width: 648,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_isLoadingGrades)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(child: YggLoadingIndicator()),
              )
            else if (_grades.isEmpty)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: _rsPanelBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _rsBorder),
                ),
                child: const Text(
                  '등록된 과정이 없습니다.\n오른쪽 슬라이드에서 과정을 추가한 뒤 다시 시도하세요.',
                  style: TextStyle(
                      color: _rsTextSub,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      height: 1.4),
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 588),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _grades.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final grade = _grades[index];
                    final isExpanded = _expandedGrades.contains(grade);
                    final hasCover =
                        (_coverPaths[grade]?.trim().isNotEmpty ?? false);
                    final isCoverDrag = _coverDragGrade == grade;
                    final isUploading = _coverUploadingGrades.contains(grade);
                    return Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: _rsPanelBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: _rsBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () {
                                    setState(() {
                                      if (isExpanded) {
                                        _expandedGrades.remove(grade);
                                      } else {
                                        _expandedGrades.add(grade);
                                      }
                                    });
                                  },
                                  child: Row(
                                    children: [
                                      Checkbox(
                                        value: isExpanded,
                                        onChanged: (value) {
                                          setState(() {
                                            if (value == true) {
                                              _expandedGrades.add(grade);
                                            } else {
                                              _expandedGrades.remove(grade);
                                            }
                                          });
                                        },
                                        activeColor: _rsAccent,
                                        checkColor: _rsText,
                                        materialTapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                        visualDensity: VisualDensity.compact,
                                      ),
                                      const Icon(Icons.school,
                                          size: 16, color: _rsTextSub),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          grade,
                                          style: const TextStyle(
                                              color: _rsText,
                                              fontWeight: FontWeight.w900),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              DropTarget(
                                onDragEntered: (_) =>
                                    setState(() => _coverDragGrade = grade),
                                onDragExited: (_) => setState(() {
                                  if (_coverDragGrade == grade)
                                    _coverDragGrade = null;
                                }),
                                onDragDone: (detail) async {
                                  if (isUploading) {
                                    showAppSnackBar(
                                        context, '표지 업로드가 진행 중입니다.');
                                    return;
                                  }
                                  if (detail.files.isEmpty) return;
                                  final path = detail.files.first.path;
                                  if (path == null || path.isEmpty) {
                                    setState(() {
                                      if (_coverDragGrade == grade)
                                        _coverDragGrade = null;
                                    });
                                    return;
                                  }
                                  setState(() {
                                    if (_coverDragGrade == grade)
                                      _coverDragGrade = null;
                                  });
                                  await _setCoverForGrade(grade, path);
                                },
                                child: SizedBox(
                                  height: 30,
                                  child: OutlinedButton(
                                    onPressed: isUploading
                                        ? null
                                        : () => _pickCoverForGrade(grade),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: _rsText,
                                      side: BorderSide(
                                          color: isCoverDrag
                                              ? _rsAccent
                                              : _rsBorder),
                                      backgroundColor: _rsPanelBg,
                                      shape: const StadiumBorder(),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 12),
                                    ),
                                    child: Text(
                                      isUploading
                                          ? '업로드 중...'
                                          : (hasCover ? '표지 등록됨' : '표지 등록'),
                                      style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (isExpanded) ...[
                            const SizedBox(height: 10),
                            Row(children: [
                              DropTarget(
                                onDragDone: (detail) {
                                  if (detail.files.isEmpty) return;
                                  final xf = detail.files.first;
                                  final path = xf.path;
                                  if (path != null && path.isNotEmpty) {
                                    setState(
                                        () => _bodyCtrls[grade]!.text = path);
                                  }
                                },
                                child: _LinkActionButtons(
                                  controller: _bodyCtrls[grade]!,
                                  onNameSuggestion: (name) {},
                                  label: '본문',
                                  grade: grade,
                                  kindKey: 'body',
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: _bodyCtrls[grade],
                                  style: const TextStyle(
                                      color: _rsText,
                                      fontWeight: FontWeight.w700),
                                  cursorColor: _rsAccent,
                                  decoration: InputDecoration(
                                    hintText: '본문: https:// 또는 파일 경로',
                                    hintStyle:
                                        const TextStyle(color: _rsTextSub),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      borderSide:
                                          const BorderSide(color: _rsBorder),
                                    ),
                                    focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      borderSide: const BorderSide(
                                          color: _rsAccent, width: 1.4),
                                    ),
                                    filled: true,
                                    fillColor: _rsFieldBg,
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 10),
                                  ),
                                ),
                              ),
                            ]),
                            const SizedBox(height: 8),
                            Row(children: [
                              DropTarget(
                                onDragDone: (detail) {
                                  if (detail.files.isEmpty) return;
                                  final xf = detail.files.first;
                                  final path = xf.path;
                                  if (path != null && path.isNotEmpty) {
                                    setState(() =>
                                        _solutionCtrls[grade]!.text = path);
                                  }
                                },
                                child: _LinkActionButtons(
                                  controller: _solutionCtrls[grade]!,
                                  onNameSuggestion: (name) {},
                                  label: '해설',
                                  grade: grade,
                                  kindKey: 'sol',
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: _solutionCtrls[grade],
                                  style: const TextStyle(
                                      color: _rsText,
                                      fontWeight: FontWeight.w700),
                                  cursorColor: _rsAccent,
                                  decoration: InputDecoration(
                                    hintText: '해설: https:// 또는 파일 경로',
                                    hintStyle:
                                        const TextStyle(color: _rsTextSub),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      borderSide:
                                          const BorderSide(color: _rsBorder),
                                    ),
                                    focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      borderSide: const BorderSide(
                                          color: _rsAccent, width: 1.4),
                                    ),
                                    filled: true,
                                    fillColor: _rsFieldBg,
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 10),
                                  ),
                                ),
                              ),
                            ]),
                            const SizedBox(height: 8),
                            Row(children: [
                              DropTarget(
                                onDragDone: (detail) {
                                  if (detail.files.isEmpty) return;
                                  final xf = detail.files.first;
                                  final path = xf.path;
                                  if (path != null && path.isNotEmpty) {
                                    setState(
                                        () => _answerCtrls[grade]!.text = path);
                                  }
                                },
                                child: _LinkActionButtons(
                                  controller: _answerCtrls[grade]!,
                                  onNameSuggestion: (name) {},
                                  label: '정답',
                                  grade: grade,
                                  kindKey: 'ans',
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: _answerCtrls[grade],
                                  style: const TextStyle(
                                      color: _rsText,
                                      fontWeight: FontWeight.w700),
                                  cursorColor: _rsAccent,
                                  decoration: InputDecoration(
                                    hintText: '정답: https:// 또는 파일 경로',
                                    hintStyle:
                                        const TextStyle(color: _rsTextSub),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      borderSide:
                                          const BorderSide(color: _rsBorder),
                                    ),
                                    focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(10),
                                      borderSide: const BorderSide(
                                          color: _rsAccent, width: 1.4),
                                    ),
                                    filled: true,
                                    fillColor: _rsFieldBg,
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 10),
                                  ),
                                ),
                              ),
                            ]),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('취소', style: TextStyle(color: _rsTextSub)),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: _rsAccent),
          onPressed: _isCoverUploading
              ? null
              : () {
                  final links = <String, String>{};
                  for (final g in _grades) {
                    final body = _bodyCtrls[g]!.text.trim();
                    final ans = _answerCtrls[g]!.text.trim();
                    final sol = _solutionCtrls[g]!.text.trim();
                    if (body.isNotEmpty) links['$g#body'] = body;
                    if (ans.isNotEmpty) links['$g#ans'] = ans;
                    if (sol.isNotEmpty) links['$g#sol'] = sol;
                    final cover = _coverPaths[g]?.trim() ?? '';
                    if (cover.isNotEmpty) links['$g#cover'] = cover;
                  }
                  Navigator.pop(context, {'links': links});
                },
          child: const Text('완료'),
        ),
      ],
    );
  }
}

class _OtherFileLinksDialog extends StatefulWidget {
  final _ResourceFile meta;
  final Map<String, String>? initialLinks;
  const _OtherFileLinksDialog({required this.meta, this.initialLinks});

  @override
  State<_OtherFileLinksDialog> createState() => _OtherFileLinksDialogState();
}

class _OtherFileLinksDialogState extends State<_OtherFileLinksDialog> {
  final TextEditingController _pdfCtrl = ImeAwareTextEditingController();
  final TextEditingController _hwpCtrl = ImeAwareTextEditingController();
  String? _coverPath;
  bool _isPdfDrag = false;
  bool _isHwpDrag = false;
  bool _isCoverDrag = false;
  bool _isCoverUploading = false;
  static const String _coverBucket = 'resource-covers';

  @override
  void initState() {
    super.initState();
    final init = widget.initialLinks ?? const <String, String>{};
    _pdfCtrl.text = init['pdf']?.trim() ?? '';
    _hwpCtrl.text = init['hwp']?.trim() ?? '';
    final cover = init['cover']?.trim() ?? '';
    if (cover.isNotEmpty) {
      if (_isRemoteUrl(cover) ||
          File(_normalizeLocalPath(cover)).existsSync()) {
        _coverPath = cover;
      }
    }
  }

  @override
  void dispose() {
    _pdfCtrl.dispose();
    _hwpCtrl.dispose();
    super.dispose();
  }

  bool _isImagePath(String path) {
    if (_isRemoteUrl(path)) return true;
    final ext = p.extension(_normalizeLocalPath(path)).toLowerCase();
    const allowed = ['.png', '.jpg', '.jpeg', '.webp', '.gif'];
    return allowed.contains(ext);
  }

  Future<String?> _uploadCoverToSupabase({required String path}) async {
    try {
      final academyId = await TenantService.instance.getActiveAcademyId() ??
          await TenantService.instance.ensureActiveAcademy();
      final ext = p.extension(path).toLowerCase();
      final safeExt = ext.isNotEmpty ? ext : '.png';
      final object =
          '$academyId/resource-covers/${widget.meta.id}_other_${DateTime.now().millisecondsSinceEpoch}$safeExt';
      final supa = Supabase.instance.client;
      await supa.storage.from(_coverBucket).upload(object, File(path));
      return supa.storage.from(_coverBucket).getPublicUrl(object);
    } catch (e, st) {
      // ignore: avoid_print
      print('[RES][cover upload] failed: $e\n$st');
      return null;
    }
  }

  Future<void> _setCoverPath(String path) async {
    final raw = path.trim();
    if (raw.isEmpty) return;
    if (_isCoverUploading) {
      showAppSnackBar(context, '표지 업로드가 진행 중입니다.');
      return;
    }
    if (_isRemoteUrl(raw)) {
      setState(() => _coverPath = raw);
      return;
    }
    final localPath = _normalizeLocalPath(raw);
    if (!_isImagePath(localPath)) {
      showAppSnackBar(context, '이미지 파일만 등록할 수 있어요.');
      return;
    }
    setState(() {
      _coverPath = localPath;
      _isCoverUploading = true;
    });
    final uploadedUrl = await _uploadCoverToSupabase(path: localPath);
    if (!mounted) return;
    setState(() {
      _isCoverUploading = false;
      if (uploadedUrl != null && uploadedUrl.isNotEmpty) {
        _coverPath = uploadedUrl;
      }
    });
    if (uploadedUrl == null || uploadedUrl.isEmpty) {
      showAppSnackBar(context, '표지 업로드 실패: 로컬 경로로 유지됩니다.');
    } else {
      showAppSnackBar(context, '표지 업로드 완료');
    }
  }

  Future<void> _pickCover() async {
    final typeGroup = XTypeGroup(
        label: 'image', extensions: ['png', 'jpg', 'jpeg', 'webp', 'gif']);
    final f = await openFile(acceptedTypeGroups: [typeGroup]);
    if (f == null) return;
    await _setCoverPath(f.path);
  }

  Future<void> _pickFileFor(
      TextEditingController ctrl, List<String> extensions) async {
    final typeGroup = XTypeGroup(label: 'files', extensions: extensions);
    final file = await openFile(acceptedTypeGroups: [typeGroup]);
    if (file != null) {
      ctrl.text = file.path;
      (context as Element).markNeedsBuild();
    }
  }

  Widget _buildLinkRow({
    required String label,
    required TextEditingController controller,
    required List<String> extensions,
    required bool isDragging,
    required void Function(bool value) onDragChanged,
  }) {
    return Row(
      children: [
        SizedBox(
          width: 44,
          child: Text(label,
              style: const TextStyle(
                  color: _rsTextSub, fontWeight: FontWeight.w800)),
        ),
        Expanded(
          child: TextField(
            controller: controller,
            style: const TextStyle(color: _rsText, fontWeight: FontWeight.w700),
            cursorColor: _rsAccent,
            decoration: InputDecoration(
              hintText: '$label: https:// 또는 파일 경로',
              hintStyle: const TextStyle(color: _rsTextSub),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: _rsBorder),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: _rsAccent, width: 1.4),
              ),
              filled: true,
              fillColor: _rsFieldBg,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            ),
          ),
        ),
        const SizedBox(width: 8),
        DropTarget(
          onDragEntered: (_) => onDragChanged(true),
          onDragExited: (_) => onDragChanged(false),
          onDragDone: (detail) {
            if (detail.files.isEmpty) return;
            final xf = detail.files.first;
            final path = xf.path;
            if (path == null || path.isEmpty) {
              onDragChanged(false);
              return;
            }
            final ext = p.extension(path).toLowerCase().replaceFirst('.', '');
            if (!extensions.contains(ext)) {
              onDragChanged(false);
              showAppSnackBar(context, '$label 파일만 드롭할 수 있어요.');
              return;
            }
            controller.text = path;
            (context as Element).markNeedsBuild();
            onDragChanged(false);
          },
          child: SizedBox(
            height: 34,
            child: OutlinedButton.icon(
              onPressed: () => _pickFileFor(controller, extensions),
              icon: const Icon(Icons.folder_open, size: 16, color: _rsTextSub),
              label: const Text('파일'),
              style: OutlinedButton.styleFrom(
                foregroundColor: _rsText,
                side: BorderSide(color: isDragging ? _rsAccent : _rsBorder),
                backgroundColor: _rsPanelBg,
                shape: const StadiumBorder(),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: context.yggSurfaceBase,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      title: const Text('링크 등록',
          style: TextStyle(color: _rsText, fontWeight: FontWeight.w900)),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'PDF/HWP 파일을 최대 2개까지 연결할 수 있습니다.',
              style: TextStyle(
                  color: _rsTextSub, fontSize: 12, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            _buildLinkRow(
              label: 'PDF',
              controller: _pdfCtrl,
              extensions: const ['pdf'],
              isDragging: _isPdfDrag,
              onDragChanged: (v) => setState(() => _isPdfDrag = v),
            ),
            const SizedBox(height: 8),
            _buildLinkRow(
              label: 'HWP',
              controller: _hwpCtrl,
              extensions: const ['hwp', 'hwpx'],
              isDragging: _isHwpDrag,
              onDragChanged: (v) => setState(() => _isHwpDrag = v),
            ),
            const SizedBox(height: 14),
            const Text('표지',
                style: TextStyle(
                    color: _rsTextSub,
                    fontSize: 12,
                    fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            DropTarget(
              onDragEntered: (_) => setState(() => _isCoverDrag = true),
              onDragExited: (_) => setState(() => _isCoverDrag = false),
              onDragDone: (detail) async {
                if (detail.files.isEmpty) return;
                final xf = detail.files.first;
                final path = xf.path;
                setState(() => _isCoverDrag = false);
                if (path == null || path.isEmpty) return;
                await _setCoverPath(path);
              },
              child: InkWell(
                onTap: _isCoverUploading ? null : _pickCover,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  height: 80,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: _rsPanelBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                        color: _isCoverDrag ? _rsAccent : _rsBorder,
                        width: _isCoverDrag ? 1.6 : 1),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.image_outlined,
                          size: 18, color: _rsTextSub),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _isCoverUploading
                              ? '업로드 중...'
                              : (_coverPath != null &&
                                      _coverPath!.trim().isNotEmpty
                                  ? '표지 변경 또는 드롭'
                                  : '표지 추가 또는 드롭'),
                          style: const TextStyle(
                              color: _rsTextSub,
                              fontSize: 12,
                              fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (_coverPath != null && _coverPath!.trim().isNotEmpty)
                        Container(
                          width: 52,
                          height: 52,
                          decoration: () {
                            final provider = _coverImageProvider(_coverPath!);
                            return BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: _rsBorder, width: 1),
                              image: provider == null
                                  ? null
                                  : DecorationImage(
                                      image: provider, fit: BoxFit.cover),
                            );
                          }(),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('취소', style: TextStyle(color: _rsTextSub)),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: _rsAccent),
          onPressed: _isCoverUploading
              ? null
              : () {
                  final links = <String, String>{};
                  final pdf = _pdfCtrl.text.trim();
                  final hwp = _hwpCtrl.text.trim();
                  final cover = _coverPath?.trim() ?? '';
                  if (pdf.isNotEmpty) links['pdf'] = pdf;
                  if (hwp.isNotEmpty) links['hwp'] = hwp;
                  if (cover.isNotEmpty) links['cover'] = cover;
                  Navigator.pop(context, {'links': links});
                },
          child: const Text('완료'),
        ),
      ],
    );
  }
}

class _LinkActionButtons extends StatelessWidget {
  final TextEditingController controller;
  final void Function(String name) onNameSuggestion;
  final String label;
  final String grade;
  final String kindKey; // 'body' | 'ans' | 'sol'
  const _LinkActionButtons(
      {required this.controller,
      required this.onNameSuggestion,
      required this.label,
      required this.grade,
      required this.kindKey});
  @override
  Widget build(BuildContext context) {
    return Row(children: [
      SizedBox(
        height: 34,
        child: OutlinedButton.icon(
          onPressed: () async {
            final typeGroup = XTypeGroup(label: 'files', extensions: [
              'pdf',
              'hwp',
              'hwpx',
              'xlsx',
              'xls',
              'doc',
              'docx',
              'ppt',
              'pptx'
            ]);
            final file = await openFile(acceptedTypeGroups: [typeGroup]);
            if (file != null) {
              controller.text = file.path;
              // UI 즉시 반영 보장
              (context as Element).markNeedsBuild();
              onNameSuggestion(file.name);
            }
          },
          icon: const Icon(Icons.folder_open, size: 16, color: _rsTextSub),
          label: Text(label),
          style: OutlinedButton.styleFrom(
            foregroundColor: _rsText,
            side: const BorderSide(color: _rsBorder),
            backgroundColor: _rsPanelBg,
            shape: const StadiumBorder(),
          ),
        ),
      ),
      const SizedBox(width: 6),
      SizedBox(
        height: 34,
        child: OutlinedButton.icon(
          onPressed: () async {
            final out = await showDialog<String>(
              context: context,
              builder: (ctx) => PdfEditorDialog(
                initialInputPath: controller.text.trim().isEmpty
                    ? null
                    : controller.text.trim(),
                grade: grade,
                kindKey: kindKey,
              ),
            );
            if (out != null && out.isNotEmpty) {
              controller.text = out;
              (context as Element).markNeedsBuild();
            }
          },
          icon: const Icon(Icons.picture_as_pdf, size: 16, color: _rsTextSub),
          label: const Text('편집'),
          style: OutlinedButton.styleFrom(
            foregroundColor: _rsText,
            side: const BorderSide(color: _rsBorder),
            backgroundColor: _rsPanelBg,
            shape: const StadiumBorder(),
          ),
        ),
      ),
    ]);
  }
}

class _ResourcesCanvas extends StatefulWidget {
  final List<_ResourceFolder> folders;
  final List<_ResourceFile> files;
  final bool resizeMode;
  final bool editMode;
  final String? currentGrade;
  final void Function(String id, Offset position, Size canvasSize)
      onFolderMoved;
  final void Function(String id, Size newSize, Size canvasSize)?
      onFolderResized;
  final VoidCallback? onExitResizeMode;
  final VoidCallback? onMoveEnd;
  final VoidCallback? onResizeEnd;
  final void Function(String id, Offset position, Size canvasSize)? onFileMoved;
  final void Function(String id, Size newSize, Size canvasSize)? onFileResized;
  final void Function(int delta)? onScrollGrade;
  final void Function(String folderId)? onDeleteFolder;
  final void Function(String fileId)? onDeleteFile;
  final void Function(_ResourceFolder folder)? onEditFolder;
  final void Function(_ResourceFile file)? onEditFile;
  const _ResourcesCanvas(
      {required this.folders,
      required this.files,
      required this.resizeMode,
      required this.editMode,
      required this.currentGrade,
      required this.onFolderMoved,
      this.onFolderResized,
      this.onExitResizeMode,
      this.onMoveEnd,
      this.onResizeEnd,
      this.onFileMoved,
      this.onFileResized,
      this.onScrollGrade,
      this.onDeleteFolder,
      this.onDeleteFile,
      this.onEditFolder,
      this.onEditFile});

  @override
  State<_ResourcesCanvas> createState() => _ResourcesCanvasState();
}

class _ResourcesCanvasState extends State<_ResourcesCanvas> {
  Size _canvasSize = Size.zero;
  final GlobalKey _stackKey = GlobalKey();
  final Set<String> _selectedIds = <String>{}; // 'folder:ID' or 'file:ID'
  Offset? _panStartLocal;
  bool _isDraggingAny = false;

  bool _isSelectedFolder(String id) => _selectedIds.contains('folder:$id');
  bool _isSelectedFile(String id) => _selectedIds.contains('file:$id');
  void _toggleSelectFolder(String id) {
    setState(() {
      final key = 'folder:$id';
      if (_selectedIds.contains(key)) {
        _selectedIds.remove(key);
      } else {
        _selectedIds.add(key);
      }
    });
  }

  void _toggleSelectFile(String id) {
    setState(() {
      final key = 'file:$id';
      if (_selectedIds.contains(key)) {
        _selectedIds.remove(key);
      } else {
        _selectedIds.add(key);
      }
    });
  }

  Iterable<_ResourceFolder> _selectedFolders() =>
      widget.folders.where((f) => _isSelectedFolder(f.id));
  Iterable<_ResourceFile> _selectedFiles() =>
      widget.files.where((f) => _isSelectedFile(f.id));

  Offset _globalToCanvasLocal(Offset global) {
    final box = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return global;
    return box.globalToLocal(global);
  }

  Offset _applySnap(Offset pos, String id) {
    // New snap logic: compute X/Y independently, exclude currently moved group items
    const double gap = 8.0;
    const double threshold = 10.0;

    double currentWidth;
    double currentHeight;
    final folderMatch = widget.folders.where((x) => x.id == id).toList();
    if (folderMatch.isNotEmpty) {
      currentWidth = folderMatch.first.size.width;
      currentHeight = folderMatch.first.size.height;
    } else {
      final fileMatch = widget.files.where((x) => x.id == id).toList();
      if (fileMatch.isNotEmpty) {
        currentWidth = fileMatch.first.size.width;
        currentHeight = fileMatch.first.size.height;
      } else {
        currentWidth = 200;
        currentHeight = 60;
      }
    }

    final excludedIds = <String>{id};
    // Exclude selected group items (so anchor doesn't snap to its group)
    for (final key in _groupStartPositions.keys) {
      if (key.startsWith('folder:')) {
        excludedIds.add(key.substring('folder:'.length));
      } else if (key.startsWith('file:')) {
        excludedIds.add(key.substring('file:'.length));
      }
    }

    final xCandidates = <double>[];
    final yCandidates = <double>[];

    for (final f in widget.folders) {
      if (excludedIds.contains(f.id)) continue;
      final r = Rect.fromLTWH(
          f.position.dx, f.position.dy, f.size.width, f.size.height);
      // X candidates
      xCandidates.addAll([
        r.left - currentWidth - gap, // left of target
        r.right + gap, // right of target
        r.left, // align left edge
        r.right - currentWidth, // align right edge
        r.center.dx - currentWidth / 2, // align center X
      ]);
      // Y candidates
      yCandidates.addAll([
        r.top - currentHeight - gap, // above target
        r.bottom + gap, // below target
        r.top, // align top edge
        r.bottom - currentHeight, // align bottom edge
        r.center.dy - currentHeight / 2, // align center Y
      ]);
    }
    for (final fi in widget.files) {
      if (excludedIds.contains(fi.id)) continue;
      final r = Rect.fromLTWH(
          fi.position.dx, fi.position.dy, fi.size.width, fi.size.height);
      xCandidates.addAll([
        r.left - currentWidth - gap,
        r.right + gap,
        r.left,
        r.right - currentWidth,
        r.center.dx - currentWidth / 2,
      ]);
      yCandidates.addAll([
        r.top - currentHeight - gap,
        r.bottom + gap,
        r.top,
        r.bottom - currentHeight,
        r.center.dy - currentHeight / 2,
      ]);
    }

    double? snappedX;
    double minDx = double.infinity;
    for (final cx in xCandidates) {
      final dx = (pos.dx - cx).abs();
      if (dx < minDx && dx <= threshold) {
        minDx = dx;
        snappedX = cx;
      }
    }

    double? snappedY;
    double minDy = double.infinity;
    for (final cy in yCandidates) {
      final dy = (pos.dy - cy).abs();
      if (dy < minDy && dy <= threshold) {
        minDy = dy;
        snappedY = cy;
      }
    }

    return Offset(snappedX ?? pos.dx, snappedY ?? pos.dy);
  }

  // 마퀴(박스) 선택 상태
  bool _isMarqueeSelecting = false;
  Offset? _marqueeStart;
  Rect? _marqueeRect;
  void _beginMarquee(Offset local) {
    setState(() {
      _isMarqueeSelecting = true;
      _marqueeStart = local;
      _marqueeRect = Rect.fromLTWH(local.dx, local.dy, 0, 0);
    });
  }

  void _updateMarquee(Offset local) {
    if (!_isMarqueeSelecting || _marqueeStart == null) return;
    final a = _marqueeStart!;
    final rect = Rect.fromLTRB(
      math.min(a.dx, local.dx),
      math.min(a.dy, local.dy),
      math.max(a.dx, local.dx),
      math.max(a.dy, local.dy),
    );
    setState(() => _marqueeRect = rect);
  }

  void _endMarquee() {
    if (!_isMarqueeSelecting) return;
    final rect = _marqueeRect;
    setState(() {
      _isMarqueeSelecting = false;
      _marqueeStart = null;
      _marqueeRect = null;
      if (rect != null) {
        _selectedIds.clear();
        for (final f in widget.folders) {
          final r = Rect.fromLTWH(
              f.position.dx, f.position.dy, f.size.width, f.size.height);
          if (r.overlaps(rect)) _selectedIds.add('folder:${f.id}');
        }
        for (final fi in widget.files) {
          final r = Rect.fromLTWH(
              fi.position.dx, fi.position.dy, fi.size.width, fi.size.height);
          if (r.overlaps(rect)) _selectedIds.add('file:${fi.id}');
        }
      }
    });
  }

  // 그룹 드래그(실시간 미리보기)
  bool _groupDragActive = false;
  String? _groupDragAnchorKey; // 'folder:ID' or 'file:ID'
  Offset _groupDragDelta = Offset.zero;
  Offset? _groupDragAnchorBasePos;
  final Map<String, Offset> _groupStartPositions =
      <String, Offset>{}; // key -> start pos
  bool _isApplyingGroupEnd = false;
  // Snap guide lines while dragging
  double? _snapGuideX;
  double? _snapGuideY;
  void beginGroupDrag({required String anchorKey, required Offset basePos}) {
    setState(() {
      _groupDragActive = true;
      _groupDragAnchorKey = anchorKey;
      _groupDragAnchorBasePos = basePos;
      _groupDragDelta = Offset.zero;
      _isDraggingAny = true;
      _groupStartPositions.clear();
      // 앵커 포함 현재 선택된 모든 항목의 시작 좌표를 저장
      for (final f in _selectedFolders()) {
        _groupStartPositions['folder:${f.id}'] = f.position;
      }
      for (final fi in _selectedFiles()) {
        _groupStartPositions['file:${fi.id}'] = fi.position;
      }
      // 앵커가 선택되어 있지 않아도 앵커를 포함
      if (!_groupStartPositions.containsKey(anchorKey)) {
        if (anchorKey.startsWith('folder:')) {
          final id = anchorKey.substring('folder:'.length);
          final f = widget.folders.firstWhere((e) => e.id == id,
              orElse: () => _ResourceFolder(
                  id: '',
                  name: '',
                  color: null,
                  description: '',
                  position: basePos,
                  size: const Size(0, 0),
                  shape: 'rect'));
          _groupStartPositions[anchorKey] = f.position;
        } else if (anchorKey.startsWith('file:')) {
          final id = anchorKey.substring('file:'.length);
          final fi = widget.files.firstWhere((e) => e.id == id,
              orElse: () => _ResourceFile(
                  id: '',
                  name: '',
                  color: null,
                  position: basePos,
                  size: const Size(0, 0)));
          _groupStartPositions[anchorKey] = fi.position;
        }
      }
    });
  }

  void updateGroupDrag(Offset newAnchorPos) {
    if (!_groupDragActive || _groupDragAnchorBasePos == null) return;
    setState(() {
      _groupDragDelta = newAnchorPos - _groupDragAnchorBasePos!;
      // Compute snap guides (magnet lines)
      const double gap = 8.0;
      const double threshold = 10.0;
      String? movedId;
      if (_groupDragAnchorKey != null) {
        if (_groupDragAnchorKey!.startsWith('folder:')) {
          movedId = _groupDragAnchorKey!.substring('folder:'.length);
        } else if (_groupDragAnchorKey!.startsWith('file:')) {
          movedId = _groupDragAnchorKey!.substring('file:'.length);
        }
      }
      double currentWidth = 200, currentHeight = 60;
      if (movedId != null) {
        final fm = widget.folders.where((x) => x.id == movedId).toList();
        if (fm.isNotEmpty) {
          currentWidth = fm.first.size.width;
          currentHeight = fm.first.size.height;
        } else {
          final fim = widget.files.where((x) => x.id == movedId).toList();
          if (fim.isNotEmpty) {
            currentWidth = fim.first.size.width;
            currentHeight = fim.first.size.height;
          }
        }
      }
      final excludedIds = <String>{if (movedId != null) movedId};
      for (final key in _groupStartPositions.keys) {
        if (key.startsWith('folder:'))
          excludedIds.add(key.substring('folder:'.length));
        if (key.startsWith('file:'))
          excludedIds.add(key.substring('file:'.length));
      }
      final xCandidates = <double>[];
      final yCandidates = <double>[];
      for (final f in widget.folders) {
        if (excludedIds.contains(f.id)) continue;
        final r = Rect.fromLTWH(
            f.position.dx, f.position.dy, f.size.width, f.size.height);
        xCandidates.addAll([
          r.left - currentWidth - gap,
          r.right + gap,
          r.left,
          r.right - currentWidth,
          r.center.dx - currentWidth / 2
        ]);
        yCandidates.addAll([
          r.top - currentHeight - gap,
          r.bottom + gap,
          r.top,
          r.bottom - currentHeight,
          r.center.dy - currentHeight / 2
        ]);
      }
      for (final fi in widget.files) {
        if (excludedIds.contains(fi.id)) continue;
        final r = Rect.fromLTWH(
            fi.position.dx, fi.position.dy, fi.size.width, fi.size.height);
        xCandidates.addAll([
          r.left - currentWidth - gap,
          r.right + gap,
          r.left,
          r.right - currentWidth,
          r.center.dx - currentWidth / 2
        ]);
        yCandidates.addAll([
          r.top - currentHeight - gap,
          r.bottom + gap,
          r.top,
          r.bottom - currentHeight,
          r.center.dy - currentHeight / 2
        ]);
      }
      double? gx;
      double? gy;
      double minDx = double.infinity;
      double minDy = double.infinity;
      for (final cx in xCandidates) {
        final dx = (newAnchorPos.dx - cx).abs();
        if (dx < minDx && dx <= threshold) {
          minDx = dx;
          gx = cx;
        }
      }
      for (final cy in yCandidates) {
        final dy = (newAnchorPos.dy - cy).abs();
        if (dy < minDy && dy <= threshold) {
          minDy = dy;
          gy = cy;
        }
      }
      _snapGuideX = gx;
      _snapGuideY = gy;
    });
  }

  void endGroupDrag() {
    setState(() {
      _groupDragActive = false;
      _groupDragAnchorKey = null;
      _groupDragAnchorBasePos = null;
      _groupDragDelta = Offset.zero;
      _isDraggingAny = false;
      _groupStartPositions.clear();
      _snapGuideX = null;
      _snapGuideY = null;
    });
  }

  bool _groupWouldOverlap(Offset delta) {
    // Build set of group ids
    final groupFolderIds = <String>{};
    final groupFileIds = <String>{};
    for (final key in _groupStartPositions.keys) {
      if (key.startsWith('folder:'))
        groupFolderIds.add(key.substring('folder:'.length));
      if (key.startsWith('file:'))
        groupFileIds.add(key.substring('file:'.length));
    }
    // Precompute rectangles for non-group items
    final otherRects = <Rect>[];
    for (final f in widget.folders) {
      if (groupFolderIds.contains(f.id)) continue;
      otherRects.add(Rect.fromLTWH(
          f.position.dx, f.position.dy, f.size.width, f.size.height));
    }
    for (final fi in widget.files) {
      if (groupFileIds.contains(fi.id)) continue;
      otherRects.add(Rect.fromLTWH(
          fi.position.dx, fi.position.dy, fi.size.width, fi.size.height));
    }
    // Check each group item candidate against others
    for (final entry in _groupStartPositions.entries) {
      final key = entry.key;
      final start = entry.value;
      final p = start + delta;
      Rect candidate;
      if (key.startsWith('folder:')) {
        final id = key.substring('folder:'.length);
        final f = widget.folders.firstWhere((e) => e.id == id,
            orElse: () => _ResourceFolder(
                id: id,
                name: '',
                color: null,
                description: '',
                position: start,
                size: const Size(200, 120),
                shape: 'rect'));
        candidate = Rect.fromLTWH(p.dx, p.dy, f.size.width, f.size.height);
      } else {
        final id = key.substring('file:'.length);
        final fi = widget.files.firstWhere((e) => e.id == id,
            orElse: () => _ResourceFile(
                id: id,
                name: '',
                color: null,
                position: start,
                size: const Size(200, 60)));
        candidate = Rect.fromLTWH(p.dx, p.dy, fi.size.width, fi.size.height);
      }
      for (final r in otherRects) {
        if (candidate.overlaps(r)) return true;
      }
    }
    return false;
  }

  bool _hitAnyItem(Offset localCanvas) {
    for (final f in widget.folders) {
      final r = Rect.fromLTWH(
          f.position.dx, f.position.dy, f.size.width, f.size.height);
      if (r.contains(localCanvas)) return true;
    }
    for (final fi in widget.files) {
      final r = Rect.fromLTWH(
          fi.position.dx, fi.position.dy, fi.size.width, fi.size.height);
      if (r.contains(localCanvas)) return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _canvasSize = Size(constraints.maxWidth, constraints.maxHeight);
        if (!widget.resizeMode && _selectedIds.isNotEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(() => _selectedIds.clear());
          });
        }
        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (event) {
            if (!widget.resizeMode) return;
            final local = _globalToCanvasLocal(event.position);
            // 빈 공간 클릭 시 선택 해제
            if (!_hitAnyItem(local)) {
              setState(() => _selectedIds.clear());
              _panStartLocal = local;
            } else {
              _panStartLocal = null; // 카드 드래그가 우선
            }
          },
          onPointerMove: (event) {
            if (!widget.resizeMode) return;
            if (_groupDragActive) return; // 카드 드래그 우선
            final local = _globalToCanvasLocal(event.position);
            if (!_isMarqueeSelecting) {
              if (_panStartLocal != null) {
                final dx = (local.dx - _panStartLocal!.dx).abs();
                final dy = (local.dy - _panStartLocal!.dy).abs();
                if (dx > 6 || dy > 6) {
                  _beginMarquee(_panStartLocal!);
                  _updateMarquee(local);
                }
              }
            } else {
              _updateMarquee(local);
            }
          },
          onPointerUp: (_) {
            if (_isMarqueeSelecting) {
              _endMarquee();
            }
            _panStartLocal = null;
          },
          child: GestureDetector(
            behavior: HitTestBehavior.deferToChild,
            child: Stack(
              key: _stackKey,
              children: [
                if (widget.folders.isEmpty && widget.files.isEmpty)
                  const Center(
                    child: Text('추가 버튼으로 폴더 또는 파일을 만들어 보세요.',
                        style: TextStyle(color: Colors.white38, fontSize: 16)),
                  ),
                ...widget.folders.map((f) {
                  return _DraggableFolderCard(
                    key: ValueKey(f.id),
                    folder: f,
                    onMoved: (pos) =>
                        widget.onFolderMoved(f.id, pos, _canvasSize),
                    onEndMoved: (pos) {
                      final snapped = _applySnap(pos, f.id);
                      // 대표 델타 = 앵커 스냅 좌표 - 앵커 드래그 시작 좌표
                      final anchorKey = 'folder:${f.id}';
                      final startAnchor =
                          _groupStartPositions[anchorKey] ?? f.position;
                      var delta = snapped - startAnchor;
                      // Prevent overlap after snapping by reducing delta if needed
                      int guard = 0;
                      while (_groupWouldOverlap(delta) && guard < 20) {
                        delta *= 0.8; // back off
                        guard++;
                      }
                      // 앵커 및 선택된 항목들을 시작좌표 + delta로 정확히 반영
                      _isApplyingGroupEnd = true;
                      widget.onFolderMoved(
                          f.id, startAnchor + delta, _canvasSize);
                      for (final entry in _groupStartPositions.entries) {
                        if (entry.key == anchorKey) continue;
                        final k = entry.key;
                        final startPos = entry.value;
                        final np = startPos + delta;
                        if (k.startsWith('folder:')) {
                          final id = k.substring('folder:'.length);
                          widget.onFolderMoved(id, np, _canvasSize);
                        } else if (k.startsWith('file:')) {
                          final id = k.substring('file:'.length);
                          if (widget.onFileMoved != null)
                            widget.onFileMoved!(id, np, _canvasSize);
                        }
                      }
                      _isApplyingGroupEnd = false;
                      if (widget.onMoveEnd != null) widget.onMoveEnd!();
                    },
                    globalToCanvasLocal: _globalToCanvasLocal,
                    resizeMode: widget.resizeMode,
                    editMode: widget.editMode,
                    onDeleteRequested: widget.onDeleteFolder,
                    onEditRequested: widget.onEditFolder,
                    onResize: (size) {
                      if (widget.onFolderResized != null)
                        widget.onFolderResized!(f.id, size, _canvasSize);
                    },
                    onBackgroundTap: () {
                      if (widget.onExitResizeMode != null)
                        widget.onExitResizeMode!();
                    },
                    onResizeEnd: () {
                      if (widget.onResizeEnd != null) widget.onResizeEnd!();
                    },
                  );
                }),
                // 파일 카드 렌더링 (간단 placeholder 스타일)
                ...widget.files.map((fi) {
                  return _DraggableFileCard(
                    key: ValueKey('file_${fi.id}'),
                    file: fi,
                    resizeMode: widget.resizeMode,
                    globalToCanvasLocal: _globalToCanvasLocal,
                    currentGrade: widget.currentGrade,
                    editMode: widget.editMode,
                    onDeleteRequested: widget.onDeleteFile,
                    onEditRequested: widget.onEditFile,
                    onMoved: (pos) {
                      // 드래그 중에는 부모 콜백 호출하지 않음 (내부 임시 위치로만 렌더)
                    },
                    onEndMoved: (pos) {
                      final snapped = _applySnap(pos, fi.id);
                      final anchorKey = 'file:${fi.id}';
                      final startAnchor =
                          _groupStartPositions[anchorKey] ?? fi.position;
                      var delta = snapped - startAnchor;
                      int guard = 0;
                      while (_groupWouldOverlap(delta) && guard < 20) {
                        delta *= 0.8;
                        guard++;
                      }
                      _isApplyingGroupEnd = true;
                      if (widget.onFileMoved != null)
                        widget.onFileMoved!(
                            fi.id, startAnchor + delta, _canvasSize);
                      for (final entry in _groupStartPositions.entries) {
                        if (entry.key == anchorKey) continue;
                        final k = entry.key;
                        final startPos = entry.value;
                        final np = startPos + delta;
                        if (k.startsWith('folder:')) {
                          final id = k.substring('folder:'.length);
                          widget.onFolderMoved(id, np, _canvasSize);
                        } else if (k.startsWith('file:')) {
                          final id = k.substring('file:'.length);
                          if (widget.onFileMoved != null)
                            widget.onFileMoved!(id, np, _canvasSize);
                        }
                      }
                      _isApplyingGroupEnd = false;
                      if (widget.onMoveEnd != null) widget.onMoveEnd!();
                    },
                    onResize: (size) {
                      if (widget.onFileResized != null)
                        widget.onFileResized!(fi.id, size, _canvasSize);
                    },
                    onResizeEnd: () {
                      if (widget.onResizeEnd != null) widget.onResizeEnd!();
                    },
                  );
                }),
                // 선택 강조 오버레이
                IgnorePointer(
                  child: Stack(children: [
                    ...widget.folders
                        .where((f) => _isSelectedFolder(f.id))
                        .map((f) => Positioned(
                              left: f.position.dx - 3,
                              top: f.position.dy - 3,
                              child: Container(
                                width: f.size.width + 6,
                                height: f.size.height + 6,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                      color: const Color(0xFF64A6DD), width: 2),
                                  boxShadow: [
                                    BoxShadow(
                                        color: const Color(0xFF64A6DD)
                                            .withOpacity(0.25),
                                        blurRadius: 10)
                                  ],
                                ),
                              ),
                            )),
                    ...widget.files
                        .where((fi) => _isSelectedFile(fi.id))
                        .map((fi) => Positioned(
                              left: fi.position.dx - 3,
                              top: fi.position.dy - 3,
                              child: Container(
                                width: fi.size.width + 6,
                                height: fi.size.height + 6,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                      color: const Color(0xFF64A6DD), width: 2),
                                  boxShadow: [
                                    BoxShadow(
                                        color: const Color(0xFF64A6DD)
                                            .withOpacity(0.25),
                                        blurRadius: 10)
                                  ],
                                ),
                              ),
                            )),
                  ]),
                ),
                // 그룹 드래그 고스트 오버레이 (표시 전용)
                if (_groupDragActive)
                  IgnorePointer(
                    child: Stack(children: [
                      for (final entry in _groupStartPositions.entries)
                        () {
                          final key = entry.key;
                          final start = entry.value;
                          final p = start + _groupDragDelta;
                          if (key.startsWith('folder:')) {
                            final id = key.substring('folder:'.length);
                            final f = widget.folders.firstWhere(
                                (e) => e.id == id,
                                orElse: () => _ResourceFolder(
                                    id: id,
                                    name: '',
                                    color: null,
                                    description: '',
                                    position: start,
                                    size: const Size(200, 120),
                                    shape: 'rect'));
                            return Positioned(
                                left: p.dx,
                                top: p.dy,
                                child: Opacity(
                                    opacity: 0.28,
                                    child: _FolderCard(
                                        folder: f.copyWith(position: p))));
                          } else {
                            final id = key.substring('file:'.length);
                            final fi = widget.files.firstWhere(
                                (e) => e.id == id,
                                orElse: () => _ResourceFile(
                                    id: id,
                                    name: '',
                                    color: null,
                                    position: start,
                                    size: const Size(200, 60)));
                            return Positioned(
                                left: p.dx,
                                top: p.dy,
                                child: Opacity(
                                    opacity: 0.28,
                                    child: _FileCard(
                                        file: fi.copyWith(position: p))));
                          }
                        }(),
                    ]),
                  ),
                // 마퀴 선택 렌더링
                if (_isMarqueeSelecting && _marqueeRect != null)
                  IgnorePointer(
                    child: Stack(children: [
                      Positioned(
                        left: _marqueeRect!.left,
                        top: _marqueeRect!.top,
                        child: Container(
                          width: _marqueeRect!.width,
                          height: _marqueeRect!.height,
                          decoration: BoxDecoration(
                            color: const Color(0xFF1976D2).withOpacity(0.12),
                            border: Border.all(
                                color: const Color(0xFF1976D2).withOpacity(0.6),
                                width: 1.2),
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                      ),
                    ]),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _DraggableFolderCard extends StatefulWidget {
  final _ResourceFolder folder;
  final void Function(Offset newPosition) onMoved;
  final void Function(Offset newPosition)? onEndMoved;
  final Offset Function(Offset global) globalToCanvasLocal;
  final bool resizeMode;
  final bool editMode;
  final void Function(String folderId)? onDeleteRequested;
  final void Function(_ResourceFolder folder)? onEditRequested;
  final void Function(Size newSize)? onResize;
  final VoidCallback? onBackgroundTap;
  final VoidCallback? onResizeEnd;
  const _DraggableFolderCard(
      {super.key,
      required this.folder,
      required this.onMoved,
      this.onEndMoved,
      required this.globalToCanvasLocal,
      required this.resizeMode,
      required this.editMode,
      this.onDeleteRequested,
      this.onEditRequested,
      this.onResize,
      this.onBackgroundTap,
      this.onResizeEnd});

  @override
  State<_DraggableFolderCard> createState() => _DraggableFolderCardState();
}

class _DraggableFolderCardState extends State<_DraggableFolderCard> {
  bool _dragging = false;
  Offset _dragStartLocal = Offset.zero;
  bool _resizing = false;
  Offset? _tempPosition;
  Size? _tempSize;
  Offset? _dragAnchor;

  @override
  Widget build(BuildContext context) {
    final handleSize = 14.0;
    final effectivePos = _tempPosition ?? widget.folder.position;
    final effectiveSize = _tempSize ?? widget.folder.size;
    return Positioned(
      left: effectivePos.dx,
      top: effectivePos.dy,
      child: GestureDetector(
        onTap: widget.editMode
            ? () {
                // debug
                // ignore: avoid_print
                print(
                    '[EDIT] Folder tap -> open edit dialog: id=${widget.folder.id}');
                if (widget.onEditRequested != null)
                  widget.onEditRequested!(widget.folder);
              }
            : () {
                // 리사이징 모드에서 선택 토글
                if (widget.resizeMode) {
                  final state =
                      context.findAncestorStateOfType<_ResourcesCanvasState>();
                  state?._toggleSelectFolder(widget.folder.id);
                }
              },
        onPanStart: widget.editMode
            ? null
            : (details) {
                // 리사이즈 모드에서만 이동 허용
                if (!_resizing && widget.resizeMode) {
                  // DEBUG
                  // ignore: avoid_print
                  print(
                      '[FOLDER][onPanStart] resizeMode=${widget.resizeMode}, editMode=${widget.editMode}');
                  setState(() {
                    _dragging = true;
                    _dragStartLocal = details.localPosition;
                    _tempPosition = widget.folder.position;
                    // 폴더도 파일과 동일하게 드래그 앵커를 사용해 마우스에 자연스럽게 붙도록
                    final canvasPos =
                        widget.globalToCanvasLocal(details.globalPosition);
                    _dragAnchor = canvasPos - widget.folder.position;
                  });
                  // 그룹 드래그 미리보기 시작
                  final state =
                      context.findAncestorStateOfType<_ResourcesCanvasState>();
                  state?.beginGroupDrag(
                      anchorKey: 'folder:${widget.folder.id}',
                      basePos: widget.folder.position);
                }
              },
        onPanUpdate: widget.editMode
            ? null
            : (details) {
                if (_dragging && !_resizing && widget.resizeMode) {
                  // ignore: avoid_print
                  print('[FOLDER][onPanUpdate] delta=${details.delta}');
                  final canvasPos =
                      widget.globalToCanvasLocal(details.globalPosition);
                  final newPos = (_dragAnchor != null)
                      ? (canvasPos - _dragAnchor!)
                      : Offset(effectivePos.dx + details.delta.dx,
                          effectivePos.dy + details.delta.dy);
                  // 그룹 드래그 중에는 내부 임시 위치를 사용하지 않고 상위에서 렌더링 위치를 제어
                  final state =
                      context.findAncestorStateOfType<_ResourcesCanvasState>();
                  if (state != null && state._groupDragActive) {
                    state.updateGroupDrag(newPos);
                  } else {
                    setState(() => _tempPosition = newPos);
                    final st = context
                        .findAncestorStateOfType<_ResourcesCanvasState>();
                    st?.updateGroupDrag(newPos);
                  }
                  // 그룹 드래그 미리보기 업데이트 (상단에서 이미 호출)
                }
              },
        onPanEnd: widget.editMode
            ? null
            : (details) {
                // ignore: avoid_print
                print('[FOLDER][onPanEnd] dragging=$_dragging');
                setState(() => _dragging = false);
                Offset endPos;
                final state =
                    context.findAncestorStateOfType<_ResourcesCanvasState>();
                if (state != null && state._groupDragActive) {
                  final anchorKey = 'folder:${widget.folder.id}';
                  final startAnchor = state._groupStartPositions[anchorKey] ??
                      widget.folder.position;
                  endPos = startAnchor + state._groupDragDelta;
                } else {
                  endPos = _tempPosition ?? widget.folder.position;
                }
                if (widget.onEndMoved != null) widget.onEndMoved!(endPos);
                _tempPosition = null;
                _dragAnchor = null;
                // 그룹 드래그 미리보기 종료
                state?.endGroupDrag();
              },
        // 리사이즈 모드 종료는 버튼으로만 수행: 배경 탭 종료 제거
        behavior: HitTestBehavior.translucent,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 120),
          opacity: _dragging ? 0.85 : 1.0,
          child: Stack(
            children: [
              _FolderCard(
                  folder: widget.folder
                      .copyWith(position: effectivePos, size: effectiveSize)),
              if (widget.editMode)
                Positioned(
                  right: 6,
                  top: 6,
                  child: InkWell(
                    onTap: () async {
                      if (widget.onDeleteRequested != null)
                        widget.onDeleteRequested!(widget.folder.id);
                    },
                    borderRadius: BorderRadius.circular(12),
                    child: const Icon(Icons.close,
                        size: 18, color: Colors.white70),
                  ),
                ),
              if (widget.resizeMode && !widget.editMode)
                Positioned(
                  right: 10,
                  bottom: 10,
                  child: Container(
                    width: 22,
                    height: 22,
                    alignment: Alignment.center,
                    // 내부 터치 영역(도형 내부)으로 이동
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanStart: (_) {
                        setState(() {
                          _resizing = true;
                          _tempSize = widget.folder.size;
                        });
                      },
                      onPanUpdate: (d) {
                        if (widget.onResize != null) {
                          double newW =
                              (_tempSize ?? widget.folder.size).width +
                                  d.delta.dx;
                          double newH =
                              (_tempSize ?? widget.folder.size).height +
                                  d.delta.dy;
                          // 최소/최대 가드: 음수/0 방지
                          if (newW < 120) newW = 120;
                          if (newH < 60) newH = 60;
                          setState(() => _tempSize = Size(newW, newH));
                        }
                      },
                      onPanEnd: (_) {
                        setState(() => _resizing = false);
                        final finalSize = _tempSize ?? widget.folder.size;
                        if (widget.onResize != null)
                          widget.onResize!(finalSize);
                        if (widget.onResizeEnd != null) widget.onResizeEnd!();
                        _tempSize = null;
                      },
                      child: const Icon(Icons.open_in_full,
                          size: 16, color: Colors.white70),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FolderCard extends StatelessWidget {
  final _ResourceFolder folder;
  const _FolderCard({required this.folder});
  @override
  Widget build(BuildContext context) {
    final baseDecoration = BoxDecoration(
      color: (folder.color != null)
          ? folder.color!.withOpacity(0.18)
          : const Color(0xFF1F1F1F),
      borderRadius: folder.shape == 'pill'
          ? BorderRadius.circular(999)
          : BorderRadius.circular(12),
      border: Border.all(
          color: (folder.color ?? Colors.white24).withOpacity(0.75),
          width: 2.5),
      boxShadow: [
        BoxShadow(
            color: Colors.black.withOpacity(0.12),
            blurRadius: 10,
            offset: const Offset(0, 6)),
      ],
    );
    final EdgeInsets contentPadding = folder.shape == 'pill'
        ? const EdgeInsets.fromLTRB(22, 14, 14, 14)
        : const EdgeInsets.all(14);
    final double minHeight = 60;
    final double currentHeight =
        folder.size.height < minHeight ? minHeight : folder.size.height;
    Widget content = Container(
      width: folder.size.width,
      height: currentHeight,
      padding: contentPadding,
      decoration: baseDecoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  folder.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 17.5,
                      fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Text(
              folder.description.isEmpty ? '-' : folder.description,
              maxLines: (currentHeight / 20).clamp(2, 20).toInt(),
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white70, fontSize: 14),
            ),
          ),
        ],
      ),
    );
    if (folder.shape == 'parallelogram') {
      // 기울기를 더 작게 (완만하게)
      content = Transform(
        transform: Matrix4.skewX(-0.15),
        origin: const Offset(0, 0),
        child: content,
      );
    }
    return content;
  }
}

class _ResourceFolder {
  final String id;
  final String name;
  final Color? color;
  final String description;
  final Offset position;
  final Size size;
  final String shape;
  final String? parentId;
  final int? orderIndex;
  _ResourceFolder(
      {required this.id,
      required this.name,
      required this.color,
      required this.description,
      required this.position,
      required this.size,
      required this.shape,
      this.parentId,
      this.orderIndex});

  _ResourceFolder copyWith(
      {String? id,
      String? name,
      Color? color,
      String? description,
      Offset? position,
      Size? size,
      String? shape,
      String? parentId,
      int? orderIndex}) {
    return _ResourceFolder(
      id: id ?? this.id,
      name: name ?? this.name,
      color: color ?? this.color,
      description: description ?? this.description,
      position: position ?? this.position,
      size: size ?? this.size,
      shape: shape ?? this.shape,
      parentId: parentId ?? this.parentId,
      orderIndex: orderIndex ?? this.orderIndex,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'color': color != null
            ? {
                'r': color!.red,
                'g': color!.green,
                'b': color!.blue,
                'a': color!.alpha
              }
            : null,
        'description': description,
        'position': {'x': position.dx, 'y': position.dy},
        'size': {'w': size.width, 'h': size.height},
        'parent_id': parentId,
        'order_index': orderIndex,
      };

  factory _ResourceFolder.fromJson(Map<String, dynamic> json) {
    final c = json['color'];
    final color = c == null
        ? null
        : Color.fromARGB(c['a'] ?? 255, c['r'] ?? 0, c['g'] ?? 0, c['b'] ?? 0);
    final pos = json['position'] ?? {'x': 0.0, 'y': 0.0};
    final sz = json['size'] ?? {'w': 220.0, 'h': 120.0};
    return _ResourceFolder(
      id: json['id'] as String,
      name: json['name'] as String? ?? '',
      color: color,
      description: json['description'] as String? ?? '',
      position:
          Offset((pos['x'] as num).toDouble(), (pos['y'] as num).toDouble()),
      size: Size((sz['w'] as num).toDouble(), (sz['h'] as num).toDouble()),
      shape: (json['shape'] as String?) ?? 'rect',
      parentId: json['parent_id'] as String?,
      orderIndex: (json['order_index'] as num?)?.toInt(),
    );
  }
}

class _FolderCreateDialog extends StatefulWidget {
  const _FolderCreateDialog();
  @override
  State<_FolderCreateDialog> createState() => _FolderCreateDialogState();
}

class _FolderEditDialog extends StatefulWidget {
  final _ResourceFolder initial;
  const _FolderEditDialog({required this.initial});
  @override
  State<_FolderEditDialog> createState() => _FolderEditDialogState();
}

class _FolderEditDialogState extends State<_FolderEditDialog> {
  late final TextEditingController _name;
  late final TextEditingController _desc;
  Color? _color;
  @override
  void initState() {
    super.initState();
    _name = ImeAwareTextEditingController(text: widget.initial.name);
    _desc = ImeAwareTextEditingController(text: widget.initial.description);
    _color = widget.initial.color;
  }

  @override
  void dispose() {
    _name.dispose();
    _desc.dispose();
    super.dispose();
  }

  InputDecoration _inputDecoration(String label) {
    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(color: _rsTextSub, fontSize: 13),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: _rsBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: _rsAccent, width: 1.4),
      ),
      filled: true,
      fillColor: _rsFieldBg,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: context.yggSurfaceBase,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: _rsBorder),
      ),
      title: const Text('폴더 수정',
          style: TextStyle(color: _rsText, fontWeight: FontWeight.w900)),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _name,
              style:
                  const TextStyle(color: _rsText, fontWeight: FontWeight.w700),
              decoration: _inputDecoration('폴더명'),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _desc,
              style: const TextStyle(color: _rsText),
              maxLines: 3,
              decoration:
                  _inputDecoration('설명').copyWith(alignLabelWithHint: true),
            ),
            const SizedBox(height: 16),
            const Text('폴더 색상', style: TextStyle(color: _rsTextSub)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [null, ...Colors.primaries].map((c) {
                final selected = _color == c;
                return GestureDetector(
                  onTap: () => setState(() => _color = c),
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: c ?? Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                          color: selected ? Colors.white : Colors.white24,
                          width: selected ? 2 : 1),
                    ),
                    child: c == null
                        ? const Center(
                            child: Icon(Icons.close_rounded,
                                size: 14, color: Colors.white54))
                        : null,
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          style: TextButton.styleFrom(foregroundColor: _rsTextSub),
          child: const Text('취소'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: _rsAccent),
          onPressed: () {
            Navigator.pop(
                context,
                widget.initial.copyWith(
                    name: _name.text.trim(),
                    description: _desc.text.trim(),
                    color: _color));
          },
          child: const Text('저장'),
        ),
      ],
    );
  }
}

class _ResourceFile {
  final String id;
  final String name;
  final Color? color; // filled style
  final IconData? icon; // file icon
  final String? iconImagePath; // custom image path (square)
  final Color? textColor; // label color
  final String? description; // optional
  final String? parentId; // for nesting
  final Offset position;
  final Size size;
  final Map<String, String> linksByGrade; // 학년별 링크 맵
  final int? orderIndex;
  const _ResourceFile({
    required this.id,
    required this.name,
    required this.color,
    this.icon,
    this.iconImagePath,
    this.textColor,
    this.description,
    this.parentId,
    required this.position,
    required this.size,
    this.linksByGrade = const {},
    this.orderIndex,
  });

  _ResourceFile copyWith({
    String? id,
    String? name,
    Color? color,
    IconData? icon,
    String? iconImagePath,
    Color? textColor,
    String? description,
    String? parentId,
    Offset? position,
    Size? size,
    Map<String, String>? linksByGrade,
    int? orderIndex,
  }) {
    return _ResourceFile(
      id: id ?? this.id,
      name: name ?? this.name,
      color: color ?? this.color,
      icon: icon ?? this.icon,
      iconImagePath: iconImagePath ?? this.iconImagePath,
      textColor: textColor ?? this.textColor,
      description: description ?? this.description,
      parentId: parentId ?? this.parentId,
      position: position ?? this.position,
      size: size ?? this.size,
      linksByGrade: linksByGrade ?? this.linksByGrade,
      orderIndex: orderIndex ?? this.orderIndex,
    );
  }

  String? get primaryGrade {
    for (final g in const [
      '초1',
      '초2',
      '초3',
      '초4',
      '초5',
      '초6',
      '중1',
      '중2',
      '중3',
      '고1',
      '고2',
      '고3'
    ]) {
      final ans = linksByGrade['$g#ans']?.trim();
      final sol = linksByGrade['$g#sol']?.trim();
      if ((ans != null && ans.isNotEmpty) || (sol != null && sol.isNotEmpty))
        return g;
    }
    // 아무거나 첫번째 (키가 grade#type 꼴일 수 있음)
    for (final e in linksByGrade.entries) {
      if (e.value.trim().isNotEmpty) {
        final k = e.key;
        final i = k.indexOf('#');
        return i > 0 ? k.substring(0, i) : k;
      }
    }
    return null;
  }
}

class _GridFileCard extends StatefulWidget {
  final _ResourceFile file;
  final _ResourcesScreenState? resStateOverride;
  const _GridFileCard({required this.file, this.resStateOverride});

  @override
  State<_GridFileCard> createState() => _GridFileCardState();
}

class _GridFileCardState extends State<_GridFileCard> {
  double _gradeDragDx = 0.0;

  String? _coverForGrade(String? grade) {
    if (grade == null) return null;
    final v = widget.file.linksByGrade['$grade#cover']?.trim();
    return (v == null || v.isEmpty) ? null : v;
  }

  String? _firstCoverPath() {
    for (final e in widget.file.linksByGrade.entries) {
      if (!e.key.endsWith('#cover')) continue;
      final v = e.value.trim();
      if (v.isNotEmpty) return v;
    }
    return null;
  }

  void _handleGradeDragUpdate(
      DragUpdateDetails d, void Function(int delta) onGradeDelta) {
    _gradeDragDx += d.delta.dx;
    if (_gradeDragDx <= -48) {
      _gradeDragDx = 0.0;
      onGradeDelta(1);
    } else if (_gradeDragDx >= 48) {
      _gradeDragDx = 0.0;
      onGradeDelta(-1);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 고정형 카드 스타일: 일관된 크기/패딩, 드래그/리사이즈 없음
    final file = widget.file;
    final resState = widget.resStateOverride ??
        context.findAncestorStateOfType<_ResourcesScreenState>();
    final grades = resState?._grades ?? const <String>[];
    final isOther = resState?._currentCategory == 'other';
    final isTextbook = resState?._currentCategory == 'textbook';
    final currentGrade = resState?._effectiveGradeLabelForFile(file);
    final bodyLink = currentGrade == null
        ? ''
        : (file.linksByGrade['$currentGrade#body']?.trim() ?? '');
    final isStorageBody = _isStorageBackedTextbookLink(bodyLink);
    final bodyCacheFuture =
        isTextbook && isStorageBody && currentGrade != null && resState != null
            ? resState._isTextbookPdfCached(
                fileId: file.id,
                gradeLabel: currentGrade,
                kind: 'body',
              )
            : null;
    final pdfLink = isOther ? (file.linksByGrade['pdf']?.trim() ?? '') : '';
    final hwpLink = isOther ? (file.linksByGrade['hwp']?.trim() ?? '') : '';
    final hasOtherLink = isOther && (pdfLink.isNotEmpty || hwpLink.isNotEmpty);
    final hasForCurrent = isOther
        ? hasOtherLink
        : (currentGrade != null &&
            (file.linksByGrade['$currentGrade#body']?.trim().isNotEmpty ??
                false));
    final bg = hasForCurrent
        ? (file.color ?? const Color(0xFF2B2B2B))
        : const Color(0xFF2B2B2B).withOpacity(0.22);
    final coverPath = _coverForGrade(currentGrade);
    final coverImage =
        coverPath != null ? _coverImageProvider(coverPath) : null;
    final hasCoverImage = coverImage != null;
    final hasExplicitIcon = (file.iconImagePath?.trim().isNotEmpty ?? false) ||
        (file.icon != null && file.icon != Icons.insert_drive_file);
    final displayGrade = isOther ? null : (currentGrade ?? file.primaryGrade);
    final isPrintMode = resState?._printPickMode ?? false;
    Future<void> openPrimaryLink() async {
      if (isOther) {
        final link = pdfLink.isNotEmpty ? pdfLink : hwpLink;
        if (link.isEmpty) return;
        try {
          if (link.startsWith('http://') || link.startsWith('https://')) {
            final uri = Uri.parse(link);
            await launchUrl(uri, mode: LaunchMode.platformDefault);
          } else {
            await OpenFilex.open(link);
          }
        } catch (_) {}
        return;
      }
      if (currentGrade == null) return;
      final key = '${currentGrade}#body';
      final link = file.linksByGrade[key]?.trim() ?? '';
      // Textbook category: the in-app viewer is opt-in while we stabilise
      // the Supabase Storage migration. When the per-card switch is off we
      // fall back to the previous external-launcher / Dropbox flow.
      if (isTextbook &&
          (TextbookViewerPreference.instance.useInApp ||
              _isStorageBackedTextbookLink(link))) {
        // 스토리지 교재는 미캐시면 전체화면 뷰어 대신 우하단 안내창으로 받는다.
        if (_isStorageBackedTextbookLink(link)) {
          bool cached = false;
          try {
            cached = await resState?._isTextbookPdfCached(
                  fileId: file.id,
                  gradeLabel: currentGrade,
                  kind: 'body',
                ) ??
                false;
          } catch (_) {}
          if (!cached) {
            await _enqueueTextbookBackgroundDownload(
              context,
              fileId: file.id,
              displayName: file.name,
              gradeLabel: currentGrade,
              kind: 'body',
              onCompleted: () {
                resState?._invalidateTextbookCacheStatus(
                  fileId: file.id,
                  gradeLabel: currentGrade,
                  kind: 'body',
                );
              },
            );
            return;
          }
        }
        await _openTextbookInAppViewer(
          context,
          fileId: file.id,
          displayName: file.name,
          gradeLabel: currentGrade,
          kind: 'body',
        );
        resState?._invalidateTextbookCacheStatus(
          fileId: file.id,
          gradeLabel: currentGrade,
          kind: 'body',
        );
        return;
      }
      if (link.isEmpty) return;
      try {
        if (link.startsWith('http://') || link.startsWith('https://')) {
          final uri = Uri.parse(link);
          await launchUrl(uri, mode: LaunchMode.platformDefault);
        } else {
          await OpenFilex.open(link);
        }
      } catch (_) {}
    }

    void openMetaDialog() {
      String? categoryLabel;
      if (resState?._currentCategory == 'textbook') {
        categoryLabel = '교재';
      } else if (resState?._currentCategory == 'exam') {
        categoryLabel = '시험';
      } else if (resState?._currentCategory == 'other') {
        categoryLabel = '기타';
      }
      String? parentLabel;
      final parentId = file.parentId;
      if (parentId != null && parentId.isNotEmpty) {
        final idx =
            resState?._folders.indexWhere((f) => f.id == parentId) ?? -1;
        if (idx != -1 && resState != null) {
          parentLabel = resState._folders[idx].name;
        }
      }
      final linkCount = file.linksByGrade.entries
          .where((e) => !e.key.endsWith('#cover') && e.value.trim().isNotEmpty)
          .length;
      showDialog(
        context: context,
        builder: (ctx) => ResourceFileMetaDialog(
          bookId: file.id,
          fileName: file.name,
          description: file.description,
          categoryLabel: categoryLabel,
          parentLabel: parentLabel,
          gradeLabel: displayGrade,
          linkCount: linkCount,
          hasCover: hasCoverImage,
          hasIcon: hasExplicitIcon,
        ),
      );
    }

    Future<void> openExplorerPage() async {
      if (currentGrade == null) {
        openMetaDialog();
        return;
      }
      String? parentLabel;
      final parentId = file.parentId;
      if (parentId != null && parentId.isNotEmpty) {
        final idx =
            resState?._folders.indexWhere((f) => f.id == parentId) ?? -1;
        if (idx != -1 && resState != null) {
          parentLabel = resState._folders[idx].name;
        }
      }
      String academyId = '';
      try {
        academyId = await TenantService.instance.getActiveAcademyId() ?? '';
      } catch (_) {}
      if (!context.mounted) return;
      resState?._openTextbookExplorer(
        academyId: academyId,
        bookId: file.id,
        gradeLabel: currentGrade,
        bookTitle: file.name,
        description: file.description,
        categoryLabel: '교재',
        folderLabel: parentLabel,
      );
    }

    void handleGradeDelta(int delta) {
      if (resState == null) return;
      resState._changeFileGradeByDelta(file, delta);
    }

    Future<void> toggleFavorite() async {
      final state = resState;
      if (state == null) return;
      final isFav = state._favoriteFileIds.contains(file.id);
      if (isFav) {
        state._favoriteFileIds.remove(file.id);
        await DataManager.instance.removeResourceFavorite(file.id);
      } else {
        state._favoriteFileIds.add(file.id);
        await DataManager.instance.addResourceFavorite(file.id);
      }
      state.setState(() {});
    }

    final cardRadius = FabTabBarTokens.previewAcademyGroupedCardRadius;

    if (isTextbook) {
    return MouseRegion(
        cursor:
            isPrintMode ? SystemMouseCursors.copy : SystemMouseCursors.click,
        child: GestureDetector(
          behavior: isPrintMode
              ? HitTestBehavior.opaque
              : HitTestBehavior.deferToChild,
          onSecondaryTap: () {
            if (!isPrintMode) return;
            resState?._setResourcePrintPickMode(false);
          },
            onTap: () async {
              if (isPrintMode) {
                await resState?._handlePrintPick(file);
                return;
              }
            if (bodyCacheFuture != null) {
              bool cached;
              try {
                cached = await bodyCacheFuture;
              } catch (_) {
                cached = false;
              }
              if (!cached) {
                // 미캐시 마이그레이션 교재: 전체화면 대신 우하단 안내창으로 다운로드.
                await _enqueueTextbookBackgroundDownload(
                  context,
                  fileId: file.id,
                  displayName: file.name,
                  gradeLabel: currentGrade!,
                  kind: 'body',
                  onCompleted: () {
                    resState?._invalidateTextbookCacheStatus(
                      fileId: file.id,
                      gradeLabel: currentGrade!,
                      kind: 'body',
                    );
                  },
                );
                return;
              }
              // 마이그레이션(스토리지) 교재 + 다운로드 완료 → 페이지 진입.
              await openExplorerPage();
                return;
              }
              openMetaDialog();
            },
            onDoubleTap: isPrintMode ? null : openPrimaryLink,
            child: IgnorePointer(
              ignoring: isPrintMode,
            child: LayoutBuilder(
              builder: (context, box) {
                final panelStyle = FabTabBarTokens.previewAcademyPanelStyleFor(
                  Theme.of(context).brightness,
                );
                final desiredCoverHeight = box.maxWidth * _textbookCoverA4Ratio;
                final coverHeight = math.min(
                  desiredCoverHeight,
                  math.max(0.0, box.maxHeight - _textbookCardMetaHeight),
                );
                final metaHeight = math.max(
                  0.0,
                  box.maxHeight - coverHeight - _textbookCardCoverMetaGap,
                );
                final isFav =
                    resState?._favoriteFileIds.contains(file.id) ?? false;

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      height: coverHeight,
                      width: double.infinity,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          if (hasForCurrent)
                            Positioned.fill(
                              child: IgnorePointer(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    borderRadius:
                                        BorderRadius.circular(cardRadius),
                                    boxShadow: _textbookCoverBoxShadows(),
                                  ),
                                ),
                              ),
                            ),
                          Positioned.fill(
                            child: ClipRRect(
                              clipBehavior: Clip.antiAliasWithSaveLayer,
                              borderRadius: BorderRadius.circular(cardRadius),
                              child: Material(
                                color: hasCoverImage
                                    ? bg
                                    : const Color(0xFF2B2B2B),
                                child: Listener(
                                  behavior: HitTestBehavior.opaque,
                                  onPointerSignal: (signal) {
                                    if (signal is PointerScrollEvent) {
                                      final dx = signal.scrollDelta.dx;
                                      final dy = signal.scrollDelta.dy;
                                      if (dx != 0 && dx.abs() >= dy.abs()) {
                                        handleGradeDelta(dx < 0 ? 1 : -1);
                                      }
                                    }
                                  },
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onHorizontalDragStart: (_) =>
                                        _gradeDragDx = 0.0,
                                    onHorizontalDragUpdate: (d) =>
                                        _handleGradeDragUpdate(
                                            d, handleGradeDelta),
                                    onHorizontalDragEnd: (_) =>
                                        _gradeDragDx = 0.0,
                                    onHorizontalDragCancel: () =>
                                        _gradeDragDx = 0.0,
              child: Container(
                decoration: BoxDecoration(
                                        color: hasCoverImage
                                            ? bg
                                            : const Color(0xFF2B2B2B),
                                        image: hasCoverImage
                                            ? DecorationImage(
                                                image: coverImage!,
                                                fit: BoxFit.cover,
                                              )
                                            : null,
                                      ),
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          if (!hasCoverImage)
                                            Center(
                                              child: Icon(
                                                file.icon ?? Icons.menu_book,
                                                size: 36,
                                                color: Colors.white60,
                                              ),
                                            ),
                                          if (hasCoverImage &&
                                              hasExplicitIcon &&
                                              file.icon != null)
                                            IgnorePointer(
                                              child: Center(
                                                child: Icon(
                                                  file.icon!,
                                                  size: 72,
                                                  color: Colors.white
                                                      .withOpacity(0.18),
                                                ),
                                              ),
                                            ),
                                          if (bodyCacheFuture != null)
                                            Positioned.fill(
                                              child: FutureBuilder<bool>(
                                                future: bodyCacheFuture,
                                                builder: (context, snapshot) {
                                                  final cached =
                                                      snapshot.data == true;
                                                  if (cached) {
                                                    return const SizedBox
                                                        .shrink();
                                                  }
                                                  return const _TextbookDownloadOverlay();
                                                },
                                              ),
                                            ),
                                          Positioned(
                                            top: 8,
                                            right: 8,
                                            child: InkWell(
                                              onTap: toggleFavorite,
                                              borderRadius:
                                                  BorderRadius.circular(16),
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.all(6),
                                                decoration: BoxDecoration(
                                                  color: Colors.transparent,
                                                  borderRadius:
                                                      BorderRadius.circular(16),
                                                ),
                                                child: Icon(
                                                  Icons.bookmark,
                                                  size: 20,
                                                  color: isFav
                                                      ? Colors.amber
                                                      : Colors.white70,
                                                ),
                                              ),
                                            ),
                                          ),
                                          Positioned(
                                            bottom: 8,
                                            left: 8,
                                            right: 48,
                                            child: Row(
                                              children: [
                                                _SmallLinkButtonPill(
                                                  file: file,
                                                  kind: 'ans',
                                                  currentGrade: currentGrade,
                                                  overlay: true,
                                                ),
                                                const SizedBox(width: 6),
                                                _SmallLinkButtonPill(
                                                  file: file,
                                                  kind: 'sol',
                                                  currentGrade: currentGrade,
                                                  overlay: true,
                                                ),
                                              ],
                                            ),
                                          ),
                                          Positioned(
                                            bottom: 8,
                                            right: 8,
                                            child: Container(
                                              width: 32,
                                              height: 32,
                                              decoration: BoxDecoration(
                                                color: Colors.black
                                                    .withOpacity(0.45),
                                                shape: BoxShape.circle,
                                              ),
                                              alignment: Alignment.center,
                                              child: _MoreMenuButton(
                                                file: file,
                                                compact: true,
                                                hitSize: 32,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: _textbookCardCoverMetaGap),
                    SizedBox(
                      height: metaHeight,
                      width: double.infinity,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: LatexTextRenderer(
                                    file.name,
                                    maxLines: 1,
                                    softWrap: false,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: file.textColor ?? panelStyle.title,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.2,
                                    ),
                                  ),
                                ),
                                if (displayGrade != null) ...[
                                  const SizedBox(width: 6),
                                  _MiniPill(
                                    text: displayGrade,
                                    fontSize: 13,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            if ((file.description ?? '').isNotEmpty) ...[
                              const SizedBox(height: 1),
                              LatexTextRenderer(
                                file.description!,
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: panelStyle.hint,
                                  fontSize: 14.5,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      );
    }

    return MouseRegion(
      cursor: isPrintMode ? SystemMouseCursors.copy : SystemMouseCursors.click,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (hasForCurrent)
            Positioned(
              left: 28,
              right: 28,
              bottom: -12,
              height: 20,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(cardRadius),
                  boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.32),
                        blurRadius: 22,
                        offset: const Offset(0, 12),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Positioned.fill(
            child: ClipRRect(
              clipBehavior: Clip.antiAliasWithSaveLayer,
              borderRadius: BorderRadius.circular(cardRadius),
              child: Material(
                color: isTextbook ? _rsPanelBg : bg,
                child: InkWell(
                  onTap: () async {
                    if (isPrintMode) {
                      await resState?._handlePrintPick(file);
                      return;
                    }
                    openMetaDialog();
                  },
                  onDoubleTap: isPrintMode ? null : openPrimaryLink,
                  splashColor: Colors.white.withOpacity(0.06),
                  highlightColor: Colors.white.withOpacity(0.03),
                  child: IgnorePointer(
                    ignoring: isPrintMode,
                child: LayoutBuilder(
                  builder: (context, box) {
                    if (!isTextbook) {
                      return _buildWideMeta(context,
                          hasForCurrent: hasForCurrent,
                          currentGrade: currentGrade,
                          isOther: isOther);
                    }
                        final metaMinHeight = _textbookCardMetaHeight;
                        final desiredCoverHeight =
                            box.maxWidth * _textbookCoverA4Ratio;
                    final coverHeight = math.min(desiredCoverHeight,
                        math.max(0.0, box.maxHeight - metaMinHeight));
                    final isFav =
                            resState?._favoriteFileIds.contains(file.id) ??
                                false;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          height: coverHeight,
                          width: double.infinity,
                          child: Listener(
                            behavior: HitTestBehavior.opaque,
                            onPointerSignal: (signal) {
                              if (signal is PointerScrollEvent) {
                                final dx = signal.scrollDelta.dx;
                                final dy = signal.scrollDelta.dy;
                                if (dx != 0 && dx.abs() >= dy.abs()) {
                                  handleGradeDelta(dx < 0 ? 1 : -1);
                                }
                              }
                            },
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                                  onHorizontalDragStart: (_) =>
                                      _gradeDragDx = 0.0,
                              onHorizontalDragUpdate: (d) =>
                                      _handleGradeDragUpdate(
                                          d, handleGradeDelta),
                                  onHorizontalDragEnd: (_) =>
                                      _gradeDragDx = 0.0,
                                  onHorizontalDragCancel: () =>
                                      _gradeDragDx = 0.0,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: hasCoverImage
                                      ? bg
                                      : const Color(0xFF2B2B2B),
                                  image: hasCoverImage
                                      ? DecorationImage(
                                              image: coverImage!,
                                              fit: BoxFit.cover)
                                      : null,
                                ),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    if (!hasCoverImage)
                                      Center(
                                        child: Icon(
                                          file.icon ?? Icons.menu_book,
                                          size: 36,
                                          color: Colors.white60,
                                        ),
                                      ),
                                    if (hasCoverImage &&
                                        hasExplicitIcon &&
                                        file.icon != null)
                                      IgnorePointer(
                                        child: Center(
                                          child: Icon(
                                            file.icon!,
                                            size: 72,
                                                color: Colors.white
                                                    .withOpacity(0.18),
                                          ),
                                        ),
                                      ),
                                    Positioned(
                                      top: 8,
                                      right: 8,
                                      child: InkWell(
                                        onTap: toggleFavorite,
                                            borderRadius:
                                                BorderRadius.circular(16),
                                        child: Container(
                                          padding: const EdgeInsets.all(6),
                                          decoration: BoxDecoration(
                                            color: Colors.transparent,
                                            borderRadius:
                                                BorderRadius.circular(16),
                                          ),
                                          child: Icon(
                                            Icons.bookmark,
                                                size: 20,
                                            color: isFav
                                                ? Colors.amber
                                                : Colors.white70,
                                          ),
                                        ),
                                      ),
                                    ),
                                        Positioned(
                                          bottom: 8,
                                      left: 8,
                                          right: 48,
                                          child: Row(
                                            children: [
                                              _SmallLinkButtonPill(
                                                file: file,
                                                kind: 'ans',
                                                currentGrade: currentGrade,
                                                overlay: true,
                                              ),
                                              const SizedBox(width: 6),
                                              _SmallLinkButtonPill(
                                                file: file,
                                                kind: 'sol',
                                                currentGrade: currentGrade,
                                                overlay: true,
                                              ),
                                            ],
                                          ),
                                    ),
                                    Positioned(
                                      bottom: 8,
                                      right: 8,
                                      child: Container(
                                        width: 32,
                                        height: 32,
                                        decoration: BoxDecoration(
                                              color: Colors.black
                                                  .withOpacity(0.45),
                                          shape: BoxShape.circle,
                                        ),
                                        alignment: Alignment.center,
                                        child: _MoreMenuButton(
                                            file: file,
                                            compact: true,
                                              hitSize: 32,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(12, 6, 12, 2),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: LatexTextRenderer(
                                        file.name,
                                        maxLines: 1,
                                        softWrap: false,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                                color:
                                                    file.textColor ?? _rsText,
                                            fontSize: 18,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: -0.2),
                                      ),
                                    ),
                                    if (displayGrade != null) ...[
                                      const SizedBox(width: 6),
                                      _MiniPill(
                                          text: displayGrade,
                                          fontSize: 13,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 10,
                                                      vertical: 5)),
                                    ],
                                  ],
                                ),
                                    if ((file.description ?? '')
                                        .isNotEmpty) ...[
                                  const SizedBox(height: 1),
                                  LatexTextRenderer(
                                    file.description!,
                                    maxLines: 1,
                                    softWrap: false,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                            color: Colors.white60,
                                            fontSize: 14.5),
                                  ),
                                ],
                                const Spacer(),
                                const SizedBox(height: 10),
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
          ),
        ],
      ),
    );
  }

  Widget _buildWideMeta(BuildContext context,
      {required bool hasForCurrent,
      required String? currentGrade,
      required bool isOther}) {
    final file = widget.file;
    if (isOther) {
      return _buildOtherMeta(context, hasForCurrent: hasForCurrent);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 10, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (file.iconImagePath != null && file.iconImagePath!.isNotEmpty)
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(7),
                    image: DecorationImage(
                        image: FileImage(File(file.iconImagePath!)),
                        fit: BoxFit.cover),
                  ),
                )
              else
                Icon(file.icon ?? Icons.insert_drive_file,
                    color: hasForCurrent
                        ? (file.textColor ?? Colors.white70)
                        : Colors.white24,
                    size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: LatexTextRenderer(
                  file.name,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      color: file.textColor ??
                          (hasForCurrent
                              ? Colors.white
                              : Colors.white38.withOpacity(0.6)),
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.2),
                ),
              ),
              if (!isOther && currentGrade != null) ...[
                const SizedBox(width: 8),
                _MiniPill(
                    text: currentGrade,
                    fontSize: 12,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 5)),
              ],
              const SizedBox(width: 12),
              InkWell(
                onTap: () async {
                  final isFav = (context
                          .findAncestorStateOfType<_ResourcesScreenState>()
                          ?._favoriteFileIds
                          .contains(file.id)) ??
                      false;
                  final state =
                      context.findAncestorStateOfType<_ResourcesScreenState>();
                  if (state != null) {
                    if (isFav) {
                      state._favoriteFileIds.remove(file.id);
                      await DataManager.instance
                          .removeResourceFavorite(file.id);
                    } else {
                      state._favoriteFileIds.add(file.id);
                      await DataManager.instance.addResourceFavorite(file.id);
                    }
                    state.setState(() {});
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.only(left: 6.0),
                  child: Icon(
                    Icons.bookmark,
                    size: 20,
                    color: (context
                                .findAncestorStateOfType<
                                    _ResourcesScreenState>()
                                ?._favoriteFileIds
                                .contains(file.id) ??
                            false)
                        ? Colors.amber
                        : Colors.white38,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if ((file.description ?? '').isNotEmpty)
            LatexTextRenderer(
              file.description!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white60, fontSize: 13.5),
            ),
          const Spacer(),
          Row(
            children: [
              _SmallLinkButtonPill(
                  file: file, kind: 'ans', currentGrade: currentGrade),
              const SizedBox(width: 8),
              _SmallLinkButtonPill(
                  file: file, kind: 'sol', currentGrade: currentGrade),
              const SizedBox(width: 10),
              _BodyExtBadge(file: file, currentGrade: currentGrade),
              const Spacer(),
              _MoreMenuButton(file: file),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildOtherMeta(BuildContext context, {required bool hasForCurrent}) {
    final file = widget.file;
    final pdf = file.linksByGrade['pdf']?.trim() ?? '';
    final hwp = file.linksByGrade['hwp']?.trim() ?? '';
    final hasIconImage =
        file.iconImagePath != null && file.iconImagePath!.isNotEmpty;
    final iconColor = hasForCurrent
        ? (file.textColor ?? Colors.white70)
        : Colors.white38.withOpacity(0.8);
    const titleSize = 22.0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (hasIconImage)
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: Image.file(
                    File(file.iconImagePath!),
                    width: titleSize,
                    height: titleSize,
                    fit: BoxFit.cover,
                  ),
                )
              else
                Icon(
                  file.icon ?? Icons.insert_drive_file,
                  size: titleSize,
                  color: iconColor,
                ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LatexTextRenderer(
                      file.name,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: file.textColor ??
                            (hasForCurrent
                                ? Colors.white
                                : Colors.white38.withOpacity(0.8)),
                        fontSize: titleSize,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.2,
                      ),
                    ),
                    if ((file.description ?? '').isNotEmpty) ...[
                      const SizedBox(height: 6),
                      LatexTextRenderer(
                        file.description!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: _rsTextSub, fontSize: 13.5, height: 1.3),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: () async {
                  final isFav = (context
                          .findAncestorStateOfType<_ResourcesScreenState>()
                          ?._favoriteFileIds
                          .contains(file.id)) ??
                      false;
                  final state =
                      context.findAncestorStateOfType<_ResourcesScreenState>();
                  if (state != null) {
                    if (isFav) {
                      state._favoriteFileIds.remove(file.id);
                      await DataManager.instance
                          .removeResourceFavorite(file.id);
                    } else {
                      state._favoriteFileIds.add(file.id);
                      await DataManager.instance.addResourceFavorite(file.id);
                    }
                    state.setState(() {});
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.only(left: 6.0),
                  child: Icon(
                    Icons.bookmark,
                    size: 20,
                    color: (context
                                .findAncestorStateOfType<
                                    _ResourcesScreenState>()
                                ?._favoriteFileIds
                                .contains(file.id) ??
                            false)
                        ? Colors.amber
                        : Colors.white38,
                  ),
                ),
              ),
            ],
          ),
          const Spacer(),
          Row(
            children: [
              Expanded(
                child: _OtherLinkButtonPill(
                  label: 'PDF',
                  link: pdf,
                  height: 36,
                  fontSize: 14,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _OtherLinkButtonPill(
                  label: 'HWP',
                  link: hwp,
                  height: 36,
                  fontSize: 14,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
              ),
              const SizedBox(width: 10),
              _MoreMenuButton(file: file, compact: true, hitSize: 34),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniPill extends StatelessWidget {
  final String text;
  final double fontSize;
  final EdgeInsetsGeometry? padding;
  const _MiniPill({required this.text, this.fontSize = 11, this.padding});
  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final panelStyle = FabTabBarTokens.previewAcademyPanelStyleFor(brightness);
    return Container(
      padding:
          padding ?? const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: brightness == Brightness.light
            ? Colors.black.withOpacity(0.06)
            : Colors.black.withOpacity(0.2),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(text,
          style: TextStyle(
              color: panelStyle.label,
              fontSize: fontSize,
              fontWeight: FontWeight.w700)),
    );
  }
}

/// Opens the in-app textbook viewer for the `(file_id, grade, kind)` tuple.
/// Falls back to the external launcher if we cannot figure out the academy
/// (e.g. a brand new install before sign-in completes).
Future<void> _openTextbookInAppViewer(
  BuildContext context, {
  required String fileId,
  required String displayName,
  required String gradeLabel,
  required String kind,
}) async {
  try {
    final academyId = await TenantService.instance.getActiveAcademyId();
    if (academyId == null || academyId.isEmpty) {
      return;
    }
    await openTextbookViewerDialog(
      context,
      ref: TextbookPdfRef(
        academyId: academyId,
        fileId: fileId,
        gradeLabel: gradeLabel,
        kind: kind,
        displayName: displayName,
      ),
      title: displayName,
      cacheKey: 'tb|$academyId|$fileId|$gradeLabel|$kind',
    );
  } catch (_) {
    // Viewer failure is non-fatal; silently ignore so we do not crash the
    // resources screen. Any dialog-level errors are already surfaced inside
    // the viewer itself.
  }
}

/// 마이그레이션 교재 PDF를 백그라운드로 받아 우하단 안내창에 진행률을 표시한다.
Future<void> _enqueueTextbookBackgroundDownload(
  BuildContext context, {
  required String fileId,
  required String displayName,
  required String gradeLabel,
  required String kind,
  VoidCallback? onCompleted,
}) async {
  try {
    final academyId = await TenantService.instance.getActiveAcademyId();
    if (academyId == null || academyId.isEmpty) return;
    await TextbookDownloadProgressService.instance.enqueue(
      ref: TextbookPdfRef(
        academyId: academyId,
        fileId: fileId,
        gradeLabel: gradeLabel,
        kind: kind,
        displayName: displayName,
      ),
      title: displayName,
      onCompleted: onCompleted,
    );
  } catch (_) {}
}

class _SmallLinkButton extends StatelessWidget {
  final _ResourceFile file;
  final String kind; // 'ans' | 'sol'
  final String? currentGrade;
  const _SmallLinkButton(
      {required this.file, required this.kind, required this.currentGrade});
  @override
  Widget build(BuildContext context) {
    final key = currentGrade != null ? '${currentGrade}#${kind}' : null;
    final link = key != null ? (file.linksByGrade[key]?.trim() ?? '') : '';
    final enabled = link.isNotEmpty;
    final icon = kind == 'ans' ? Icons.check_circle : Icons.menu_book;
    return Tooltip(
      message: kind == 'ans' ? '정답' : '해설',
      child: InkWell(
        onTap: !enabled
            ? null
            : () async {
                // ans/sol buttons live on textbook cards only. The in-app
                // viewer is gated behind the per-card toggle during the
                // migration so we can compare the old and new flows.
                final useInApp = TextbookViewerPreference.instance.useInApp;
                if ((useInApp || _isStorageBackedTextbookLink(link)) &&
                    currentGrade != null) {
                  await _openTextbookInAppViewer(
                    context,
                    fileId: file.id,
                    displayName:
                        '${file.name} · ${kind == 'ans' ? '정답' : '해설'}',
                    gradeLabel: currentGrade!,
                    kind: kind,
                  );
                  return;
                }
                if (link.startsWith('http://') || link.startsWith('https://')) {
                  final uri = Uri.parse(link);
                  await launchUrl(uri, mode: LaunchMode.platformDefault);
                } else {
                  await OpenFilex.open(link);
                }
              },
        borderRadius: BorderRadius.circular(6),
        child: Icon(icon,
            size: 18, color: enabled ? Colors.white70 : Colors.white30),
      ),
    );
  }
}

class _SmallLinkButtonPill extends StatelessWidget {
  final _ResourceFile file;
  final String kind; // 'ans' | 'sol'
  final String? currentGrade;
  final bool overlay;
  const _SmallLinkButtonPill({
    required this.file,
    required this.kind,
    required this.currentGrade,
    this.overlay = false,
  });
  @override
  Widget build(BuildContext context) {
    final resourcesState =
        context.findAncestorStateOfType<_ResourcesScreenState>();
    final key = currentGrade != null ? '${currentGrade}#${kind}' : null;
    final link = key != null ? (file.linksByGrade[key]?.trim() ?? '') : '';
    final enabled = link.isNotEmpty;
    final isAns = kind == 'ans';
    final isStorageLink = _isStorageBackedTextbookLink(link);
    final cacheFuture = enabled &&
            isStorageLink &&
            currentGrade != null &&
            resourcesState != null
        ? resourcesState._isTextbookPdfCached(
            fileId: file.id,
            gradeLabel: currentGrade!,
            kind: kind,
          )
        : null;
    // 확장자 계산 (호버 시에만 보여줌)
    String? ext;
    if (_isStorageBackedTextbookLink(link)) {
      ext = 'PDF';
    } else if (link.endsWith('.pdf')) {
      ext = 'PDF';
    } else if (link.endsWith('.hwp')) {
      ext = 'HWP';
    }
    return Tooltip(
      message: ext ?? (isAns ? '정답' : '해설'),
      child: InkWell(
        onTap: !enabled
            ? null
            : () async {
                final useInApp = TextbookViewerPreference.instance.useInApp;
                if ((useInApp || _isStorageBackedTextbookLink(link)) &&
                    currentGrade != null) {
                  await _openTextbookInAppViewer(
                    context,
                    fileId: file.id,
                    displayName: '${file.name} · ${isAns ? '정답' : '해설'}',
                    gradeLabel: currentGrade!,
                    kind: kind,
                  );
                  resourcesState?._invalidateTextbookCacheStatus(
                    fileId: file.id,
                    gradeLabel: currentGrade!,
                    kind: kind,
                  );
                  return;
                }
                if (link.startsWith('http://') || link.startsWith('https://')) {
                  final uri = Uri.parse(link);
                  await launchUrl(uri, mode: LaunchMode.platformDefault);
                } else {
                  await OpenFilex.open(link);
                }
              },
        borderRadius: BorderRadius.circular(overlay ? 16 : 8),
        child: cacheFuture == null
            ? _buildPill(enabled: enabled, downloaded: true, isAns: isAns)
            : FutureBuilder<bool>(
                future: cacheFuture,
                builder: (context, snapshot) {
                  final downloaded = snapshot.data == true;
                  return _buildPill(
                    enabled: enabled,
                    downloaded: downloaded,
                    isAns: isAns,
                  );
                },
              ),
      ),
    );
  }

  Widget _buildPill({
    required bool enabled,
    required bool downloaded,
    required bool isAns,
  }) {
    final visuallyEnabled = enabled && downloaded;
    return Container(
      height: overlay ? 32 : 28,
      padding: EdgeInsets.symmetric(horizontal: overlay ? 10 : 8),
          decoration: BoxDecoration(
        color: overlay
            ? Colors.black.withValues(alpha: visuallyEnabled ? 0.45 : 0.22)
            : (visuallyEnabled
                ? const Color(0xFF3A3F44)
                : const Color(0xFF2A2A2A).withValues(alpha: 0.55)),
        borderRadius: BorderRadius.circular(overlay ? 16 : 8),
      ),
      alignment: Alignment.center,
      child: Text(
        isAns ? '정답' : '해설',
        style: TextStyle(
          color: visuallyEnabled ? Colors.white70 : Colors.white30,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _TextbookDownloadOverlay extends StatelessWidget {
  const _TextbookDownloadOverlay();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFFD8D8D8).withValues(alpha: 0.48),
      ),
      child: Center(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.26),
            borderRadius: BorderRadius.circular(18),
          ),
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
                Icon(Icons.arrow_downward_rounded,
                    size: 28, color: Colors.white),
                SizedBox(height: 3),
                SizedBox(
                  width: 38,
                  child: Divider(
                    height: 1,
                    thickness: 2,
                    color: Colors.white,
                  ),
                ),
                SizedBox(height: 7),
                Text(
                  '다운로드',
                  style: TextStyle(
                    color: Colors.white,
                      fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
            ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OtherLinkButtonPill extends StatelessWidget {
  final String label;
  final String link;
  final double height;
  final double fontSize;
  final EdgeInsetsGeometry padding;
  const _OtherLinkButtonPill({
    required this.label,
    required this.link,
    this.height = 28,
    this.fontSize = 12,
    this.padding = const EdgeInsets.symmetric(horizontal: 8),
  });
  @override
  Widget build(BuildContext context) {
    final enabled = link.trim().isNotEmpty;
    return Tooltip(
      message: label,
      child: InkWell(
        onTap: !enabled
            ? null
            : () async {
                final raw = link.trim();
                if (raw.isEmpty) return;
                if (raw.startsWith('http://') || raw.startsWith('https://')) {
                  final uri = Uri.parse(raw);
                  await launchUrl(uri, mode: LaunchMode.platformDefault);
                } else {
                  await OpenFilex.open(raw);
                }
              },
        borderRadius: BorderRadius.circular(8),
        child: Container(
          height: height,
          padding: padding,
          decoration: BoxDecoration(
            color: enabled ? const Color(0xFF3A3F44) : const Color(0xFF2A2A2A),
            borderRadius: BorderRadius.circular(8),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              color: enabled ? Colors.white70 : Colors.white38,
              fontSize: fontSize,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class _BodyExtBadge extends StatelessWidget {
  final _ResourceFile file;
  final String? currentGrade;
  const _BodyExtBadge({required this.file, required this.currentGrade});
  @override
  Widget build(BuildContext context) {
    final key = currentGrade != null ? '${currentGrade}#body' : null;
    final link = key != null ? (file.linksByGrade[key]?.trim() ?? '') : '';
    if (link.isEmpty) return const SizedBox();
    String? ext;
    if (_isStorageBackedTextbookLink(link))
      ext = 'PDF';
    else if (link.endsWith('.pdf'))
      ext = 'PDF';
    else if (link.endsWith('.hwp'))
      ext = 'HWP';
    else
      ext = null;
    if (ext == null) return const SizedBox();
    return Container(
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF2A2A2A),
        borderRadius: BorderRadius.circular(8),
        // 윤곽선 제거
      ),
      alignment: Alignment.center,
      child: Text(ext!,
          style: const TextStyle(
              color: Colors.white70,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2)),
    );
  }
}

class _BookPrintTestBar extends StatefulWidget {
  final double width;
  final double height;
  final Future<void> Function(String range) onPrint;
  const _BookPrintTestBar({
    required this.width,
    required this.height,
    required this.onPrint,
    super.key,
  });

  @override
  State<_BookPrintTestBar> createState() => _BookPrintTestBarState();
}

class _BookPrintTestBarState extends State<_BookPrintTestBar> {
  final TextEditingController _rangeCtrl = TextEditingController();
  bool _printing = false;

  @override
  void dispose() {
    _rangeCtrl.dispose();
    super.dispose();
  }

  Future<void> _handlePrint() async {
    if (_printing) return;
    setState(() {
      _printing = true;
    });
    try {
      await widget.onPrint(_rangeCtrl.text.trim());
    } finally {
      if (mounted) {
        setState(() {
          _printing = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final inputHeight = math.min(28.0, widget.height - 8);
    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: _rsPanelBg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: _rsBorder),
        ),
        child: Row(
          children: [
            Expanded(
              child: SizedBox(
                height: inputHeight,
                child: TextField(
                  controller: _rangeCtrl,
                  enabled: !_printing,
                  onSubmitted: (_) => _handlePrint(),
                  style: const TextStyle(color: _rsText, fontSize: 12),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    hintText: '페이지 (예: 10-15,20)',
                    hintStyle: const TextStyle(color: _rsTextSub, fontSize: 11),
                    filled: true,
                    fillColor: const Color(0xFF151515),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: const BorderSide(color: _rsBorder)),
                    enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: const BorderSide(color: _rsBorder)),
                    focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: const BorderSide(color: Color(0xFF3B84C9))),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: inputHeight,
              child: FilledButton(
                onPressed: _printing ? null : _handlePrint,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF3B84C9),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  textStyle: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w600),
                  minimumSize: const Size(0, 0),
                ),
                child: _printing
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('인쇄'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PrintRangeDialog extends StatefulWidget {
  final _ResourceFile file;
  final String? gradeLabel;
  const _PrintRangeDialog({required this.file, this.gradeLabel});

  @override
  State<_PrintRangeDialog> createState() => _PrintRangeDialogState();
}

class _PrintRangeDialogState extends State<_PrintRangeDialog> {
  late final ImeAwareTextEditingController _rangeCtrl;
  bool _unitLoading = false;
  String? _unitErrorText;
  List<_PrintBigUnitNode> _units = const <_PrintBigUnitNode>[];
  bool _unitMode = false;
  String? _expandedBigKey;
  String? _expandedMidKey;

  @override
  void initState() {
    super.initState();
    _rangeCtrl = ImeAwareTextEditingController(text: '');
    _loadUnitMetadata();
  }

  @override
  void dispose() {
    _rangeCtrl.dispose();
    super.dispose();
  }

  int? _toInt(dynamic v) {
    if (v == null) return null;
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v.trim());
    return null;
  }

  int _orderIndex(dynamic v) => _toInt(v) ?? (1 << 30);

  String _orderText(int order) => order >= (1 << 29) ? '-' : '${order + 1}';

  Future<void> _loadUnitMetadata() async {
    final gradeLabel = (widget.gradeLabel ?? '').trim();
    final bookId = widget.file.id.trim();
    if (gradeLabel.isEmpty || bookId.isEmpty) return;
    setState(() {
      _unitLoading = true;
      _unitErrorText = null;
    });
    try {
      final row = await DataManager.instance.loadTextbookMetadataPayload(
        bookId: bookId,
        gradeLabel: gradeLabel,
      );
      final units = _parseUnits(row?['payload']);
      if (!mounted) return;
      setState(() {
        _units = units;
        _unitMode = units.isNotEmpty;
        _unitLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _unitLoading = false;
        _unitErrorText = '단원 메타데이터를 불러오지 못했어요.';
      });
    }
  }

  List<_PrintBigUnitNode> _parseUnits(dynamic payload) {
    if (payload is! Map) return const <_PrintBigUnitNode>[];
    final unitsRaw = payload['units'];
    if (unitsRaw is! List) return const <_PrintBigUnitNode>[];
    final units = unitsRaw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList()
      ..sort((a, b) => _orderIndex(a['order_index'])
          .compareTo(_orderIndex(b['order_index'])));

    final out = <_PrintBigUnitNode>[];
    for (final u in units) {
      final big = _PrintBigUnitNode(
        name: (u['name'] as String?)?.trim().isNotEmpty == true
            ? (u['name'] as String).trim()
            : '대단원',
        orderIndex: _orderIndex(u['order_index']),
      );
      final midsRaw = u['middles'];
      if (midsRaw is List) {
        final mids = midsRaw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
          ..sort((a, b) => _orderIndex(a['order_index'])
              .compareTo(_orderIndex(b['order_index'])));
        for (final m in mids) {
          final mid = _PrintMidUnitNode(
            name: (m['name'] as String?)?.trim().isNotEmpty == true
                ? (m['name'] as String).trim()
                : '중단원',
            orderIndex: _orderIndex(m['order_index']),
          );
          // 개념서(개념원리)면 sub_units(실제 소단원), 그 외면 smalls.
          for (final s in displaySubUnitsForMid(m)) {
              mid.smalls.add(
                _PrintSmallUnitNode(
                name: s.name,
                orderIndex: s.order,
                startPage: s.startPage,
                endPage: s.endPage,
              ),
            );
          }
          big.middles.add(mid);
        }
      }
      out.add(big);
    }
    return out;
  }

  Widget _buildModeChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? const Color(0x1A33A373) : _rsFieldBg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? _rsAccent : _rsBorder,
            width: selected ? 1.2 : 1,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? _rsText : _rsTextSub,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _buildTreeCheckbox({
    required bool value,
    required ValueChanged<bool?>? onChanged,
  }) {
    return SizedBox(
      width: 18,
      height: 18,
      child: Checkbox(
        value: value,
        onChanged: onChanged,
        visualDensity: const VisualDensity(horizontal: -4, vertical: -4),
        side: const BorderSide(color: _rsBorder),
        activeColor: _rsAccent,
      ),
    );
  }

  bool _hasEditableSmallInBig(_PrintBigUnitNode big) {
    for (final mid in big.middles) {
      if (_hasEditableSmallInMid(mid)) return true;
    }
    return false;
  }

  bool _hasEditableSmallInMid(_PrintMidUnitNode mid) => mid.smalls.isNotEmpty;

  void _toggleBig(_PrintBigUnitNode big, bool selected) {
    for (final mid in big.middles) {
      mid.selected = selected;
      for (final small in mid.smalls) {
        small.selected = selected;
      }
    }
    big.selected = selected;
    setState(() {});
  }

  void _toggleMid(_PrintBigUnitNode big, _PrintMidUnitNode mid, bool selected) {
    for (final small in mid.smalls) {
      small.selected = selected;
    }
    mid.selected = selected;
    big.selected = big.middles.every((m) => m.selected);
    setState(() {});
  }

  void _toggleSmall(
    _PrintBigUnitNode big,
    _PrintMidUnitNode mid,
    _PrintSmallUnitNode small,
    bool selected,
  ) {
    small.selected = selected;
    mid.selected = mid.smalls.isNotEmpty && mid.smalls.every((s) => s.selected);
    big.selected =
        big.middles.isNotEmpty && big.middles.every((m) => m.selected);
    setState(() {});
  }

  String _smallPageText(_PrintSmallUnitNode small) {
    final start = small.startPage;
    final end = small.endPage;
    if (start == null && end == null) return '';
    if (start != null && end != null) {
      if (start == end) return 'p.$start';
      return 'p.$start-$end';
    }
    return start != null ? 'p.$start' : 'p.$end';
  }

  Set<int> _pagesForSmall(_PrintSmallUnitNode small) {
    final out = <int>{};
    int? start = small.startPage;
    int? end = small.endPage;
    if (start == null && end == null) return out;
    start ??= end;
    end ??= start;
    if (start == null || end == null) return out;
    if (start > end) {
      final t = start;
      start = end;
      end = t;
    }
    for (int p = start; p <= end; p++) {
      if (p > 0) out.add(p);
    }
    return out;
  }

  Set<int> _collectSelectedPages() {
    final out = <int>{};
    for (final big in _units) {
      for (final mid in big.middles) {
        for (final small in mid.smalls) {
          if (!small.selected) continue;
          out.addAll(_pagesForSmall(small));
        }
      }
    }
    return out;
  }

  String _pagesToRangeText(Set<int> pages) {
    if (pages.isEmpty) return '';
    final sorted = pages.toList()..sort();
    final chunks = <String>[];
    int start = sorted.first;
    int prev = sorted.first;
    for (int i = 1; i < sorted.length; i++) {
      final cur = sorted[i];
      if (cur == prev + 1) {
        prev = cur;
        continue;
      }
      chunks.add(start == prev ? '$start' : '$start-$prev');
      start = cur;
      prev = cur;
    }
    chunks.add(start == prev ? '$start' : '$start-$prev');
    return chunks.join(',');
  }

  Widget _buildUnitTree() {
    if (_unitLoading) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 22),
        decoration: BoxDecoration(
          color: _rsPanelBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _rsBorder),
        ),
        child: const Center(
          child: YggLoadingIndicator(size: 18, strokeWidth: 2),
        ),
      );
    }
    if (_unitErrorText != null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: _rsPanelBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _rsBorder),
        ),
        child: Text(
          _unitErrorText!,
          style: const TextStyle(color: _rsTextSub, fontSize: 12.5),
        ),
      );
    }
    if (_units.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: _rsPanelBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _rsBorder),
        ),
        child: const Text(
          '메타데이터 단원 정보가 없습니다.',
          style: TextStyle(color: _rsTextSub, fontSize: 12.5),
        ),
      );
    }
    final selectedPages = _collectSelectedPages();
    final selectedRange = _pagesToRangeText(selectedPages);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: _rsPanelBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _rsBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (selectedRange.isNotEmpty)
            Text(
              '선택 페이지: $selectedRange',
              style: const TextStyle(
                color: _rsTextSub,
                fontSize: 11.8,
                fontWeight: FontWeight.w600,
              ),
            ),
          if (selectedRange.isNotEmpty) const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 300),
            child: SingleChildScrollView(
              child: Theme(
                data: Theme.of(context).copyWith(
                  dividerColor: Colors.transparent,
                  splashColor: Colors.transparent,
                  highlightColor: Colors.transparent,
                ),
                child: Column(
                  children: [
                    for (final big in _units)
                      ExpansionTile(
                        key: ValueKey(
                          'print_big_${big.orderIndex}_${_expandedBigKey ?? ''}',
                        ),
                        initiallyExpanded:
                            _expandedBigKey == 'big:${big.orderIndex}',
                        onExpansionChanged: (expanded) {
                          setState(() {
                            final key = 'big:${big.orderIndex}';
                            if (expanded) {
                              _expandedBigKey = key;
                            } else if (_expandedBigKey == key) {
                              _expandedBigKey = null;
                              _expandedMidKey = null;
                            }
                          });
                        },
                        tilePadding: const EdgeInsets.symmetric(
                            horizontal: 2, vertical: 2),
                        childrenPadding:
                            const EdgeInsets.fromLTRB(10, 0, 10, 8),
                        iconColor: _rsTextSub,
                        collapsedIconColor: _rsTextSub,
                        title: Row(
                          children: [
                            _buildTreeCheckbox(
                              value: big.selected,
                              onChanged: _hasEditableSmallInBig(big)
                                  ? (v) => _toggleBig(big, v ?? false)
                                  : null,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: LatexTextRenderer(
                                '${_orderText(big.orderIndex)}. ${big.name}',
                                style: const TextStyle(
                                  color: _rsText,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                        children: [
                          for (final mid in big.middles)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: ExpansionTile(
                                key: ValueKey(
                                  'print_mid_${big.orderIndex}_${mid.orderIndex}_${_expandedMidKey ?? ''}',
                                ),
                                initiallyExpanded: _expandedMidKey ==
                                    'big:${big.orderIndex}|mid:${mid.orderIndex}',
                                onExpansionChanged: (expanded) {
                                  setState(() {
                                    final bigKey = 'big:${big.orderIndex}';
                                    final midKey =
                                        'big:${big.orderIndex}|mid:${mid.orderIndex}';
                                    if (expanded) {
                                      _expandedBigKey = bigKey;
                                      _expandedMidKey = midKey;
                                    } else if (_expandedMidKey == midKey) {
                                      _expandedMidKey = null;
                                    }
                                  });
                                },
                                tilePadding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 1),
                                childrenPadding:
                                    const EdgeInsets.fromLTRB(8, 0, 8, 8),
                                iconColor: _rsTextSub,
                                collapsedIconColor: _rsTextSub,
                                title: Row(
                                  children: [
                                    _buildTreeCheckbox(
                                      value: mid.selected,
                                      onChanged: _hasEditableSmallInMid(mid)
                                          ? (v) =>
                                              _toggleMid(big, mid, v ?? false)
                                          : null,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: LatexTextRenderer(
                                        '${_orderText(big.orderIndex)}.${_orderText(mid.orderIndex)} ${mid.name}',
                                        style: const TextStyle(
                                          color: _rsText,
                                          fontWeight: FontWeight.w600,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                children: [
                                  for (final small in mid.smalls)
                                    Builder(builder: (_) {
                                      final pageText = _smallPageText(small);
                                      final titleText = pageText.isEmpty
                                          ? small.name
                                          : '${small.name} ($pageText)';
                                      return Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                            4, 3, 4, 3),
                                        child: InkWell(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          mouseCursor: SystemMouseCursors.click,
                                          onTap: () => _toggleSmall(
                                            big,
                                            mid,
                                            small,
                                            !small.selected,
                                          ),
                                          child: AnimatedContainer(
                                            duration: const Duration(
                                                milliseconds: 140),
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 8, vertical: 7),
                                            decoration: BoxDecoration(
                                              color: small.selected
                                                  ? const Color(0x1A33A373)
                                                  : Colors.transparent,
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              border: Border.all(
                                                color: small.selected
                                                    ? _rsAccent
                                                    : _rsBorder
                                                        .withOpacity(0.8),
                                              ),
                                            ),
                                            child: Row(
                                              children: [
                                                _buildTreeCheckbox(
                                                  value: small.selected,
                                                  onChanged: (v) =>
                                                      _toggleSmall(
                                                    big,
                                                    mid,
                                                    small,
                                                    v ?? false,
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                Expanded(
                                                  child: LatexTextRenderer(
                                                    '${_orderText(big.orderIndex)}.${_orderText(mid.orderIndex)}.(${_orderText(small.orderIndex)}) $titleText',
                                                    style: const TextStyle(
                                                      color: _rsTextSub,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      fontSize: 12.5,
                                                      height: 1.2,
                                                    ),
                                                    maxLines: 1,
                                                    softWrap: false,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      );
                                    }),
                                ],
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _submitPrint() {
    if (_unitMode) {
      final range = _pagesToRangeText(_collectSelectedPages());
      if (range.isEmpty) {
        showAppSnackBar(context, '인쇄할 단원을 선택하세요.');
        return;
      }
      Navigator.of(context).pop(range);
      return;
    }
    Navigator.of(context).pop(_rangeCtrl.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final gradeLabel = widget.gradeLabel;
    final hasUnitFeature =
        _unitLoading || _unitErrorText != null || _units.isNotEmpty;
    return AlertDialog(
      backgroundColor: context.yggSurfaceBase,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
      contentPadding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
      actionsPadding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
      title: const Text('페이지 범위',
          style: TextStyle(color: _rsText, fontWeight: FontWeight.w900)),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LatexTextRenderer(
              widget.file.name,
              style: const TextStyle(
                  color: _rsText, fontSize: 14, fontWeight: FontWeight.w800),
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
            ),
            if (gradeLabel != null && gradeLabel.isNotEmpty) ...[
              const SizedBox(height: 4),
              LatexTextRenderer(
                gradeLabel,
                style: const TextStyle(color: _rsTextSub, fontSize: 12),
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            const SizedBox(height: 12),
            if (hasUnitFeature) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _buildModeChip(
                    label: '페이지 입력',
                    selected: !_unitMode,
                    onTap: () {
                      if (!_unitMode) return;
                      setState(() => _unitMode = false);
                    },
                  ),
                  _buildModeChip(
                    label: '단원 선택',
                    selected: _unitMode,
                    onTap: () {
                      if (_unitMode) return;
                      setState(() => _unitMode = true);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 10),
            ],
            if (!_unitMode) ...[
              TextField(
                controller: _rangeCtrl,
                cursorColor: _rsAccent,
                style: const TextStyle(color: _rsText, fontSize: 14),
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  hintText: '예: 10-15,20 (비우면 전체 인쇄)',
                  hintStyle: const TextStyle(color: _rsTextSub, fontSize: 12),
                  filled: true,
                  fillColor: _rsFieldBg,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: _rsBorder)),
                  enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: _rsBorder)),
                  focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: _rsAccent)),
                ),
              ),
              const SizedBox(height: 6),
              const Text('비우면 전체 인쇄',
                  style: TextStyle(color: _rsTextSub, fontSize: 11)),
            ] else
              _buildUnitTree(),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('취소', style: TextStyle(color: _rsTextSub)),
        ),
        FilledButton(
          onPressed: _submitPrint,
          style: FilledButton.styleFrom(backgroundColor: _rsAccent),
          child: const Text('인쇄'),
        ),
      ],
    );
  }
}

class _PrintBigUnitNode {
  final String name;
  final int orderIndex;
  final List<_PrintMidUnitNode> middles = <_PrintMidUnitNode>[];
  bool selected = false;

  _PrintBigUnitNode({
    required this.name,
    required this.orderIndex,
  });
}

class _PrintMidUnitNode {
  final String name;
  final int orderIndex;
  final List<_PrintSmallUnitNode> smalls = <_PrintSmallUnitNode>[];
  bool selected = false;

  _PrintMidUnitNode({
    required this.name,
    required this.orderIndex,
  });
}

class _PrintSmallUnitNode {
  final String name;
  final int orderIndex;
  final int? startPage;
  final int? endPage;
  bool selected = false;

  _PrintSmallUnitNode({
    required this.name,
    required this.orderIndex,
    required this.startPage,
    required this.endPage,
  });
}

class _MoreMenuButton extends StatelessWidget {
  final _ResourceFile file;
  final bool compact;
  final double? hitSize;
  const _MoreMenuButton(
      {required this.file, this.compact = false, this.hitSize});
  @override
  Widget build(BuildContext context) {
    final iconWidget = Icon(Icons.more_horiz,
        size: 18, color: Colors.white.withOpacity(compact ? 0.75 : 0.6));
    final resourcesState =
        context.findAncestorStateOfType<_ResourcesScreenState>();
    final isTextbook = resourcesState?._currentCategory == 'textbook';
    final double effectiveHitSize = hitSize ?? 32.0;
    final Widget compactChild = SizedBox(
      width: effectiveHitSize,
      height: effectiveHitSize,
      child: Center(child: iconWidget),
    );
    return PopupMenuButton<String>(
      tooltip: '메뉴',
      position: PopupMenuPosition.under,
      offset: const Offset(8, -6),
      padding:
          compact ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 8),
      icon: compact ? null : iconWidget,
      child: compact ? compactChild : null,
      itemBuilder: (ctx) => <PopupMenuEntry<String>>[
        if (isTextbook) ...[
          PopupMenuItem<String>(
            value: 'meta',
            child: Row(children: const [
              Icon(Icons.edit, size: 16, color: _rsTextSub),
              SizedBox(width: 8),
              Text('정보 수정', style: TextStyle(color: _rsText))
            ]),
          ),
          PopupMenuItem<String>(
            value: 'links',
            child: Row(children: const [
              Icon(Icons.link, size: 16, color: _rsTextSub),
              SizedBox(width: 8),
              Text('링크/표지 수정', style: TextStyle(color: _rsText))
            ]),
          ),
        ] else ...[
          PopupMenuItem<String>(
            value: 'edit',
            child: Row(children: const [
              Icon(Icons.edit, size: 16, color: _rsTextSub),
              SizedBox(width: 8),
              Text('수정', style: TextStyle(color: _rsText))
            ]),
          ),
        ],
        PopupMenuItem<String>(
          value: 'delete',
          child: Row(children: const [
            Icon(Icons.delete, size: 16, color: _rsTextSub),
            SizedBox(width: 8),
            Text('삭제', style: TextStyle(color: _rsText))
          ]),
        ),
      ],
      color: _rsPanelBg,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: _rsBorder)),
      surfaceTintColor: Colors.transparent,
      onSelected: (value) async {
        Future<void> updateStateWithFile(_ResourceFile updated) async {
          if (resourcesState != null) {
            final idx =
                resourcesState._files.indexWhere((e) => e.id == updated.id);
            if (idx != -1) {
              resourcesState.setState(() {
                resourcesState._files[idx] = updated;
              });
            }
          }
        }

        Future<Map<String, String>?> openLinksDialog(_ResourceFile base) async {
          Map<String, String> initialLinks = {};
          try {
            initialLinks =
                await DataManager.instance.loadResourceFileLinks(base.id);
          } catch (_) {}
          final linksRes = await showDialog<Map<String, dynamic>>(
            context: context,
            builder: (ctx) => (resourcesState?._currentCategory == 'other')
                ? _OtherFileLinksDialog(meta: base, initialLinks: initialLinks)
                : _FileLinksDialog(meta: base, initialLinks: initialLinks),
          );
          if (linksRes != null && linksRes['links'] is Map<String, String>) {
            return Map<String, String>.from(linksRes['links'] as Map);
          }
          return null;
        }

        if (value == 'meta') {
          final metaRes = await showDialog<Map<String, dynamic>>(
            context: context,
            builder: (ctx) => _FileMetaDialog(
              initial: file,
              isTextbook: true,
              title: '책 정보 수정',
              submitLabel: '저장',
            ),
          );
          if (metaRes != null && metaRes['file'] is _ResourceFile) {
            final edited = metaRes['file'] as _ResourceFile;
            await updateStateWithFile(edited);
            try {
              await DataManager.instance.saveResourceFile({
                'id': edited.id,
                'name': edited.name,
                'description': edited.description,
                'parent_id': edited.parentId,
                if (resourcesState != null)
                  'category': resourcesState._currentCategory,
                'icon_code': edited.icon?.codePoint,
                'icon_image_path': edited.iconImagePath,
              });
            } catch (_) {}
          }
        } else if (value == 'links') {
          final newLinks = await openLinksDialog(file);
          if (newLinks != null) {
            final edited = file.copyWith(linksByGrade: newLinks);
            await updateStateWithFile(edited);
            try {
              await DataManager.instance
                  .saveResourceFileLinks(edited.id, newLinks);
            } catch (_) {}
          }
        } else if (value == 'edit') {
          final metaRes = await showDialog<Map<String, dynamic>>(
            context: context,
            builder: (ctx) => _FileMetaDialog(
              initial: file,
              title: '파일 정보 수정',
              submitLabel: '다음',
            ),
          );
          if (metaRes != null && metaRes['file'] is _ResourceFile) {
            var edited = metaRes['file'] as _ResourceFile;
            final newLinks = await openLinksDialog(edited);
            if (newLinks != null) {
              edited = edited.copyWith(linksByGrade: newLinks);
            }
            await updateStateWithFile(edited);
            try {
              await DataManager.instance.saveResourceFile({
                'id': edited.id,
                'name': edited.name,
                'description': edited.description,
                'parent_id': edited.parentId,
                if (resourcesState != null)
                  'category': resourcesState._currentCategory,
                'icon_code': edited.icon?.codePoint,
                'icon_image_path': edited.iconImagePath,
              });
            } catch (_) {}
            if (newLinks != null) {
              try {
                await DataManager.instance
                    .saveResourceFileLinks(edited.id, newLinks);
              } catch (_) {}
            }
          }
        } else if (value == 'delete') {
          final ok = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              backgroundColor: context.yggSurfaceBase,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
              title: const Text('삭제',
                  style:
                      TextStyle(color: _rsText, fontWeight: FontWeight.w900)),
              content: const Text('이 파일을 삭제할까요?',
                  style: TextStyle(color: _rsTextSub)),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('취소', style: TextStyle(color: _rsTextSub)),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: FilledButton.styleFrom(backgroundColor: _rsAccent),
                  child: const Text('삭제'),
                ),
              ],
            ),
          );
          if (ok == true) {
            // 화면 상단의 상태를 찾아 삭제 요청을 위임
            if (resourcesState != null) {
              final idx =
                  resourcesState._files.indexWhere((e) => e.id == file.id);
              if (idx != -1) {
                resourcesState.setState(() {
                  resourcesState._files.removeAt(idx);
                });
                await DataManager.instance.deleteResourceFile(file.id);
              }
            }
          }
        }
      },
    );
  }
}

class _FileCreateDialog extends StatefulWidget {
  final String title;
  final String nameLabel;
  final bool allowColor;
  const _FileCreateDialog({
    this.title = '파일 추가',
    this.nameLabel = '파일 이름',
    this.allowColor = false,
  });
  @override
  State<_FileCreateDialog> createState() => _FileCreateDialogState();
}

class _FileMetaDialog extends StatefulWidget {
  final _ResourceFile initial;
  final bool isTextbook;
  final String title;
  final String submitLabel;
  const _FileMetaDialog({
    required this.initial,
    this.isTextbook = false,
    this.title = '파일 정보 수정',
    this.submitLabel = '다음',
  });
  @override
  State<_FileMetaDialog> createState() => _FileMetaDialogState();
}

class _FileMetaDialogState extends State<_FileMetaDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _descController;
  Color? _selectedColor;
  IconData? _selectedIcon;
  String? _iconImagePath;
  Color? _selectedTextColor;
  final List<Color> _fixedPalette = const [
    _ResColors.container1,
    _ResColors.container2,
    _ResColors.container3,
    _ResColors.container4,
    _ResColors.container5,
    _ResColors.blue1,
    _ResColors.blue2,
    _ResColors.blue3,
    _ResColors.blue4,
    _ResColors.blue5,
    Color(0xFF212A31), // UltraDark c1
    Color(0xFF1E252E), // UltraDark c2
    Color(0xFF1B2029), // UltraDark c3
    Color(0xFF181B24), // UltraDark c4
    Color(0xFF15181F), // UltraDark c5
  ];
  @override
  void initState() {
    super.initState();
    _nameController = ImeAwareTextEditingController(text: widget.initial.name);
    _descController =
        ImeAwareTextEditingController(text: widget.initial.description ?? '');
    _selectedColor = widget.initial.color;
    _selectedIcon = widget.initial.icon ?? Icons.insert_drive_file;
    _iconImagePath = widget.initial.iconImagePath;
    _selectedTextColor = widget.initial.textColor;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    super.dispose();
  }

  InputDecoration _buildStudentInputDecoration(String label) {
    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(color: Color(0xFF9FB3B3), fontSize: 14),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: const Color(0xFF3A3F44).withOpacity(0.6)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: Color(0xFF33A373)),
      ),
      filled: true,
      fillColor: const Color(0xFF15171C),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dialogWidth = widget.isTextbook ? 420.0 : 560.0;
    return AlertDialog(
      backgroundColor: context.yggSurfaceBase,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      title: Text(widget.title,
          style: const TextStyle(color: _rsText, fontWeight: FontWeight.w900)),
      content: SizedBox(
        width: dialogWidth,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _nameController,
              style: const TextStyle(color: Color(0xFFEAF2F2)),
              decoration: _buildStudentInputDecoration(
                  widget.isTextbook ? '책 이름' : '파일 이름'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _descController,
              style: const TextStyle(color: Color(0xFFEAF2F2)),
              maxLines: 2,
              decoration: _buildStudentInputDecoration('설명'),
            ),
            const SizedBox(height: 12),
            Text(widget.isTextbook ? '아이콘' : '아이콘 (이미지 업로드 가능)',
                style: const TextStyle(
                    color: _rsTextSub,
                    fontSize: 12,
                    fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _gradeIconPack
                  .map((ico) => _IconChoice(iconData: ico))
                  .toList(),
            ),
            if (!widget.isTextbook) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  SizedBox(
                    height: 36,
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final typeGroup = XTypeGroup(
                            label: 'image',
                            extensions: ['png', 'jpg', 'jpeg', 'webp', 'gif']);
                        final f =
                            await openFile(acceptedTypeGroups: [typeGroup]);
                        if (f != null) setState(() => _iconImagePath = f.path);
                      },
                      icon: const Icon(Icons.upload_file, size: 16),
                      label: const Text('이미지'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _rsText,
                        side: const BorderSide(color: _rsBorder),
                        backgroundColor: _rsPanelBg,
                        shape: const StadiumBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (_iconImagePath != null && _iconImagePath!.isNotEmpty)
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: _rsBorder, width: 1),
                        image: DecorationImage(
                            image: FileImage(File(_iconImagePath!)),
                            fit: BoxFit.cover),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소', style: TextStyle(color: _rsTextSub))),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: _rsAccent),
          onPressed: () {
            Navigator.pop(context, {
              'file': widget.initial.copyWith(
                name: _nameController.text.trim(),
                description: _descController.text.trim(),
                color: _selectedColor,
                icon: _selectedIcon,
                iconImagePath: _iconImagePath,
                textColor: _selectedTextColor,
              ),
            });
          },
          child: Text(widget.submitLabel),
        ),
      ],
    );
  }
}

class _IconChoice extends StatelessWidget {
  final IconData iconData;
  const _IconChoice({required this.iconData});
  @override
  Widget build(BuildContext context) {
    final state = context.findAncestorStateOfType<_FileMetaDialogState>();
    final isSelected = state?._selectedIcon == iconData;
    return InkWell(
      onTap: () => state?.setState(() {
        state._selectedIcon = iconData;
        // 아이콘을 선택하면 이미지 사용을 비활성화하여 카드가 아이콘을 표시하도록 함
        state._iconImagePath = null;
      }),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 34,
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
              color: isSelected == true ? Colors.white : Colors.white24,
              width: isSelected == true ? 2.0 : 1.0),
        ),
        child: Icon(iconData, size: 18, color: Colors.white70),
      ),
    );
  }
}

class _IconPickItem extends StatelessWidget {
  final IconData iconData;
  const _IconPickItem({required this.iconData});
  @override
  Widget build(BuildContext context) {
    final state = context.findAncestorStateOfType<_FileCreateDialogState>();
    final selected = state?._selectedIcon == iconData;
    return InkWell(
      onTap: () => state?.setState(() {
        state._selectedIcon = iconData;
        // 아이콘을 선택하면 이미지 사용을 비활성화하여 카드가 아이콘을 표시하도록 함
        state._iconImagePath = null;
      }),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected == true ? _rsAccent.withOpacity(0.12) : _rsPanelBg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
              color: selected == true ? _rsAccent : _rsBorder,
              width: selected == true ? 2 : 1),
        ),
        child: Icon(iconData,
            size: 20, color: selected == true ? _rsText : _rsTextSub),
      ),
    );
  }
}

class _FileCreateDialogState extends State<_FileCreateDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _descController;
  IconData? _selectedIcon;
  String? _iconImagePath;
  bool _isCoverDrag = false;
  Color? _selectedColor;
  static const List<Color> _otherPalette = [
    Color(0xFF2E7D32),
    Color(0xFF1565C0),
    Color(0xFF6A1B9A),
    Color(0xFFEF6C00),
    Color(0xFF00838F),
    Color(0xFF5D4037),
    Color(0xFF455A64),
    Color(0xFFB71C1C),
    Color(0xFF3F4A62),
    Color(0xFF4C5A4F),
    Color(0xFF5A4E3B),
    Color(0xFF4A3B45),
    Color(0xFF425B6B),
    Color(0xFF556B5A),
    Color(0xFF5C4A4A),
    Color(0xFF4C4F57),
    Color(0xFF3B4048),
    Color(0xFF3E4A42),
    Color(0xFF4B483F),
    Color(0xFF4C414C),
    Color(0xFF384C5C),
    Color(0xFF4A5C50),
    Color(0xFF5B5050),
    Color(0xFF40474F),
  ];

  @override
  void initState() {
    super.initState();
    _nameController = ImeAwareTextEditingController();
    _descController = ImeAwareTextEditingController();
    _selectedIcon = Icons.insert_drive_file;
    _selectedColor = widget.allowColor ? _otherPalette.first : null;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    super.dispose();
  }

  void _handleSave() {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      showAppSnackBar(context, '이름을 입력하세요.');
      return;
    }
    Navigator.of(context).pop({
      'meta': _ResourceFile(
        id: const Uuid().v4(),
        name: name,
        icon: _selectedIcon,
        iconImagePath: _iconImagePath,
        color: _selectedColor,
        textColor: null,
        description: _descController.text.trim(),
        parentId: null,
        position: const Offset(0, 0),
        size: const Size(230, 80),
      )
    });
  }

  InputDecoration _buildStudentInputDecoration(String label) {
    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(color: Color(0xFF9FB3B3), fontSize: 14),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: const Color(0xFF3A3F44).withOpacity(0.6)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: Color(0xFF33A373)),
      ),
      filled: true,
      fillColor: const Color(0xFF15171C),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isBookDialog = widget.nameLabel.contains('책');
    final dialogWidth = isBookDialog ? 420.0 : 392.0;
    return AlertDialog(
      backgroundColor: context.yggSurfaceBase,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      title: Text(widget.title,
          style: const TextStyle(color: _rsText, fontWeight: FontWeight.w900)),
      content: SizedBox(
        width: dialogWidth,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _nameController,
              style: const TextStyle(color: Color(0xFFEAF2F2)),
              decoration: _buildStudentInputDecoration(widget.nameLabel),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _descController,
              style: const TextStyle(color: Color(0xFFEAF2F2)),
              maxLines: 2,
              decoration: _buildStudentInputDecoration('설명'),
            ),
            const SizedBox(height: 16),
            if (widget.allowColor) ...[
              const Text('색상',
                  style: TextStyle(
                      color: _rsTextSub,
                      fontSize: 12,
                      fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: _otherPalette.map((c) {
                  final selected = _selectedColor?.value == c.value;
                  return InkWell(
                    onTap: () => setState(() => _selectedColor = c),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: c,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: selected ? Colors.white : Colors.white24,
                            width: selected ? 2 : 1),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
            ],
            const Text('아이콘',
                style: TextStyle(
                    color: _rsTextSub,
                    fontSize: 12,
                    fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            GridView.count(
              crossAxisCount: 8,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              children: _gradeIconPack
                  .map((ico) => _IconPickItem(iconData: ico))
                  .toList(),
            ),
            if (!isBookDialog) ...[
              const SizedBox(height: 14),
              const Text('아이콘 이미지 (드롭/업로드)',
                  style: TextStyle(
                      color: _rsTextSub,
                      fontSize: 12,
                      fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              DropTarget(
                onDragEntered: (_) => setState(() => _isCoverDrag = true),
                onDragExited: (_) => setState(() => _isCoverDrag = false),
                onDragDone: (detail) {
                  if (detail.files.isEmpty) return;
                  final xf = detail.files.first;
                  final path = xf.path;
                  if (path == null || path.isEmpty) {
                    setState(() => _isCoverDrag = false);
                    return;
                  }
                  final ext = p.extension(path).toLowerCase();
                  const allowed = ['.png', '.jpg', '.jpeg', '.webp', '.gif'];
                  if (!allowed.contains(ext)) {
                    setState(() => _isCoverDrag = false);
                    showAppSnackBar(context, '이미지 파일만 드롭할 수 있어요.');
                    return;
                  }
                  setState(() {
                    _iconImagePath = path;
                    _isCoverDrag = false;
                  });
                },
                child: InkWell(
                  onTap: () async {
                    final typeGroup = XTypeGroup(
                        label: 'image',
                        extensions: ['png', 'jpg', 'jpeg', 'webp', 'gif']);
                    final f = await openFile(acceptedTypeGroups: [typeGroup]);
                    if (f != null) setState(() => _iconImagePath = f.path);
                  },
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    height: 68,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: _rsPanelBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                          color: _isCoverDrag ? _rsAccent : _rsBorder,
                          width: _isCoverDrag ? 1.6 : 1),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.upload_file,
                            size: 18, color: _rsTextSub),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _iconImagePath != null && _iconImagePath!.isNotEmpty
                                ? '이미지 변경 또는 드롭'
                                : '이미지 추가 또는 드롭',
                            style: const TextStyle(
                                color: _rsTextSub,
                                fontSize: 12,
                                fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (_iconImagePath != null &&
                            _iconImagePath!.isNotEmpty)
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: _rsBorder, width: 1),
                              image: DecorationImage(
                                  image: FileImage(File(_iconImagePath!)),
                                  fit: BoxFit.cover),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('취소', style: TextStyle(color: _rsTextSub)),
        ),
        FilledButton(
          onPressed: _handleSave,
          style: FilledButton.styleFrom(backgroundColor: _rsAccent),
          child: const Text('다음'),
        ),
      ],
    );
  }
}

class _FolderCreateDialogState extends State<_FolderCreateDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _descController;
  Color? _selectedColor;
  final List<Color?> _colors = [null, ...Colors.primaries];
  String _shape = 'rect';

  @override
  void initState() {
    super.initState();
    _nameController = ImeAwareTextEditingController();
    _descController = ImeAwareTextEditingController();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    super.dispose();
  }

  void _handleSave() {
    final name = _nameController.text.trim();
    final desc = _descController.text.trim();
    if (name.isEmpty) {
      showAppSnackBar(context, '폴더명을 입력하세요.');
      return;
    }
    Navigator.of(context).pop(
      _ResourceFolder(
        id: const Uuid().v4(),
        name: name,
        color: _selectedColor,
        description: desc,
        position: Offset.zero, // 임시, 호출측에서 배치 계산
        size: const Size(220, 120),
        shape: _shape,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: kDlgBg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Text('폴더 추가', style: TextStyle(color: Colors.white)),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _nameController,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(
                labelText: '폴더명',
                labelStyle: TextStyle(color: Colors.white70),
                enabledBorder: OutlineInputBorder(
                  borderSide: BorderSide(color: Colors.white24),
                ),
                focusedBorder: OutlineInputBorder(
                  borderSide: BorderSide(color: Color(0xFF1976D2)),
                ),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _descController,
              style: const TextStyle(color: Colors.white),
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: '설명',
                labelStyle: TextStyle(color: Colors.white70),
                enabledBorder: OutlineInputBorder(
                  borderSide: BorderSide(color: Colors.white24),
                ),
                focusedBorder: OutlineInputBorder(
                  borderSide: BorderSide(color: Color(0xFF1976D2)),
                ),
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 18),
            const Text('폴더 색상',
                style: TextStyle(color: Colors.white70, fontSize: 15)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _colors.map((color) {
                final isSelected = _selectedColor == color;
                return GestureDetector(
                  onTap: () => setState(() => _selectedColor = color),
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: color ?? Colors.transparent,
                      border: Border.all(
                        color: isSelected ? Colors.white : Colors.white24,
                        width: isSelected ? 2.2 : 1.2,
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: color == null
                        ? const Center(
                            child: Icon(Icons.close_rounded,
                                color: Colors.white54, size: 16))
                        : null,
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('취소', style: TextStyle(color: Colors.white70)),
        ),
        FilledButton(
          onPressed: _handleSave,
          style:
              FilledButton.styleFrom(backgroundColor: const Color(0xFF1976D2)),
          child: const Text('추가'),
        ),
      ],
    );
  }
}

class _DropdownMenuHoverItem extends StatefulWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _DropdownMenuHoverItem(
      {required this.label, required this.selected, required this.onTap});

  @override
  State<_DropdownMenuHoverItem> createState() => _DropdownMenuHoverItemState();
}

class _DropdownMenuHoverItemState extends State<_DropdownMenuHoverItem> {
  bool _hovered = false;
  @override
  Widget build(BuildContext context) {
    final highlight = _hovered || widget.selected;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 160,
          height: 40,
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
          decoration: BoxDecoration(
            color: highlight
                ? const Color(0xFF383838).withOpacity(0.7)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          alignment: Alignment.centerLeft,
          child: Text(
            widget.label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

class _DraggableFileCard extends StatefulWidget {
  final _ResourceFile file;
  final bool resizeMode;
  final Offset Function(Offset global) globalToCanvasLocal;
  final void Function(Offset newPosition) onMoved;
  final void Function(Offset newPosition)? onEndMoved;
  final void Function(Size newSize)? onResize;
  final VoidCallback? onResizeEnd;
  final VoidCallback? onAddChild;
  final String? currentGrade;
  final bool editMode;
  final void Function(String fileId)? onDeleteRequested;
  final void Function(_ResourceFile file)? onEditRequested;
  const _DraggableFileCard(
      {super.key,
      required this.file,
      required this.resizeMode,
      required this.globalToCanvasLocal,
      required this.onMoved,
      this.onEndMoved,
      this.onResize,
      this.onResizeEnd,
      this.onAddChild,
      this.currentGrade,
      required this.editMode,
      this.onDeleteRequested,
      this.onEditRequested});

  @override
  State<_DraggableFileCard> createState() => _DraggableFileCardState();
}

class _DraggableFileCardState extends State<_DraggableFileCard> {
  bool _dragging = false;
  bool _resizing = false;
  Offset? _tempPosition;
  Size? _tempSize;
  Offset? _dragAnchor;

  @override
  Widget build(BuildContext context) {
    // ignore: avoid_print
    print('[Canvas] _DraggableFileCard used for id=' +
        widget.file.id +
        ' resizeMode=' +
        widget.resizeMode.toString());
    final effectivePos = _tempPosition ?? widget.file.position;
    final effectiveSize = _tempSize ?? widget.file.size;
    return Positioned(
      left: effectivePos.dx,
      top: effectivePos.dy,
      child: GestureDetector(
        onDoubleTap: () async {
          final current = widget.currentGrade;
          if (current == null) return;
          final key = '${current}#body';
          final link = widget.file.linksByGrade[key]?.trim() ?? '';
          if (link.isEmpty) return;
          try {
            if (link.startsWith('http://') || link.startsWith('https://')) {
              final uri = Uri.parse(link);
              await launchUrl(uri, mode: LaunchMode.platformDefault);
            } else {
              await OpenFilex.open(link);
            }
          } catch (_) {}
        },
        onTap: widget.editMode
            ? () {
                // ignore: avoid_print
                print(
                    '[EDIT] File tap -> open edit dialog: id=${widget.file.id}');
                if (widget.onEditRequested != null)
                  widget.onEditRequested!(widget.file);
              }
            : () {
                if (widget.resizeMode) {
                  final state =
                      context.findAncestorStateOfType<_ResourcesCanvasState>();
                  state?._toggleSelectFile(widget.file.id);
                }
              },
        onPanStart: (details) {
          if (widget.editMode) return; // 편집 모드에서는 이동 금지
          // 리사이징 모드에서만 이동 허용
          if (!_resizing && widget.resizeMode) {
            // DEBUG
            // ignore: avoid_print
            print(
                '[FILE][onPanStart] resizeMode=${widget.resizeMode}, editMode=${widget.editMode}');
            setState(() {
              _dragging = true;
              _tempPosition = widget.file.position;
              // 캔버스 좌표 기준 앵커 계산 (마우스가 카드 내부 어디를 잡았는지)
              final canvasPos =
                  widget.globalToCanvasLocal(details.globalPosition);
              _dragAnchor = canvasPos - widget.file.position;
            });
            final state =
                context.findAncestorStateOfType<_ResourcesCanvasState>();
            state?.beginGroupDrag(
                anchorKey: 'file:${widget.file.id}',
                basePos: widget.file.position);
          }
        },
        onPanUpdate: (d) {
          if (widget.editMode) return;
          if (_dragging && !_resizing && widget.resizeMode) {
            // ignore: avoid_print
            print('[FILE][onPanUpdate] delta=${d.delta}');
            final canvasPos = widget.globalToCanvasLocal(d.globalPosition);
            final newPos = (_dragAnchor != null)
                ? (canvasPos - _dragAnchor!)
                : Offset(
                    effectivePos.dx + d.delta.dx, effectivePos.dy + d.delta.dy);
            // 그룹 드래그 중에는 내부 임시 위치를 사용하지 않고 상위에서 렌더링 위치를 제어
            final state =
                context.findAncestorStateOfType<_ResourcesCanvasState>();
            if (state != null && state._groupDragActive) {
              state.updateGroupDrag(newPos);
            } else {
              setState(() => _tempPosition = newPos);
              state?.updateGroupDrag(newPos);
            }
            // 실시간 반영: 상태만 업데이트(저장은 onEnd에서)
            if (widget.onMoved != null) widget.onMoved!(newPos);
          }
        },
        onPanEnd: (_) {
          if (widget.editMode) return;
          // ignore: avoid_print
          print('[FILE][onPanEnd] dragging=$_dragging');
          setState(() => _dragging = false);
          Offset endPos;
          final state =
              context.findAncestorStateOfType<_ResourcesCanvasState>();
          if (state != null && state._groupDragActive) {
            final anchorKey = 'file:${widget.file.id}';
            final startAnchor =
                state._groupStartPositions[anchorKey] ?? widget.file.position;
            endPos = startAnchor + state._groupDragDelta;
          } else {
            endPos = _tempPosition ?? widget.file.position;
          }
          if (widget.onEndMoved != null) widget.onEndMoved!(endPos);
          _tempPosition = null;
          _dragAnchor = null;
          state?.endGroupDrag();
        },
        behavior: HitTestBehavior.translucent,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 120),
          opacity: _dragging ? 0.9 : 1.0,
          child: Stack(
            children: [
              _FileCard(
                  file: widget.file
                      .copyWith(position: effectivePos, size: effectiveSize)),
              if (widget.editMode)
                Positioned(
                  right: 6,
                  top: 6,
                  child: InkWell(
                    onTap: () async {
                      if (widget.onDeleteRequested != null)
                        widget.onDeleteRequested!(widget.file.id);
                    },
                    borderRadius: BorderRadius.circular(12),
                    child: const Icon(Icons.close,
                        size: 18, color: Colors.white70),
                  ),
                ),
              if (widget.resizeMode && !widget.editMode)
                Positioned(
                  right: 8,
                  bottom: 8,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanStart: (_) {
                      setState(() {
                        _resizing = true;
                        _tempSize = widget.file.size;
                      });
                    },
                    onPanUpdate: (d) {
                      double newW =
                          (_tempSize ?? widget.file.size).width + d.delta.dx;
                      double newH =
                          (_tempSize ?? widget.file.size).height + d.delta.dy;
                      if (newW < 140) newW = 140;
                      if (newH < 48) newH = 48;
                      setState(() => _tempSize = Size(newW, newH));
                    },
                    onPanEnd: (_) {
                      setState(() => _resizing = false);
                      final finalSize = _tempSize ?? widget.file.size;
                      if (widget.onResize != null) widget.onResize!(finalSize);
                      if (widget.onResizeEnd != null) widget.onResizeEnd!();
                      _tempSize = null;
                    },
                    child: const Icon(Icons.open_in_full,
                        size: 16, color: Colors.white70),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FileCard extends StatelessWidget {
  final _ResourceFile file;
  const _FileCard({required this.file});

  @override
  Widget build(BuildContext context) {
    final primaryGrade = (context
            .findAncestorStateOfType<_DraggableFileCardState>()
            ?.widget
            .currentGrade) ??
        file.primaryGrade;
    final hasForCurrent = primaryGrade != null &&
        (file.linksByGrade['$primaryGrade#body']?.trim().isNotEmpty ?? false);
    final bg = hasForCurrent
        ? (file.color ?? const Color(0xFF2D2D2D))
        : const Color(0xFF2D2D2D).withOpacity(0.22);
    final primary = primaryGrade;
    // ignore: avoid_print
    print('[FileCard] build id=' + file.id + ' size=' + file.size.toString());
    return Container(
      width: file.size.width,
      height: file.size.height,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF1F1F1F), width: 1.2),
        boxShadow: hasForCurrent
            ? [
                BoxShadow(
                    color: Colors.black.withOpacity(0.1),
                    blurRadius: 8,
                    offset: const Offset(0, 4))
              ]
            : [],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (file.iconImagePath != null && file.iconImagePath!.isNotEmpty)
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(4),
                image: DecorationImage(
                    image: FileImage(File(file.iconImagePath!)),
                    fit: BoxFit.cover),
              ),
            )
          else
            Icon(file.icon ?? Icons.insert_drive_file,
                color: hasForCurrent ? Colors.white70 : Colors.white24,
                size: 22),
          const SizedBox(width: 4),
          Expanded(
            child: LatexTextRenderer(
              file.name,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  color: file.textColor ??
                      (hasForCurrent
                          ? Colors.white
                          : Colors.white38.withOpacity(0.6)),
                  fontSize: 17,
                  fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(width: 8),
          // 하단 액션: 정답/해설만 노출, 본문 버튼 제거
          _FileLinkButton(file: file, kind: 'ans'),
          const SizedBox(width: 6),
          _FileLinkButton(file: file, kind: 'sol'),
          const SizedBox(width: 6),
          _BookmarkButton(file: file),
          const SizedBox(width: 4),
          if (primary != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.2),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                primary,
                style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                    fontWeight: FontWeight.w700),
              ),
            ),
        ],
      ),
    );
  }
}

class _FileLinkButton extends StatelessWidget {
  final _ResourceFile file;
  final String kind; // 'body' | 'ans' | 'sol'
  const _FileLinkButton({required this.file, required this.kind});
  @override
  Widget build(BuildContext context) {
    final current = context
        .findAncestorStateOfType<_DraggableFileCardState>()
        ?.widget
        .currentGrade;
    final label = kind == 'ans' ? '정답' : '해설';
    final icon = kind == 'ans' ? Icons.check_circle : Icons.menu_book;
    final key = current != null ? '${current}#${kind}' : null;
    final link = key != null ? (file.linksByGrade[key]?.trim() ?? '') : '';
    final enabled = link.isNotEmpty;
    return Tooltip(
      message: label,
      child: InkWell(
        onTap: !enabled
            ? null
            : () async {
                if (_isStorageBackedTextbookLink(link) && current != null) {
                  await _openTextbookInAppViewer(
                    context,
                    fileId: file.id,
                    displayName: '${file.name} · $label',
                    gradeLabel: current,
                    kind: kind,
                  );
                  return;
                }
                if (link.startsWith('http://') || link.startsWith('https://')) {
                  final uri = Uri.parse(link);
                  await launchUrl(uri, mode: LaunchMode.platformDefault);
                } else {
                  await OpenFilex.open(link);
                }
              },
        borderRadius: BorderRadius.circular(6),
        child: Icon(icon,
            size: 16, color: enabled ? Colors.white70 : Colors.white30),
      ),
    );
  }
}

class _BookmarkButton extends StatefulWidget {
  final _ResourceFile file;
  const _BookmarkButton({required this.file});
  @override
  State<_BookmarkButton> createState() => _BookmarkButtonState();
}

class _BookmarkButtonState extends State<_BookmarkButton> {
  late Future<List<Map<String, dynamic>>> _future;
  final GlobalKey _btnKey = GlobalKey();
  @override
  void initState() {
    super.initState();
    _future = DataManager.instance.loadResourceFileBookmarks(widget.file.id);
  }

  void _openMenu() async {
    final renderBox = _btnKey.currentContext?.findRenderObject() as RenderBox?;
    final overlayObj = Overlay.of(context)?.context.findRenderObject();
    if (renderBox == null || overlayObj is! RenderBox) return;
    final overlay = overlayObj;
    final position = RelativeRect.fromRect(
      Rect.fromPoints(
        renderBox!.localToGlobal(Offset.zero, ancestor: overlay),
        renderBox.localToGlobal(renderBox.size.bottomRight(Offset.zero),
            ancestor: overlay),
      ),
      Offset.zero & overlay.size,
    );
    final bookmarks =
        await DataManager.instance.loadResourceFileBookmarks(widget.file.id);
    // Show menu with list + controls
    await showMenu<void>(
      context: context,
      position: position,
      items: <PopupMenuEntry<void>>[
        ...bookmarks.map<PopupMenuEntry<void>>((b) => PopupMenuItem<void>(
              enabled: true,
              onTap: () async {
                final path = (b['path'] as String?)?.trim() ?? '';
                if (path.isEmpty) return;
                try {
                  if (path.startsWith('http://') ||
                      path.startsWith('https://')) {
                    final uri = Uri.parse(path);
                    await launchUrl(uri, mode: LaunchMode.platformDefault);
                  } else {
                    await OpenFilex.open(path);
                  }
                } catch (_) {}
              },
              child: Row(
                children: [
                  const Icon(Icons.drag_indicator,
                      color: Colors.white60, size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text(b['name'] ?? '',
                            style: const TextStyle(color: Colors.white)),
                        if ((b['description'] as String?)?.isNotEmpty ?? false)
                          Text(b['description'],
                              style: const TextStyle(
                                  color: Colors.white54, fontSize: 11)),
                      ])),
                  PopupMenuButton<void>(
                    icon: const Icon(Icons.more_vert,
                        color: Colors.white70, size: 18),
                    itemBuilder: (ctx) => <PopupMenuEntry<void>>[
                      PopupMenuItem<void>(
                          onTap: () async {
                            await Future.delayed(
                                const Duration(milliseconds: 0));
                            final edited =
                                await showDialog<Map<String, dynamic>>(
                              context: context,
                              builder: (ctx) => _BookmarkEditDialog(initial: b),
                            );
                            if (edited != null) {
                              final list =
                                  List<Map<String, dynamic>>.from(bookmarks);
                              final idx = list.indexOf(b);
                              if (idx != -1) list[idx] = edited;
                              await DataManager.instance
                                  .saveResourceFileBookmarks(
                                      widget.file.id, list);
                              if (mounted)
                                setState(() => _future = DataManager.instance
                                    .loadResourceFileBookmarks(widget.file.id));
                            }
                          },
                          child: const Text('수정')),
                      PopupMenuItem<void>(
                          onTap: () async {
                            await Future.delayed(
                                const Duration(milliseconds: 0));
                            final list =
                                List<Map<String, dynamic>>.from(bookmarks)
                                  ..remove(b);
                            await DataManager.instance
                                .saveResourceFileBookmarks(
                                    widget.file.id, list);
                            if (mounted)
                              setState(() => _future = DataManager.instance
                                  .loadResourceFileBookmarks(widget.file.id));
                          },
                          child: const Text('삭제')),
                    ],
                  ),
                ],
              ),
            )),
        const PopupMenuDivider(),
        PopupMenuItem<void>(
          enabled: true,
          child: Row(children: const [
            Icon(Icons.settings, size: 16, color: Colors.white70),
            SizedBox(width: 8),
            Text('관리...', style: TextStyle(color: Colors.white))
          ]),
          onTap: () async {
            await Future.delayed(const Duration(milliseconds: 0));
            await showDialog(
              context: context,
              builder: (ctx) => _BookmarkManageDialog(fileId: widget.file.id),
            );
            if (mounted)
              setState(() => _future = DataManager.instance
                  .loadResourceFileBookmarks(widget.file.id));
          },
        ),
        const PopupMenuDivider(),
        PopupMenuItem<void>(
          enabled: true,
          child: Row(children: const [
            Icon(Icons.add, size: 16, color: Colors.white70),
            SizedBox(width: 8),
            Text('추가', style: TextStyle(color: Colors.white))
          ]),
          onTap: () async {
            await Future.delayed(const Duration(milliseconds: 0));
            final created = await showDialog<Map<String, dynamic>>(
              context: context,
              builder: (ctx) => _BookmarkCreateDialog(fileId: widget.file.id),
            );
            if (created != null) {
              final list = await DataManager.instance
                  .loadResourceFileBookmarks(widget.file.id);
              list.add(created);
              await DataManager.instance
                  .saveResourceFileBookmarks(widget.file.id, list);
              if (mounted)
                setState(() => _future = DataManager.instance
                    .loadResourceFileBookmarks(widget.file.id));
            }
          },
        ),
      ],
      color: const Color(0xFF2A2A2A),
      elevation: 0,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: Color(0xFF3A3A3A))),
    );
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      key: _btnKey,
      onPressed: _openMenu,
      icon: const Icon(Icons.bookmarks, size: 18, color: Colors.white70),
      tooltip: '북마크',
    );
  }
}

class _BookmarkCreateDialog extends StatefulWidget {
  final String fileId;
  const _BookmarkCreateDialog({required this.fileId});
  @override
  State<_BookmarkCreateDialog> createState() => _BookmarkCreateDialogState();
}

class _BookmarkCreateDialogState extends State<_BookmarkCreateDialog> {
  final TextEditingController _name = ImeAwareTextEditingController();
  final TextEditingController _desc = ImeAwareTextEditingController();
  final TextEditingController _path = ImeAwareTextEditingController();
  @override
  void dispose() {
    _name.dispose();
    _desc.dispose();
    _path.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: kDlgBg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Text('북마크 추가', style: TextStyle(color: Colors.white)),
      content: SizedBox(
        width: 520,
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                  controller: _name,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                      labelText: '이름',
                      labelStyle: TextStyle(color: Colors.white70),
                      enabledBorder: OutlineInputBorder(
                          borderSide: BorderSide(color: Colors.white24)),
                      focusedBorder: OutlineInputBorder(
                          borderSide: BorderSide(color: Color(0xFF1976D2))))),
              const SizedBox(height: 10),
              TextField(
                  controller: _desc,
                  style: const TextStyle(color: Colors.white),
                  maxLines: 2,
                  decoration: const InputDecoration(
                      labelText: '설명',
                      labelStyle: TextStyle(color: Colors.white70),
                      enabledBorder: OutlineInputBorder(
                          borderSide: BorderSide(color: Colors.white24)),
                      focusedBorder: OutlineInputBorder(
                          borderSide: BorderSide(color: Color(0xFF1976D2))),
                      alignLabelWithHint: true)),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _path,
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(
                      hintText: '파일 경로 또는 URL',
                      hintStyle: TextStyle(color: Colors.white38),
                      enabledBorder: OutlineInputBorder(
                          borderSide: BorderSide(color: Colors.white24)),
                      focusedBorder: OutlineInputBorder(
                          borderSide: BorderSide(color: Color(0xFF1976D2))),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                // 드래그앤드롭 수용
                DropTarget(
                  onDragDone: (detail) {
                    if (detail.files.isEmpty) return;
                    final xf = detail.files.first;
                    final path = xf.path;
                    if (path != null && path.isNotEmpty) {
                      setState(() => _path.text = path);
                    }
                  },
                  child: const SizedBox(width: 1, height: 1),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 36,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final typeGroup = XTypeGroup(label: 'files', extensions: [
                        'pdf',
                        'hwp',
                        'hwpx',
                        'xlsx',
                        'xls',
                        'doc',
                        'docx',
                        'ppt',
                        'pptx'
                      ]);
                      final file =
                          await openFile(acceptedTypeGroups: [typeGroup]);
                      if (file != null) setState(() => _path.text = file.path);
                    },
                    icon: const Icon(Icons.folder_open, size: 16),
                    label: const Text('찾기'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white60,
                      side: const BorderSide(color: Colors.white24),
                      shape: const StadiumBorder(),
                      backgroundColor: const Color(0xFF2A2A2A),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 36,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final result = await showDialog<String>(
                        context: context,
                        builder: (ctx) => PdfEditorDialog(
                          initialInputPath: _path.text.trim().isEmpty
                              ? null
                              : _path.text.trim(),
                          grade: '',
                          kindKey: 'body',
                        ),
                      );
                      if (result != null && result.isNotEmpty)
                        setState(() => _path.text = result);
                    },
                    icon: const Icon(Icons.edit, size: 16),
                    label: const Text('편집'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white60,
                      side: const BorderSide(color: Colors.white24),
                      shape: const StadiumBorder(),
                      backgroundColor: const Color(0xFF2A2A2A),
                    ),
                  ),
                ),
              ]),
            ]),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소', style: TextStyle(color: Colors.white70))),
        FilledButton(
            onPressed: () {
              final map = {
                'name': _name.text.trim(),
                'description': _desc.text.trim(),
                'path': _path.text.trim()
              };
              Navigator.pop(context, map);
            },
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF1976D2)),
            child: const Text('추가')),
      ],
    );
  }
}

class _BookmarkEditDialog extends StatefulWidget {
  final Map<String, dynamic> initial;
  const _BookmarkEditDialog({required this.initial});
  @override
  State<_BookmarkEditDialog> createState() => _BookmarkEditDialogState();
}

class _BookmarkEditDialogState extends State<_BookmarkEditDialog> {
  late final TextEditingController _name;
  late final TextEditingController _desc;
  late final TextEditingController _path;
  @override
  void initState() {
    super.initState();
    _name = ImeAwareTextEditingController(text: widget.initial['name'] ?? '');
    _desc = ImeAwareTextEditingController(
        text: widget.initial['description'] ?? '');
    _path = ImeAwareTextEditingController(text: widget.initial['path'] ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _desc.dispose();
    _path.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: kDlgBg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Text('북마크 수정', style: TextStyle(color: Colors.white)),
      content: SizedBox(
        width: 520,
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                  controller: _name,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                      labelText: '이름',
                      labelStyle: TextStyle(color: Colors.white70),
                      enabledBorder: OutlineInputBorder(
                          borderSide: BorderSide(color: Colors.white24)),
                      focusedBorder: OutlineInputBorder(
                          borderSide: BorderSide(color: Color(0xFF1976D2))))),
              const SizedBox(height: 10),
              TextField(
                  controller: _desc,
                  style: const TextStyle(color: Colors.white),
                  maxLines: 2,
                  decoration: const InputDecoration(
                      labelText: '설명',
                      labelStyle: TextStyle(color: Colors.white70),
                      enabledBorder: OutlineInputBorder(
                          borderSide: BorderSide(color: Colors.white24)),
                      focusedBorder: OutlineInputBorder(
                          borderSide: BorderSide(color: Color(0xFF1976D2))),
                      alignLabelWithHint: true)),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _path,
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(
                      hintText: '파일 경로 또는 URL',
                      hintStyle: TextStyle(color: Colors.white38),
                      enabledBorder: OutlineInputBorder(
                          borderSide: BorderSide(color: Colors.white24)),
                      focusedBorder: OutlineInputBorder(
                          borderSide: BorderSide(color: Color(0xFF1976D2))),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                DropTarget(
                  onDragDone: (detail) {
                    if (detail.files.isEmpty) return;
                    final xf = detail.files.first;
                    final path = xf.path;
                    if (path != null && path.isNotEmpty) {
                      setState(() => _path.text = path);
                    }
                  },
                  child: const SizedBox(width: 1, height: 1),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 36,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final typeGroup = XTypeGroup(label: 'files', extensions: [
                        'pdf',
                        'hwp',
                        'hwpx',
                        'xlsx',
                        'xls',
                        'doc',
                        'docx',
                        'ppt',
                        'pptx'
                      ]);
                      final file =
                          await openFile(acceptedTypeGroups: [typeGroup]);
                      if (file != null) setState(() => _path.text = file.path);
                    },
                    icon: const Icon(Icons.folder_open, size: 16),
                    label: const Text('찾기'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white60,
                      side: const BorderSide(color: Colors.white24),
                      shape: const StadiumBorder(),
                      backgroundColor: const Color(0xFF2A2A2A),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 36,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final result = await showDialog<String>(
                        context: context,
                        builder: (ctx) => PdfEditorDialog(
                          initialInputPath: _path.text.trim().isEmpty
                              ? null
                              : _path.text.trim(),
                          grade: '',
                          kindKey: 'body',
                        ),
                      );
                      if (result != null && result.isNotEmpty)
                        setState(() => _path.text = result);
                    },
                    icon: const Icon(Icons.edit, size: 16),
                    label: const Text('편집'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white60,
                      side: const BorderSide(color: Colors.white24),
                      shape: const StadiumBorder(),
                      backgroundColor: const Color(0xFF2A2A2A),
                    ),
                  ),
                ),
              ]),
            ]),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소', style: TextStyle(color: Colors.white70))),
        FilledButton(
            onPressed: () {
              final map = {
                'name': _name.text.trim(),
                'description': _desc.text.trim(),
                'path': _path.text.trim()
              };
              Navigator.pop(context, map);
            },
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF1976D2)),
            child: const Text('저장')),
      ],
    );
  }
}

class _BookmarkManageDialog extends StatefulWidget {
  final String fileId;
  const _BookmarkManageDialog({required this.fileId});
  @override
  State<_BookmarkManageDialog> createState() => _BookmarkManageDialogState();
}

class _BookmarkManageDialogState extends State<_BookmarkManageDialog> {
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list =
        await DataManager.instance.loadResourceFileBookmarks(widget.fileId);
    if (mounted)
      setState(() {
        _items = List<Map<String, dynamic>>.from(list);
        _loading = false;
      });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: kDlgBg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Text('북마크 관리', style: TextStyle(color: Colors.white)),
      content: SizedBox(
        width: 520,
        height: 420,
        child: _loading
            ? const Center(child: YggLoadingIndicator())
            : ReorderableListView(
                buildDefaultDragHandles: false,
                children: [
                  for (int i = 0; i < _items.length; i++)
                    ListTile(
                      key: ValueKey('bm_$i'),
                      leading: ReorderableDragStartListener(
                        index: i,
                        child: const Icon(Icons.drag_indicator,
                            color: Colors.white60),
                      ),
                      title: Text(_items[i]['name'] ?? '',
                          style: const TextStyle(color: Colors.white)),
                      subtitle:
                          (((_items[i]['description'] as String?)?.isNotEmpty ??
                                  false)
                              ? Text(_items[i]['description'],
                                  style: const TextStyle(color: Colors.white54))
                              : null),
                      trailing: IconButton(
                        icon: const Icon(Icons.edit, color: Colors.white70),
                        onPressed: () async {
                          final edited = await showDialog<Map<String, dynamic>>(
                            context: context,
                            builder: (ctx) =>
                                _BookmarkEditDialog(initial: _items[i]),
                          );
                          if (edited != null)
                            setState(() => _items[i] = edited);
                        },
                      ),
                    ),
                ],
                onReorder: (oldIndex, newIndex) {
                  setState(() {
                    if (newIndex > oldIndex) newIndex -= 1;
                    final item = _items.removeAt(oldIndex);
                    _items.insert(newIndex, item);
                  });
                },
              ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('닫기', style: TextStyle(color: Colors.white70))),
        FilledButton(
          onPressed: () async {
            await DataManager.instance
                .saveResourceFileBookmarks(widget.fileId, _items);
            if (context.mounted) Navigator.pop(context);
          },
          style:
              FilledButton.styleFrom(backgroundColor: const Color(0xFF1976D2)),
          child: const Text('저장'),
        ),
      ],
    );
  }
}

class _PdfEditorDialog extends StatefulWidget {
  final String? initialInputPath;
  final String grade;
  final String kindKey; // 'body' | 'ans' | 'sol'
  const _PdfEditorDialog(
      {this.initialInputPath, required this.grade, required this.kindKey});
  @override
  State<_PdfEditorDialog> createState() => _PdfEditorDialogState();
}

class _PdfEditorDialogState extends State<_PdfEditorDialog>
    with SingleTickerProviderStateMixin {
  final TextEditingController _inputPath = ImeAwareTextEditingController();
  final TextEditingController _ranges = ImeAwareTextEditingController();
  final TextEditingController _fileName = ImeAwareTextEditingController();
  String? _outputPath;
  bool _busy = false;
  final List<int> _selectedPages = [];
  final Map<int, List<Rect>> _regionsByPage = {};
  Rect? _dragRect;
  Offset? _dragStart;
  final GlobalKey _previewKey = GlobalKey();
  int _currentPreviewPage = 1;
  PdfDocument? _previewDoc;
  late TabController _tabController;
  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
    if (widget.initialInputPath != null &&
        widget.initialInputPath!.isNotEmpty) {
      _inputPath.text = widget.initialInputPath!;
      final base = p.basenameWithoutExtension(widget.initialInputPath!);
      final suffix = widget.kindKey == 'body'
          ? '본문'
          : widget.kindKey == 'ans'
              ? '정답'
              : '해설';
      _fileName.text = '${base}_${widget.grade}_$suffix.pdf';
    }
  }

  List<int> _parseRanges(String input, int maxPages) {
    final Set<int> pages = {};
    for (final part in input.split(',')) {
      final t = part.trim();
      if (t.isEmpty) continue;
      if (t.contains('-')) {
        final sp = t.split('-');
        if (sp.length != 2) continue;
        final a = int.tryParse(sp[0].trim());
        final b = int.tryParse(sp[1].trim());
        if (a == null || b == null) continue;
        final start = a < 1 ? 1 : a;
        final end = b > maxPages ? maxPages : b;
        for (int i = start; i <= end; i++) pages.add(i);
      } else {
        final v = int.tryParse(t);
        if (v != null && v >= 1 && v <= maxPages) pages.add(v);
      }
    }
    final list = pages.toList()..sort();
    return list;
  }

  @override
  void dispose() {
    _inputPath.dispose();
    _ranges.dispose();
    _fileName.dispose();
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isPreviewTab = _tabController.index == 1;
    final double dialogWidth = isPreviewTab ? 1520 : 760;
    final double dialogHeight = isPreviewTab ? 1248 : 624;
    return AlertDialog(
      backgroundColor: kDlgBg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Text('PDF 편집기',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
      content: SizedBox(
        width: dialogWidth,
        height: dialogHeight,
        child: DefaultTabController(
          length: 2,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Theme(
                data: Theme.of(context).copyWith(
                  tabBarTheme: const TabBarThemeData(
                    indicatorColor: Color(0xFF1976D2),
                    labelColor: Colors.white,
                    unselectedLabelColor: Colors.white54,
                  ),
                ),
                child: TabBar(controller: _tabController, tabs: const [
                  Tab(text: '범위 입력'),
                  Tab(text: '미리보기 선택'),
                ]),
              ),
              const SizedBox(height: 8),
              Expanded(
                child:
                    TabBarView(controller: _tabController, children: <Widget>[
                  // Tab 1: 텍스트 범위 입력
                  SingleChildScrollView(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('입력 PDF',
                              style: TextStyle(color: Colors.white70)),
                          const SizedBox(height: 6),
                          Row(children: [
                            Expanded(
                                child: TextField(
                                    controller: _inputPath,
                                    style: const TextStyle(color: Colors.white),
                                    decoration: const InputDecoration(
                                        enabledBorder: OutlineInputBorder(
                                            borderSide: BorderSide(
                                                color: Colors.white24)),
                                        focusedBorder: OutlineInputBorder(
                                            borderSide: BorderSide(
                                                color: Color(0xFF1976D2)))))),
                            const SizedBox(width: 8),
                            SizedBox(
                                height: 36,
                                width: 1.2 * 200,
                                child: OutlinedButton.icon(
                                    onPressed: () async {
                                      final typeGroup = XTypeGroup(
                                          label: 'pdf', extensions: ['pdf']);
                                      final f = await openFile(
                                          acceptedTypeGroups: [typeGroup]);
                                      if (f != null)
                                        setState(() {
                                          _inputPath.text = f.path;
                                          final base = p
                                              .basenameWithoutExtension(f.path);
                                          final suffix =
                                              widget.kindKey == 'body'
                                                  ? '본문'
                                                  : widget.kindKey == 'ans'
                                                      ? '정답'
                                                      : '해설';
                                          _fileName.text =
                                              '${base}_${widget.grade}_$suffix.pdf';
                                        });
                                    },
                                    icon:
                                        const Icon(Icons.folder_open, size: 16),
                                    label: const Text('찾기'),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: Colors.white70,
                                      side: const BorderSide(
                                          color: Colors.white24),
                                      shape: const StadiumBorder(),
                                      backgroundColor: const Color(0xFF2A2A2A),
                                    ))),
                          ]),
                          const SizedBox(height: 10),
                          // 드래그 박스: 여기에 PDF 파일을 드래그하여 선택
                          DropTarget(
                            onDragDone: (detail) {
                              if (detail.files.isEmpty) return;
                              final xf = detail.files.first;
                              final path = xf.path;
                              if (path != null &&
                                  path.toLowerCase().endsWith('.pdf')) {
                                setState(() {
                                  _inputPath.text = path;
                                  final base = p.basenameWithoutExtension(path);
                                  final suffix = widget.kindKey == 'body'
                                      ? '본문'
                                      : widget.kindKey == 'ans'
                                          ? '정답'
                                          : '해설';
                                  _fileName.text =
                                      '${base}_${widget.grade}_$suffix.pdf';
                                });
                              }
                            },
                            child: Container(
                              width: double.infinity,
                              height: 120,
                              alignment: Alignment.center,
                              margin: const EdgeInsets.only(top: 4),
                              decoration: BoxDecoration(
                                color: const Color(0xFF2A2A2A),
                                border: Border.all(
                                    color: Colors.white24,
                                    width: 1.2,
                                    style: BorderStyle.solid),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: const [
                                  Icon(Icons.picture_as_pdf,
                                      color: Colors.white60, size: 28),
                                  SizedBox(height: 8),
                                  Text('여기로 PDF를 드래그하여 선택',
                                      style: TextStyle(color: Colors.white60)),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          const Text('페이지 범위 (예: 1-3,5,7-9)',
                              style: TextStyle(color: Colors.white70)),
                          const SizedBox(height: 6),
                          TextField(
                              controller: _ranges,
                              style: const TextStyle(color: Colors.white),
                              decoration: const InputDecoration(
                                  hintText: '쉼표로 구분, 범위는 하이픈',
                                  hintStyle: TextStyle(color: Colors.white38),
                                  enabledBorder: OutlineInputBorder(
                                      borderSide:
                                          BorderSide(color: Colors.white24)),
                                  focusedBorder: OutlineInputBorder(
                                      borderSide: BorderSide(
                                          color: Color(0xFF1976D2))))),
                          const SizedBox(height: 12),
                          const Text('파일명',
                              style: TextStyle(color: Colors.white70)),
                          const SizedBox(height: 6),
                          TextField(
                              controller: _fileName,
                              style: const TextStyle(color: Colors.white),
                              decoration: const InputDecoration(
                                  hintText: '원본명_과정_종류.pdf',
                                  hintStyle: TextStyle(color: Colors.white38),
                                  enabledBorder: OutlineInputBorder(
                                      borderSide:
                                          BorderSide(color: Colors.white24)),
                                  focusedBorder: OutlineInputBorder(
                                      borderSide: BorderSide(
                                          color: Color(0xFF1976D2))))),
                        ]),
                  ),
                  // Tab 2: 미리보기 선택 (썸네일 + 본문 + 영역 드래그)
                  Column(
                    children: [
                      Expanded(
                        child: _inputPath.text.trim().isEmpty
                            ? const Center(
                                child: Text('PDF를 먼저 선택하세요',
                                    style: TextStyle(color: Colors.white54)))
                            : FutureBuilder<PdfDocument>(
                                future: PdfDocument.openFile(
                                    _inputPath.text.trim()),
                                builder: (context, snapshot) {
                                  if (snapshot.hasError) {
                                    return Center(
                                        child: Text('열기 오류: ${snapshot.error}',
                                            style: const TextStyle(
                                                color: Colors.redAccent)));
                                  }
                                  if (!snapshot.hasData) {
                                    return const Center(
                                        child: YggLoadingIndicator());
                                  }
                                  final doc = snapshot.data!;
                                  final pageCount = doc.pages.length;
                                  _previewDoc = doc;
                                  _currentPreviewPage = _currentPreviewPage
                                      .clamp(1, pageCount)
                                      .toInt();
                                  return Row(
                                    children: [
                                      SizedBox(
                                        width: 160,
                                        child: ListView.builder(
                                          itemCount: pageCount,
                                          itemBuilder: (c, i) {
                                            final pageNum = i + 1;
                                            final isCurrent =
                                                pageNum == _currentPreviewPage;
                                            final isSelected = _selectedPages
                                                .contains(pageNum);
                                            return Padding(
                                              padding:
                                                  const EdgeInsets.all(6.0),
                                              child: Stack(
                                                children: [
                                                  InkWell(
                                                    onTap: () => setState(() {
                                                      _currentPreviewPage =
                                                          pageNum;
                                                    }),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            6),
                                                    child: AspectRatio(
                                                      aspectRatio: 1 / 1.4,
                                                      child: AnimatedContainer(
                                                        duration:
                                                            const Duration(
                                                                milliseconds:
                                                                    140),
                                                        decoration:
                                                            BoxDecoration(
                                                          color: isCurrent
                                                              ? const Color(
                                                                      0xFF1976D2)
                                                                  .withOpacity(
                                                                      0.10)
                                                              : Colors
                                                                  .transparent,
                                                          border: Border.all(
                                                            color: isCurrent
                                                                ? const Color(
                                                                    0xFF1976D2)
                                                                : Colors
                                                                    .white24,
                                                            width: isCurrent
                                                                ? 2
                                                                : 1,
                                                          ),
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(6),
                                                          boxShadow: isCurrent
                                                              ? [
                                                                  BoxShadow(
                                                                    color: const Color(
                                                                            0xFF1976D2)
                                                                        .withOpacity(
                                                                            0.20),
                                                                    blurRadius:
                                                                        10,
                                                                    offset:
                                                                        const Offset(
                                                                            0,
                                                                            4),
                                                                  ),
                                                                ]
                                                              : null,
                                                        ),
                                                        child: ClipRRect(
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(5),
                                                          clipBehavior:
                                                              Clip.hardEdge,
                                                          child: PdfPageView(
                                                              document: doc,
                                                              pageNumber:
                                                                  pageNum),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                  Positioned(
                                                    right: 6,
                                                    top: 6,
                                                    child: Tooltip(
                                                      message: isSelected
                                                          ? '이미 선택됨'
                                                          : '페이지 추가',
                                                      child: InkWell(
                                                        onTap: isSelected
                                                            ? null
                                                            : () {
                                                                setState(() {
                                                                  _currentPreviewPage =
                                                                      pageNum;
                                                                  _selectedPages
                                                                      .add(
                                                                          pageNum);
                                                                });
                                                              },
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(999),
                                                        child: Container(
                                                          width: 26,
                                                          height: 26,
                                                          decoration:
                                                              BoxDecoration(
                                                            color: isSelected
                                                                ? Colors.black54
                                                                : const Color(
                                                                    0xFF1976D2),
                                                            shape:
                                                                BoxShape.circle,
                                                            border: Border.all(
                                                                color: Colors
                                                                    .white24),
                                                          ),
                                                          child: Icon(
                                                            isSelected
                                                                ? Icons.check
                                                                : Icons.add,
                                                            size: 16,
                                                            color: Colors.white,
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: LayoutBuilder(
                                          builder: (ctx, constraints) {
                                            final showPage =
                                                _currentPreviewPage;
                                            final regions =
                                                _regionsByPage[showPage] ?? [];
                                            return Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                          bottom: 6),
                                                  child: Row(
                                                    children: [
                                                      Container(
                                                        padding:
                                                            const EdgeInsets
                                                                .symmetric(
                                                                horizontal: 10,
                                                                vertical: 6),
                                                        decoration:
                                                            BoxDecoration(
                                                          color: const Color(
                                                              0xFF2A2A2A),
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(
                                                                      999),
                                                          border: Border.all(
                                                              color: Colors
                                                                  .white24),
                                                        ),
                                                        child: Text(
                                                            '$showPage / $pageCount',
                                                            style: const TextStyle(
                                                                color: Colors
                                                                    .white70,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w700)),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                Expanded(
                                                  child: Listener(
                                                    onPointerSignal: (signal) {
                                                      if (signal
                                                          is PointerScrollEvent) {
                                                        final dy = signal
                                                            .scrollDelta.dy;
                                                        if (dy != 0) {
                                                          setState(() {
                                                            _currentPreviewPage =
                                                                (_currentPreviewPage +
                                                                        (dy > 0
                                                                            ? 1
                                                                            : -1))
                                                                    .clamp(1,
                                                                        pageCount);
                                                          });
                                                        }
                                                      }
                                                    },
                                                    child: GestureDetector(
                                                      onPanStart: (d) {
                                                        setState(() {
                                                          _dragStart =
                                                              d.localPosition;
                                                          _dragRect =
                                                              Rect.fromLTWH(
                                                                  _dragStart!
                                                                      .dx,
                                                                  _dragStart!
                                                                      .dy,
                                                                  0,
                                                                  0);
                                                        });
                                                      },
                                                      onPanUpdate: (d) {
                                                        if (_dragStart == null)
                                                          return;
                                                        setState(() {
                                                          _dragRect =
                                                              Rect.fromPoints(
                                                                  _dragStart!,
                                                                  d.localPosition);
                                                        });
                                                      },
                                                      onPanEnd: (_) {
                                                        final Size size =
                                                            constraints.biggest;
                                                        if (_dragRect != null) {
                                                          final r = _dragRect!;
                                                          final norm =
                                                              Rect.fromLTWH(
                                                            (r.left /
                                                                    size.width)
                                                                .clamp(
                                                                    0.0, 1.0),
                                                            (r.top /
                                                                    size.height)
                                                                .clamp(
                                                                    0.0, 1.0),
                                                            (r.width /
                                                                    size.width)
                                                                .abs()
                                                                .clamp(
                                                                    0.0, 1.0),
                                                            (r.height /
                                                                    size.height)
                                                                .abs()
                                                                .clamp(
                                                                    0.0, 1.0),
                                                          );
                                                          setState(() {
                                                            final list = List<
                                                                    Rect>.from(
                                                                _regionsByPage[
                                                                        showPage] ??
                                                                    []);
                                                            list.add(norm);
                                                            _regionsByPage[
                                                                    showPage] =
                                                                list;
                                                            _dragRect = null;
                                                            _dragStart = null;
                                                          });
                                                        } else {
                                                          setState(() {
                                                            _dragRect = null;
                                                            _dragStart = null;
                                                          });
                                                        }
                                                      },
                                                      child: Stack(
                                                        key: _previewKey,
                                                        children: [
                                                          Container(
                                                            decoration: BoxDecoration(
                                                                border: Border.all(
                                                                    color: Colors
                                                                        .white24)),
                                                            child: PdfPageView(
                                                                key: ValueKey(
                                                                    'preview_' +
                                                                        showPage
                                                                            .toString()),
                                                                document: doc,
                                                                pageNumber:
                                                                    showPage),
                                                          ),
                                                          Positioned.fill(
                                                            child: Builder(
                                                              builder:
                                                                  (context) {
                                                                final Size
                                                                    size =
                                                                    constraints
                                                                        .biggest;
                                                                return Stack(
                                                                  children: [
                                                                    for (final nr
                                                                        in regions)
                                                                      Positioned(
                                                                        left: nr.left *
                                                                            size.width,
                                                                        top: nr.top *
                                                                            size.height,
                                                                        width: nr.width *
                                                                            size.width,
                                                                        height: nr.height *
                                                                            size.height,
                                                                        child:
                                                                            Container(
                                                                          decoration:
                                                                              BoxDecoration(
                                                                            color:
                                                                                Colors.blueAccent.withOpacity(0.15),
                                                                            border:
                                                                                Border.all(color: Colors.blueAccent),
                                                                          ),
                                                                        ),
                                                                      ),
                                                                    if (_dragRect !=
                                                                        null)
                                                                      Positioned(
                                                                        left: _dragRect!
                                                                            .left,
                                                                        top: _dragRect!
                                                                            .top,
                                                                        width: _dragRect!
                                                                            .width,
                                                                        height:
                                                                            _dragRect!.height,
                                                                        child:
                                                                            Container(
                                                                          decoration:
                                                                              BoxDecoration(
                                                                            color:
                                                                                Colors.orangeAccent.withOpacity(0.15),
                                                                            border:
                                                                                Border.all(color: Colors.orangeAccent),
                                                                          ),
                                                                        ),
                                                                      ),
                                                                  ],
                                                                );
                                                              },
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            );
                                          },
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      SizedBox(
                                        width: 160,
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            const Text('선택 페이지',
                                                style: TextStyle(
                                                    color: Colors.white70,
                                                    fontWeight:
                                                        FontWeight.w700)),
                                            const SizedBox(height: 10),
                                            Expanded(
                                              child: ReorderableListView(
                                                buildDefaultDragHandles: false,
                                                proxyDecorator:
                                                    (child, index, animation) {
                                                  return Material(
                                                    type: MaterialType
                                                        .transparency,
                                                    child: _SelectedPageThumb(
                                                      document: _previewDoc,
                                                      pageNumber:
                                                          _selectedPages[index],
                                                      height: 120,
                                                      outerRadius: 12,
                                                      innerRadius: 8,
                                                      showNumberBadge: true,
                                                    ),
                                                  );
                                                },
                                                children: [
                                                  for (int i = 0;
                                                      i < _selectedPages.length;
                                                      i++)
                                                    ReorderableDelayedDragStartListener(
                                                      key: ValueKey('sel_v_$i'),
                                                      index: i,
                                                      child: Container(
                                                        margin: const EdgeInsets
                                                            .only(bottom: 8),
                                                        padding:
                                                            const EdgeInsets
                                                                .all(8),
                                                        decoration: BoxDecoration(
                                                            color: const Color(
                                                                0xFF2A2A2A),
                                                            borderRadius:
                                                                BorderRadius
                                                                    .circular(
                                                                        12)),
                                                        child: Row(
                                                          children: [
                                                            Expanded(
                                                              child: SizedBox(
                                                                height: 120,
                                                                child:
                                                                    _SelectedPageThumb(
                                                                  document:
                                                                      _previewDoc,
                                                                  pageNumber:
                                                                      _selectedPages[
                                                                          i],
                                                                  height: 120,
                                                                  outerRadius:
                                                                      8,
                                                                  innerRadius:
                                                                      8,
                                                                  showNumberBadge:
                                                                      true,
                                                                  numberText:
                                                                      '${_selectedPages[i]}',
                                                                ),
                                                              ),
                                                            ),
                                                            const SizedBox(
                                                                width: 6),
                                                            InkWell(
                                                                onTap: () =>
                                                                    setState(
                                                                        () {
                                                                      _selectedPages
                                                                          .removeAt(
                                                                              i);
                                                                    }),
                                                                child: const Icon(
                                                                    Icons.close,
                                                                    size: 16,
                                                                    color: Colors
                                                                        .white54)),
                                                          ],
                                                        ),
                                                      ),
                                                    ),
                                                ],
                                                onReorder:
                                                    (oldIndex, newIndex) {
                                                  setState(() {
                                                    if (newIndex > oldIndex)
                                                      newIndex -= 1;
                                                    final v = _selectedPages
                                                        .removeAt(oldIndex);
                                                    _selectedPages.insert(
                                                        newIndex, v);
                                                  });
                                                },
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),
                      ),
                      const SizedBox(height: 8),
                      Row(children: [
                        Text('선택: ${_selectedPages.join(', ')}',
                            style: const TextStyle(color: Colors.white60)),
                        const SizedBox(width: 12),
                        if (_previewDoc != null)
                          Text(
                              '페이지: $_currentPreviewPage/${_previewDoc!.pages.length}',
                              style: const TextStyle(color: Colors.white54)),
                      ]),
                    ],
                  ),
                ]),
              ),
              if (_outputPath != null)
                Text('저장 경로: $_outputPath',
                    style: const TextStyle(color: Colors.white60)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: const Text('닫기', style: TextStyle(color: Colors.white70))),
        FilledButton(
            onPressed: _busy
                ? null
                : () async {
                    final inPath = _inputPath.text.trim();
                    final ranges = _ranges.text.trim();
                    var outName = _fileName.text.trim();
                    if (inPath.isEmpty) return;
                    if (ranges.isEmpty && _selectedPages.isEmpty) return;
                    if (outName.isEmpty) {
                      final base = p.basenameWithoutExtension(inPath);
                      final suffix = widget.kindKey == 'body'
                          ? '본문'
                          : widget.kindKey == 'ans'
                              ? '정답'
                              : '해설';
                      outName = '${base}_${widget.grade}_$suffix.pdf';
                    }
                    setState(() => _busy = true);
                    try {
                      // 1) 사용자 정의 경로 선택 (파일 저장 대화상자)
                      final saveLoc =
                          await getSaveLocation(suggestedName: outName);
                      if (saveLoc == null) {
                        if (mounted) setState(() => _busy = false);
                        return;
                      }
                      var outPath = saveLoc.path;
                      if (!outPath.toLowerCase().endsWith('.pdf')) {
                        outPath = outPath + '.pdf';
                      }
                      // 2) Syncfusion로 inPath에서 선택 페이지를 "선택 순서대로" 새 문서에 복사 저장 (벡터 보존)
                      final inputBytes = await File(inPath).readAsBytes();
                      final src = sf.PdfDocument(inputBytes: inputBytes);
                      final selected = _selectedPages.isNotEmpty
                          ? List<int>.from(_selectedPages)
                          : _parseRanges(ranges, src.pages.count);

                      final dst = sf.PdfDocument();
                      // 원본 기본 페이지 설정을 가능하면 유지
                      try {
                        dst.pageSettings.size = src.pageSettings.size;
                        dst.pageSettings.orientation =
                            src.pageSettings.orientation;
                        dst.pageSettings.margins.all = 0;
                      } catch (_) {}

                      for (final pageNum in selected) {
                        if (pageNum < 1 || pageNum > src.pages.count) continue;
                        final srcPage = src.pages[pageNum - 1];
                        // ✅ 페이지별 실제 크기를 유지 (원본과 동일한 페이지 크기/여백 방지)
                        try {
                          final sz = srcPage.size;
                          dst.pageSettings.size = sz;
                          dst.pageSettings.margins.all = 0;
                        } catch (_) {}
                        final tmpl = srcPage.createTemplate();
                        final newPage = dst.pages.add();
                        // 템플릿을 좌상단(0,0)에 그려 원본 페이지 내용을 복사
                        try {
                          newPage.graphics
                              .drawPdfTemplate(tmpl, const Offset(0, 0));
                        } catch (_) {
                          // draw 실패 시에도 페이지는 유지
                        }
                      }

                      final outBytes = await dst.save();
                      src.dispose();
                      dst.dispose();
                      await File(outPath).writeAsBytes(outBytes, flush: true);
                      setState(() => _outputPath = outPath);
                      if (context.mounted) {
                        showAppSnackBar(context, 'PDF 생성이 완료되었습니다.');
                        Navigator.pop(context, outPath);
                      }
                    } finally {
                      if (mounted) setState(() => _busy = false);
                    }
                  },
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF1976D2)),
            child: _busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: YggLoadingIndicator(size: 16, strokeWidth: 2))
                : const Text('생성')),
      ],
    );
  }
}

class _ShapeSelectButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _ShapeSelectButton(
      {required this.label, required this.selected, required this.onTap});
  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Ink(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF2A2A2A) : const Color(0xFF252525),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
              color: selected ? const Color(0xFF1976D2) : Colors.white24,
              width: selected ? 2 : 1),
        ),
        child: Text(label,
            style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
                fontSize: 13.5)),
      ),
    );
  }
}

class _SelectedPageThumb extends StatelessWidget {
  final PdfDocument? document;
  final int pageNumber;
  final double? width;
  final double? height;
  final double outerRadius;
  final double innerRadius;
  final bool showNumberBadge;
  final String? numberText;
  const _SelectedPageThumb(
      {super.key,
      required this.document,
      required this.pageNumber,
      this.width,
      this.height,
      this.outerRadius = 12,
      this.innerRadius = 8,
      this.showNumberBadge = false,
      this.numberText});
  @override
  Widget build(BuildContext context) {
    final pdf = document;
    final child = pdf == null
        ? const SizedBox()
        : ClipRRect(
            borderRadius: BorderRadius.circular(innerRadius),
            clipBehavior: Clip.hardEdge,
            child: Stack(
              children: [
                Positioned.fill(
                    child: PdfPageView(document: pdf, pageNumber: pageNumber)),
                if (showNumberBadge)
                  Positioned(
                    right: 6,
                    bottom: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.black87,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: Text(numberText ?? '$pageNumber',
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w600)),
                    ),
                  ),
              ],
            ),
          );
    final a4 = AspectRatio(aspectRatio: 1 / 1.4, child: child);
    final sized = width != null
        ? SizedBox(width: width, child: a4)
        : height != null
            ? SizedBox(height: height, child: a4)
            : a4;
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: const Color(0xFF2A2A2A),
        borderRadius: BorderRadius.circular(outerRadius),
        border: Border.all(color: Colors.white24),
      ),
      child: sized,
    );
  }
}
