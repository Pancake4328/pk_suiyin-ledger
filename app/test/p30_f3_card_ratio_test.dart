import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/features/accounts/account_balance_card.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_controller.dart';
import 'package:suiyin_ledger/src/features/accounts/card_face_crop_screen.dart';

/// 三十期 F3：卡面比例单点真源（裁剪 = 展示 = 同一常量）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  AccountBrief brief({Uint8List? face}) => AccountBrief(
        id: 1,
        journalId: 1,
        name: '招商银行储蓄卡',
        type: 'savings',
        initialBalance: 32800,
        balance: 32800,
        icon: '💳',
        color: null,
        active: true,
        note: null,
        cardFace: face,
      );

  group('F3-1 比例单点真源', () {
    test('统一常量 cardFaceAspectRatio == 1.6', () {
      expect(cardFaceAspectRatio, 1.6);
    });

    test('裁剪页默认比例与输出高度均指向该常量', () {
      final screen = CardFaceCropScreen(sourceBytes: Uint8List.fromList(const []));
      expect(screen.aspectRatio, cardFaceAspectRatio);
      expect(screen.outputHeight, cardFaceOutputHeight);
    });

    test('裁剪输出宽度 = 高度 × 统一比例（680 × 1.6 = 1088）', () {
      expect(cardFaceOutputHeight, 680);
      expect((cardFaceOutputHeight * cardFaceAspectRatio).round(), 1088);
    });

    testWidgets('详情页卡面 AspectRatio 与裁剪默认比例相等（同源）', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 320,
                child: AccountBalanceCard(
                  account: brief(face: Uint8List.fromList(const [1, 2, 3])),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final ratio = tester
          .widget<AspectRatio>(find.descendant(
            of: find.byType(AccountBalanceCard),
            matching: find.byType(AspectRatio),
          ))
          .aspectRatio;
      expect(ratio, cardFaceAspectRatio,
          reason: '展示比例必须与裁剪取景框/输出比例同一常量');
    });
  });
}
