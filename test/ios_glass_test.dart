import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/appdata.dart';

void main() {
  for (final width in [375.0, 393.0, 402.0]) {
    testWidgets('Floating tabs leave full-width brief grid and last title accessible at $width', (tester) async {
      appdata.settings['comicDisplayMode'] = 'brief';
      appdata.settings['comicTileScale'] = 1.0;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 710);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(size: Size(width, 710),
            padding: const EdgeInsets.only(bottom: 34),
            viewPadding: const EdgeInsets.only(bottom: 34)),
          child: GlassViewport(
            tabs: const ColoredBox(key: Key('tabs'), color: Colors.blue),
            child: SmoothCustomScrollView(
              controller: controller,
              slivers: [
                SliverGrid(
                  gridDelegate: SliverGridDelegateWithComics(),
                  delegate: SliverChildBuilderDelegate((context, index) =>
                    ColoredBox(key: ValueKey(index), color: Colors.white), childCount: 30),
                ),
              ],
            ),
          ),
        ),
      ));
      final columns = width == 375 ? 2 : 3;
      expect(tester.getSize(find.byKey(const ValueKey(0))).width, closeTo(width / columns, 0.01));
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(find.byKey(const ValueKey(29))).dy,
          lessThan(tester.getTopLeft(find.byKey(const Key('tabs'))).dy));
    });
  }

  testWidgets('Keyboard hides the tab hit region', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(viewInsets: EdgeInsets.only(bottom: 300)),
        child: GlassViewport(tabs: Text('Tabs'), child: Text('Search')),
      ),
    ));
    expect(find.text('Tabs'), findsNothing);
    expect(find.text('Search'), findsOneWidget);
  });
}
