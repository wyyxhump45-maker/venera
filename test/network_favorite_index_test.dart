import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:venera/foundation/app.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/res.dart';

Comic item(String id) => Comic('Test', '', id, null, null, '', 'jm', null, null);

class TestSource implements ComicSource {
  TestSource(String account, this.favoriteData, {this.loadComicInfo, this.key = 'jm'})
      : data = {'account': [account, 'test-only']};
  @override
  final String key;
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
  late Directory scratch;
  setUp(() {
    scratch = Directory.systemTemp.createTempSync('jm-index-test-');
    App.dataPath = scratch.path;
    appdata.settings['showFavoriteStatusOnTile'] = true;
    manager.remove('jm');
    index.reset();
  });
  tearDown(() {
    scratch.deleteSync(recursive: true);
    for (final key in ['jm', 'source-a', 'source-b', 'source-c']) {
      manager.remove(key);
    }
  });

  File legacy(String name) {
    final key = base64Url.encode(utf8.encode('user:$name'));
    return File('${scratch.path}/jm-favorite-index-$key.json');
  }

  testWidgets('JM upgrades only the current iOS account and prefers the new file', (tester) async {
    var calls = 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    String cache(String id) => jsonEncode({'ids': [id], 'lastSuccess': now});
    legacy('beta').writeAsStringSync(cache('31'));
    legacy('alpha').writeAsStringSync(cache('42'));
    manager.add(TestSource('alpha', fakePages((page, [folder]) async {
      calls++;
      return const Res<List<Comic>>.error('offline');
    })));
    index.ensureLoaded();
    await tester.pump();
    expect(index.isFavorite('jm42'), isTrue);
    expect(index.isFavorite('31'), isFalse);
    final migrated = scratch.listSync().whereType<File>().singleWhere(
      (file) => file.path != legacy('alpha').path && file.path != legacy('beta').path);
    expect(jsonDecode(migrated.readAsStringSync())['lastSuccess'], now);
    legacy('alpha').writeAsStringSync(cache('55'));
    index.reset();
    index.ensureLoaded();
    await tester.pump();
    expect(index.isFavorite('42'), isTrue);
    expect(index.isFavorite('55'), isFalse);
    expect(calls, 0);
  });

  testWidgets('JM ignores malformed iOS cache without partially importing it', (tester) async {
    legacy('alpha').writeAsStringSync('{"ids":["42",null],"lastSuccess":0}');
    manager.add(TestSource('alpha', fakePages((page, [folder]) async =>
        Res<List<Comic>>([item('81')], subData: 1))));
    index.ensureLoaded();
    await tester.pump();
    expect(index.isFavorite('42'), isFalse);
    expect(index.isFavorite('81'), isTrue);
  });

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

  testWidgets('identical IDs in two sources do not share a badge', (tester) async {
    FavoriteData sourcePages(String key, String id) => FavoriteData(
      key: key, title: key, multiFolder: false,
      loadComic: null, loadNext: null,
      loadComicForIndex: (page, [folder]) async =>
          Res<List<Comic>>([Comic('Test', '', id, null, null, '', key, null, null)], subData: 1),
    );
    manager.add(TestSource('same-user', sourcePages('source-a', '99'), key: 'source-a'));
    manager.add(TestSource('same-user', sourcePages('source-b', '88'), key: 'source-b'));
    final a = NetworkFavoriteIndex('source-a');
    final b = NetworkFavoriteIndex('source-b');
    a.ensureLoaded();
    b.ensureLoaded();
    await tester.pump();
    expect(a.isFavorite('99'), isTrue);
    expect(b.isFavorite('99'), isFalse);
    expect(b.isFavorite('88'), isTrue);
    manager.remove('source-a');
    expect(a.isFavorite('99'), isFalse);
    expect(b.isFavorite('88'), isTrue);
  });

  testWidgets('cursor source with cookie login', (tester) async {
    final seen = <String?>[];
    final source = TestSource('unused', FavoriteData(
      key: 'source-c', title: 'Test', multiFolder: false,
      loadComic: null, loadNext: null,
      loadNextForIndex: (String? next, [String? folder]) async {
        seen.add(next);
        return Res<List<Comic>>([item(next == null ? '11' : '22')],
          subData: next == null ? 'page2' : null);
      },
    ), key: 'source-c');
    source.data['account'] = 'ok';
    manager.add(source);
    final c = NetworkFavoriteIndex('source-c');
    c.ensureLoaded();
    await tester.pump();
    expect(seen, [null]);
    expect(c.isFavorite('11'), isTrue);
    await tester.pump(const Duration(seconds: 2));
    expect(seen, [null, 'page2']);
    expect(c.isFavorite('22'), isTrue);
    c.reset();
    expect(c.isFavorite('11'), isFalse);
  });

