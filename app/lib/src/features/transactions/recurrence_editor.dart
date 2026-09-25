import 'package:flutter/material.dart';

import '../../shared/ui/app_toast.dart';
import 'recurrence.dart';

/// 周期频次口径（与规则表 [Recurrence] 完全一致）：标签 / 默认日 / 提示 / 校验。
///
/// 「设置 → 周期管理」与「记一笔 → 设为周期记账」共用本处，避免平行实现，
/// 保证字段与校验口径一致。
class RecurrenceFreq {
  RecurrenceFreq._();

  /// 频次展示顺序（与设置页既有对话框一致）。
  static const List<String> order = ['daily', 'weekly', 'monthly', 'yearly'];

  static String label(String freq) => switch (freq) {
        'daily' => '每天',
        'weekly' => '每周',
        'monthly' => '每月',
        'yearly' => '每年',
        _ => freq,
      };

  static int defaultDay(String freq) => switch (freq) {
        'weekly' => 1,
        'monthly' => 1,
        'yearly' => 101,
        _ => 0,
      };

  static String dayHint(String freq) => switch (freq) {
        'weekly' => '星期几（1-7，周一=1）',
        'monthly' => '每月第几天（1-31）',
        'yearly' => '月日（如 815）',
        _ => '每天都生成一笔',
      };

  static const List<String> _weekdayLabels = [
    '',
    '周一',
    '周二',
    '周三',
    '周四',
    '周五',
    '周六',
    '周日',
  ];

  /// 单行摘要，如「每月第 5 天」「每周周三」「每年 8 月 15 日」。
  static String summary(String freq, int day) => switch (freq) {
        'daily' => '每天',
        'weekly' => '每周${day >= 1 && day <= 7 ? _weekdayLabels[day] : '周$day'}',
        'monthly' => '每月第 $day 天',
        'yearly' => '每年 ${day ~/ 100} 月 ${day % 100} 日',
        _ => label(freq),
      };

  /// 与 [Recurrence.fromJson] 内部校验保持一致（daily 固定 0）。
  static bool dayValid(String freq, int day) => switch (freq) {
        'daily' => true,
        'weekly' => day >= 1 && day <= 7,
        'monthly' => day >= 1 && day <= 31,
        'yearly' => day >= 101 && day <= 1231,
        _ => false,
      };
}

/// 周期编辑结果：仅规则字段（`sid`/`enabled` 由调用方按场景决定）。
class RecurrenceDraft {
  const RecurrenceDraft({
    required this.freq,
    required this.day,
    this.auto = true,
  });

  final String freq;
  final int day;
  final bool auto;
}

/// 周期规则编辑表单（频次 ChoiceChip + 日期 + 自动生成）。
///
/// 二十九期 F7：由 [showRecurrenceEditor] 的对话框内容抽出为可复用组件，
/// 使「设置 → 周期管理」（对话框）与「记一笔」（内嵌子卡片）**同一字段与校验**。
/// 通过 [GlobalKey] 读取 `state.draft` / `state.isValid`。
class RecurrenceEditorForm extends StatefulWidget {
  const RecurrenceEditorForm({
    super.key,
    this.freq = 'monthly',
    this.day = 0,
    this.auto = true,
    this.onChanged,
  });

  final String freq;
  final int day;
  final bool auto;

  /// 任一字段变化时回调（含尚未通过校验的中间态）。
  final ValueChanged<RecurrenceDraft>? onChanged;

  @override
  State<RecurrenceEditorForm> createState() => RecurrenceEditorFormState();
}

class RecurrenceEditorFormState extends State<RecurrenceEditorForm> {
  late String _freq;
  late bool _auto;
  late final TextEditingController _dayCtrl;

  @override
  void initState() {
    super.initState();
    _freq = widget.freq;
    _auto = widget.auto;
    _dayCtrl = TextEditingController(
      text: _freq == 'daily' ? '' : '${widget.day}',
    )..addListener(_emit);
  }

  @override
  void dispose() {
    _dayCtrl
      ..removeListener(_emit)
      ..dispose();
    super.dispose();
  }

  /// 当前草稿（day 解析失败为 -1，交由 [isValid] 判否）。
  RecurrenceDraft get draft => RecurrenceDraft(
        freq: _freq,
        day: _freq == 'daily' ? 0 : (int.tryParse(_dayCtrl.text.trim()) ?? -1),
        auto: _auto,
      );

  /// 字段校验是否通过（口径同 [RecurrenceFreq.dayValid]）。
  bool get isValid {
    final d = draft;
    return RecurrenceFreq.dayValid(d.freq, d.day);
  }

  void _emit() => widget.onChanged?.call(draft);

  void _selectFreq(String f) {
    setState(() {
      _freq = f;
      _dayCtrl.text = f == 'daily' ? '' : '${RecurrenceFreq.defaultDay(f)}';
    });
    _emit();
  }

  @override
  Widget build(BuildContext context) {
    final isDaily = _freq == 'daily';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final f in RecurrenceFreq.order)
              ChoiceChip(
                label: Text(RecurrenceFreq.label(f)),
                selected: _freq == f,
                onSelected: (_) => _selectFreq(f),
              ),
          ],
        ),
        if (!isDaily) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _dayCtrl,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: RecurrenceFreq.dayHint(_freq),
            ),
          ),
        ],
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('自动生成'),
          subtitle: const Text('每次进入 App 自动补齐到期记录'),
          value: _auto,
          onChanged: (v) {
            setState(() => _auto = v);
            _emit();
          },
        ),
      ],
    );
  }
}

/// 弹出周期规则编辑对话框（频次 ChoiceChip + 日期 + 自动生成）。
///
/// 返回 `null` = 取消；否则为校验通过后的字段。表单校验与设置页完全一致。
Future<RecurrenceDraft?> showRecurrenceEditor(
  BuildContext context, {
  required String title,
  required String freq,
  int day = 0,
  bool auto = true,
  String confirmLabel = '保存',
}) async {
  final formKey = GlobalKey<RecurrenceEditorFormState>();
  return showDialog<RecurrenceDraft>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: RecurrenceEditorForm(
        key: formKey,
        freq: freq,
        day: day,
        auto: auto,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            final state = formKey.currentState;
            if (state == null || !state.isValid) {
              showAppToast(ctx, '请输入有效的日期');
              return;
            }
            Navigator.of(ctx).pop(state.draft);
          },
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
}
