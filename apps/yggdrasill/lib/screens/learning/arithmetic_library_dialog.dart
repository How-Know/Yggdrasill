import 'package:flutter/material.dart';
import 'package:ygg_arithmetic/ygg_arithmetic.dart';

import '../../services/learning_problem_bank_service.dart';
import '../../widgets/dialog_tokens.dart';
import '../../widgets/utility_glass_dialog_shell.dart';
import 'addition_problem_bank.dart';
import 'addition_training_panel.dart';

class ArithmeticLibraryDialog extends StatefulWidget {
  const ArithmeticLibraryDialog({super.key});

  @override
  State<ArithmeticLibraryDialog> createState() =>
      _ArithmeticLibraryDialogState();
}

class _ArithmeticLibraryDialogState extends State<ArithmeticLibraryDialog> {
  final _panel = GlobalKey<AdditionTrainingPanelState>();
  bool _saving = false;
  String? _error;

  Future<void> _save() async {
    if (_saving) return;
    final panel = _panel.currentState!;
    final payload = panel.takeApplyPayload();
    if (payload == null) {
      setState(() => _error = panel.blockReason);
      return;
    }
    final settings = AdditionAssessmentSettings.tryRead(payload.content)!;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await saveDialogPayloadAsLibrary({
        'flowName': '연산',
        'title': payload.title,
        'type': '앱',
        'body': settings.operationLabel,
        'content': payload.content,
        if (payload.count > 0) 'count': payload.count,
        if (settings.byTime)
          'timeLimitMinutes': (settings.timeLimitSec / 60).ceil(),
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '목록에 저장하지 못했습니다. 다시 시도해 주세요. ($error)';
        });
      }
      return;
    }
    LearningProblemBankService.generatedAssignmentChanged.add(null);
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    void close() {
      if (!_saving) Navigator.of(context).pop();
    }

    return PopScope(
      canPop: !_saving,
      child: Dialog(
        elevation: 0,
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(24),
        child: UtilityGlassDialogShell(
          title: '연산 과제 만들기',
          icon: Icons.calculate_outlined,
          preferredWidth: 600,
          onClose: close,
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                  child: IgnorePointer(
                    ignoring: _saving,
                    child: AdditionTrainingPanel(
                        key: _panel, embedded: true, startAutomatic: true, onClose: close),
                  ),
                ),
              ),
              const Divider(
                  height: 1, color: UtilityGlassDialogTokens.dividerColor),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                        child: Text(_error ?? '',
                            style: const TextStyle(color: kDlgTextSub))),
                    FilledButton(
                      onPressed: _saving ? null : _save,
                      style: FilledButton.styleFrom(
                          backgroundColor: kDlgAccent,
                          foregroundColor: Colors.white),
                      child: Text(_saving ? '저장 중…' : '목록에 저장'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
