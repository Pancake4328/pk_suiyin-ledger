import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/app_theme.dart';
import 'theme_providers.dart';

/// 主题配色（十一期 R5）：内置 8 套 seed 色，选择即时生效并持久化（仅浅色主题）。
class ThemePage extends ConsumerWidget {
  const ThemePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(themeSeedProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('主题配色')),
      body: ListView(
        padding: const EdgeInsets.symmetric(
          horizontal: AppTokens.gapPage,
          vertical: 16,
        ),
        children: [
          const Text(
            '选择应用主题色（即时生效，重启后保留）',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 18,
            runSpacing: 18,
            children: [
              for (final preset in kThemePresets)
                InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () =>
                      ref.read(themeSeedProvider.notifier).select(preset.key),
                  child: Column(
                    children: [
                      Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          color: preset.color,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: current == preset.key
                                ? Colors.black87
                                : Colors.transparent,
                            width: 3,
                          ),
                        ),
                        child: current == preset.key
                            ? const Icon(Icons.check, color: Colors.white)
                            : null,
                      ),
                      const SizedBox(height: 6),
                      Text(preset.name),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 24),
          const Text(
            '说明：本期仅提供浅色主题与配色切换，不含深色模式。',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
      ),
    );
  }
}
