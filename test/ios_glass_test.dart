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

  for (final width in [320.0, 375.0, 402.0]) {
    testWidgets('Compact folder bar and edge paging at $width', (tester) async {
      int back = 0, more = 0, jump = 0, step = 0, body = 0;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: width,
            child: GlassPageOverlay(
              backLabel: 'Prev', nextLabel: 'Next',
              previous: null, next: () => step++,
              child: Column(children: [
                GlassHeader(top: 0,
                  leading: GlassControl(symbol: 'chevron.backward', label: 'Back',
                    onPressed: () => back++),
                  title: GlassPageTitle(title: const Text('All favorite comics in a long folder'),
                    counter: '1 / 31', jump: () => jump++),
                  actions: [
                    GlassControl(symbol: 'ellipsis', label: 'More', onPressed: () => more++),
                  ],
                ),
                Expanded(child: GestureDetector(
                  behavior: HitTestBehavior.opaque, onTap: () => body++,
                  child: const SizedBox.expand(key: Key('grid')),
                )),
              ]),
            ),
          ),
        ),
      ));
      expect(tester.getTopLeft(find.byKey(const Key('grid'))).dy, 52);
      expect(tester.getSize(find.byKey(const Key('grid'))).width, width);
      expect(tester.getCenter(find.text('1 / 31')).dy, closeTo(26, 1));
      for (final action in ['Back', 'More', 'Prev', 'Next']) {
        await tester.tap(find.byTooltip(action));
      }
      await tester.tap(find.text('1 / 31'));
      await tester.tapAt(Offset(width / 2, tester.getCenter(find.byTooltip('Next')).dy));
      expect([back, more, jump, step, body], [1, 1, 1, 1, 1]);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Edge controls yield the screen to the keyboard', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: MediaQuery(
      data: MediaQueryData(viewInsets: EdgeInsets.only(bottom: 250)),
      child: GlassPageOverlay(backLabel: 'Prev', nextLabel: 'Next',
        previous: null, next: null, child: Text('Comics')),
    )));
    expect(find.byType(GlassControl), findsNothing);
    expect(find.text('Comics'), findsOneWidget);
  });
}