  testWidgets('multiple folders are indexed without hardcoded JM folder ID', (tester) async {
    final seen = <String?>[];
    manager.add(TestSource('account', FavoriteData(
      key: 'source-a', title: 'Test', multiFolder: true,
      loadComic: null, loadNext: null,
      loadFoldersForIndex: ([id]) async => const Res<Map<String, String>>({'a':'A','b':'B'}),
      loadComicForIndex: (int page, [String? folder]) async {
        seen.add(folder);
        return Res<List<Comic>>([item(folder == 'a' ? '1' : '2')], subData: 1);
      },
    ), key: 'source-a'));
    final a = NetworkFavoriteIndex('source-a');
    a.ensureLoaded();
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(seen, ['a']);
    await tester.pump(const Duration(seconds: 2));
    expect(seen, ['a', 'b']);
    expect(a.isFavorite('1'), isTrue);
    expect(a.isFavorite('2'), isTrue);
  });

  test('unsupported source does not request favorites', () {
    manager.add(TestSource('account', const FavoriteData(
      key: 'source-b', title: 'Test', multiFolder: false,
      loadComic: null, loadNext: null,
    ), key: 'source-b'));
    expect(NetworkFavoriteIndex.supports('source-b'), isFalse);
  });

  testWidgets('JM reads a fresh cache after restart, isolated by account', (tester) async {
    var calls = 0;
    final data = fakePages((page, [folder]) async {
      calls++;
      return Res<List<Comic>>([item('42')], subData: 1);
    });
    manager.add(TestSource('alpha', data));
    index.ensureLoaded();
    await tester.pump();
    expect(calls, 1);
    expect(scratch.listSync().whereType<File>().length, 1);
    manager.remove('jm');
    manager.add(TestSource('alpha', data));
    index.ensureLoaded();
    await tester.pump();
    expect(index.isFavorite('jm42'), isTrue);
    expect(calls, 1);
    manager.remove('jm');
    manager.add(TestSource('beta', fakePages((page, [folder]) async =>
        const Res<List<Comic>>.error('offline'))));
    index.ensureLoaded();
    await tester.pump();
    expect(index.isFavorite('42'), isFalse);
  });

  testWidgets('JM incomplete pages preserve the previous snapshot', (tester) async {
    var round = 0;
    final data = fakePages((page, [folder]) async {
      if (page == 1) round++;
      if (round == 1) return Res<List<Comic>>([item('8')], subData: 1);
      if (round == 2) return Res<List<Comic>>(
          page == 1 ? [item('9')] : <Comic>[], subData: 2);
      if (round == 3) return const Res<List<Comic>>.error('offline');
      return Res<List<Comic>>([item('9')], subData: 1);
    });
    manager.add(TestSource('alpha', data));
    index.ensureLoaded();
    await tester.pump();
    index.requestRefresh();
    await tester.pump();
    expect(index.isFavorite('8'), isTrue);
    await tester.pump(const Duration(seconds: 2));
    expect(index.isFavorite('8'), isTrue);
    index.reset();
    index.requestRefresh();
    await tester.pump();
    expect(round, 3);
    expect(index.isFavorite('8'), isTrue);
    index.requestRefresh();
    await tester.pump();
    expect(index.isFavorite('8'), isFalse);
    expect(index.isFavorite('9'), isTrue);
  });

  testWidgets('JM late page cannot resurrect a confirmed removal on disk', (tester) async {
    final pageResult = Completer<Res<List<Comic>>>();
    var calls = 0;
    final source = TestSource('alpha', fakePages((page, [folder]) async {
      calls++;
      if (calls == 1) return Res<List<Comic>>([item('7')], subData: 1);
      return await pageResult.future;
    }), loadComicInfo: (id) async => Res(ComicDetails.fromJson({
      'title': 'Test', 'cover': '', 'tags': <String, dynamic>{},
      'sourceKey': 'jm', 'comicId': id, 'isFavorite': false,
    })));
    manager.add(source);
    index.ensureLoaded();
    await tester.pump();
    index.requestRefresh();
    await tester.pump();
    index.verifyMutation(source, 'jm7');
    await tester.pump();
    expect(index.isFavorite('7'), isFalse);
    pageResult.complete(Res<List<Comic>>([item('7')], subData: 1));
    await tester.pump();
    index.reset();
    index.ensureLoaded();
    await tester.pump();
    expect(calls, 2);
    expect(index.isFavorite('7'), isFalse);
  });
}
