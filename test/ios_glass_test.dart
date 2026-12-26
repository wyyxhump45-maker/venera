import 'dart:async';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/utils/translations.dart';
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
    testWidgets('Compact folder bar and inline paging at $width', (tester) async {
      int back = 0, more = 0, jump = 0, step = 0, body = 0;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: width,
            child: Column(children: [
                GlassHeader(top: 0,
                  leading: GlassControl(symbol: 'chevron.backward', label: 'Back',
                    onPressed: () => back++),
                  title: GlassPageTitle(title: const Text('All favorite comics in a long folder'),
                    counter: '1 / 31', jump: () => jump++, previous: null, next: () => step++),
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
      ));
      expect(tester.getTopLeft(find.byKey(const Key('grid'))).dy, 52);
      expect(tester.getSize(find.byKey(const Key('grid'))).width, width);
      expect(tester.getCenter(find.text('1 / 31')).dy, closeTo(26, 1));
      for (final action in ['Back', 'More', 'Previous page', 'Next page']) {
        await tester.tap(find.byTooltip(action));
      }
      await tester.tap(find.text('1 / 31'));
      await tester.tapAt(tester.getCenter(find.byKey(const Key('grid'))));
      expect([back, more, jump, step, body], [1, 1, 1, 1, 1]);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Small title area still permits numeric jump', (tester) async {
    var calls = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(width: 86,
      child: GlassPageTitle(title: const Text('Rankings'), counter: '50 / 1000',
        jump: () => calls++, previous: null, next: null)))));
    await tester.tap(find.text('50 / 1000'));
    expect(calls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Page load survives rebuilds, error recovery and refresh without duplicate requests',
      (tester) async {
    appdata.settings['language'] = 'system';
    appdata.settings['comicListDisplayMode'] = 'paging';
    appdata.settings['comicDisplayMode'] = 'brief';
    appdata.settings['comicTileScale'] = 1.0;
    AppTranslation.translations = {};
    final calls = <int>[];
    final pending = Completer<Res<List<Comic>>>();
    final key = GlobalKey<ComicListState>();
    Widget screen() => MaterialApp(home: Scaffold(body: ComicList(
      key: key,
      loadPage: (page) async {
        calls.add(page);
        if (calls.length == 1) return pending.future;
        return const Res<List<Comic>>([]);
      },
    )));
    await tester.pumpWidget(screen());
    await tester.pumpWidget(screen());
    expect(calls, [1]);
    pending.complete(const Res.error("SyntaxError: unexpected token: '<'"));
    await tester.pumpAndSettle();
    expect(find.byType(NetworkError), findsOneWidget);
    expect(calls, [1]);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(calls, [1, 1]);
    expect(key.currentState!.state['maxPage'], 1);
    expect(find.byType(NetworkError), findsNothing);
    // An empty sliver has no painted extent, so it may be offstage.
    expect(find.byType(SliverGridComics, skipOffstage: false), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pumpWidget(screen());
    expect(calls, [1, 1]);
    key.currentState!.refresh();
    await tester.pumpAndSettle();
    expect(calls, [1, 1, 1]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Leaving a category discards its late page result', (tester) async {
    appdata.settings['comicListDisplayMode'] = 'paging';
    final pending = Completer<Res<List<Comic>>>();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ComicList(
      loadPage: (page) => pending.future,
    ))));
    await tester.pumpWidget(const SizedBox());
    pending.complete(const Res<List<Comic>>([]));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Tabs recover after a downward scroll without changing layout',
      (tester) async {
    await tester.pumpWidget(MaterialApp(home: GlassViewport(
      tabs: const ColoredBox(key: Key('bar'), color: Colors.blue),
      child: ListView.builder(itemExtent: 70, itemCount: 80,
        itemBuilder: (_, i) => Text('row $i')),
    )));
    final top = tester.getTopLeft(find.byKey(const Key('bar'))).dy;
    final gesture = await tester.startGesture(const Offset(300, 420));
    await gesture.moveBy(const Offset(0, -30));
    await tester.pump();
    await gesture.moveBy(const Offset(0, -160));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.getTopLeft(find.byKey(const Key('bar'))).dy, greaterThan(top));
    await gesture.up();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(const Key('bar'))).dy, top);
    expect(tester.takeException(), isNull);
  });
}
