import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/res.dart';

Comic item(String id) => Comic('Test', '', id, null, null, '', 'jm', null, null);

class TestSource implements ComicSource {
  TestSource(String account, this.favoriteData, {this.loadComicInfo})
      : data = {'account': [account, 'test-only']};
  @override
  final String key = 'jm';
  @override
  Map<String, dynamic> data;
  @override
  final FavoriteData favoriteData;
  @override
  final LoadComicFunc? loadComicInfo;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

FavoriteData fakePages(
    Future<Res<List<Comic>>> Function(int, [String?]) fetch) => FavoriteData(
      key: 'jm', title: 'Test', multiFolder: true,
      loadComic: fetch, loadNext: null, loadComicForIndex: fetch,
    );

void main() {
  final index = NetworkFavoriteIndex();
  final manager = ComicSourceManager();
  setUp(() {
    appdata.settings['showFavoriteStatusOnTile'] = true;
    manager.remove('jm');
    index.reset();
  });
  tearDown(() => manager.remove('jm'));

  testWidgets('one paginated scan shared by all thumbnails', (tester) async {
    final pages = <int>[];
    final folders = <String?>[];
    final source = TestSource('account-a', fakePages((int page, [String? folder]) async {
      pages.add(page);
      folders.add(folder);
      return Res<List<Comic>>([item('$page')], subData: 2);
    }));
    manager.add(source);
    for (var i = 0; i < 30; i++) {
      index.ensureLoaded();
    }
    await tester.pump();
    expect(pages, [1]);
    expect(folders, ['0']);
    expect(index.isFavorite('jm1'), isTrue);
    expect(index.isFavorite('2'), isFalse);
    await tester.pump(const Duration(seconds: 2));
    expect(pages, [1, 2]);
    expect(folders, ['0', '0']);
    expect(index.isFavorite('2'), isTrue);
    expect(index.isFavorite('3'), isFalse);
  });

  testWidgets('errors stop pagination without retrying immediately', (tester) async {
    var calls = 0;
    manager.add(TestSource('account-a', fakePages((page, [folder]) async {
      calls++;
      return const Res<List<Comic>>.error('test failure');
    })));
    index.ensureLoaded();
    await tester.pump();
    index.ensureLoaded();
    await tester.pump();
    expect(calls, 1);
    expect(index.isFavorite('1'), isFalse);
  });

  testWidgets('old account response cannot mark a new account', (tester) async {
    final pending = Completer<Res<List<Comic>>>();
    manager.add(TestSource('account-a', fakePages((page, [folder]) => pending.future)));
    index.ensureLoaded();
    await tester.pump();
    manager.remove('jm');
    manager.add(TestSource('account-b', fakePages((page, [folder]) async =>
        Res([item('22')], subData: 1))));
    pending.complete(Res([item('11')], subData: 1));
    await tester.pump();
    expect(index.isFavorite('11'), isFalse);
    index.ensureLoaded();
    await tester.pump();
    expect(index.isFavorite('11'), isFalse);
    expect(index.isFavorite('22'), isTrue);
  });

  testWidgets('mutation badge follows server readback', (tester) async {
    bool favorited = false;
    final source = TestSource('account-a', fakePages((page, [folder]) async =>
        Res([item('1')], subData: 1)), loadComicInfo: (id) async {
      return Res(ComicDetails.fromJson({
        'title': 'Test', 'cover': '', 'tags': <String, dynamic>{},
        'sourceKey': 'jm', 'comicId': id, 'isFavorite': favorited,
      }));
    });
    manager.add(source);
    index.ensureLoaded();
    await tester.pump();
    expect(index.isFavorite('1'), isTrue);
    index.verifyMutation(source, '1');
    await tester.pump();
    expect(index.isFavorite('1'), isFalse);
    favorited = true;
    index.verifyMutation(source, '1');
    await tester.pump();
    expect(index.isFavorite('1'), isTrue);
  });
}
