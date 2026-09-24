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
  var selectedFreq = freq;
  var selectedDay = day;
  var selectedAuto = auto;
  final dayCtrl = TextEditingController(
    text: selectedFreq == 'daily' ? '' : '$selectedDay',
  );
  final result = await showDialog<RecurrenceDraft>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) {
        final isDaily = selectedFreq == 'daily';
        return AlertDialog(
          title: Text(title),
          content: Column(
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
                      selected: selectedFreq == f,
                      onSelected: (_) => setLocal(() {
                        selectedFreq = f;
                        selectedDay = RecurrenceFreq.defaultDay(f);
                        dayCtrl.text = f == 'daily' ? '' : '$selectedDay';
                      }),
                    ),
                ],
              ),
              if (!isDaily) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: dayCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: RecurrenceFreq.dayHint(selectedFreq),
                  ),
                ),
              ],
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('自动生成'),
                subtitle: const Text('每次进入 App 自动补齐到期记录'),
                value: selectedAuto,
                onChanged: (v) => setLocal(() => selectedAuto = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                final newDay =
                    isDaily ? 0 : int.tryParse(dayCtrl.text) ?? -1;
                if (!RecurrenceFreq.dayValid(selectedFreq, newDay)) {
                  showAppToast(ctx, '请输入有效的日期');
                  return;
                }
                Navigator.of(ctx).pop(RecurrenceDraft(
                  freq: selectedFreq,
                  day: newDay,
                  auto: selectedAuto,
                ));
              },
              child: Text(confirmLabel),
            ),
          ],
        );
      },
    ),
  );
  dayCtrl.dispose();
  return result;
}
