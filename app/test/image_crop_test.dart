import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartisan_notes_neo/features/editor/image_crop_page.dart';

void main() {
  testWidgets('只旋转保留所有像素，设置裁剪比例后再旋转保留裁剪区域', (tester) async {
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: key, home: const SizedBox()));
    Future<void> waitFor(bool Function() ready) async {
      for (var i = 0; !ready() && i < 100; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(ready(), isTrue);
      await tester.pumpAndSettle();
    }

    for (final square in [false, true]) {
      Uint8List? result;
      key.currentState!
          .push<Uint8List>(
            MaterialPageRoute(
              builder: (_) => const SmartisanImageCropPage(
                imagePath: 'assets/ios_editor/detail_button_all.png',
                isDark: false,
              ),
            ),
          )
          .then((bytes) => result = bytes);
      await tester.pump();
      await waitFor(() => find.byType(RawImage).evaluate().isNotEmpty);
      final original = tester.widget<RawImage>(find.byType(RawImage)).image!;
      final width = original.width;
      final height = original.height;
      if (square) {
        await tester.tap(find.text('1:1'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('旋转 90°'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('完成'));
      await waitFor(() => result != null);
      final header = ByteData.sublistView(result!);
      expect(header.getUint32(16), height);
      expect(header.getUint32(20), square ? height : width);
    }
  });
}
