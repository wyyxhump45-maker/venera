part of 'comic_source.dart';

/// Shared, read-only in-memory network favorite index for the JM source.
class NetworkFavoriteIndex extends ChangeNotifier {
  NetworkFavoriteIndex._();
  static final _instance = NetworkFavoriteIndex._();
  factory NetworkFavoriteIndex() => _instance;
  static const _pageDelay = Duration(seconds: 2);
  static const _refreshInterval = Duration(minutes: 30);
  static const _errorInterval = Duration(minutes: 10);
  static const _maxPages = 250;

  ComicSource? _source;
  String? _account;
  int _generation = 0;
  bool _scheduled = false;
  bool _running = false;
  DateTime _nextRefresh = DateTime.fromMillisecondsSinceEpoch(0);
  final Set<String> _ids = {};
  final Map<String, bool?> _overrides = {};
  final Map<String, int> _mutationRevisions = {};
  int _revision = 0;

  static String? accountName(ComicSource? source) {
    final account = source?.data['account'];
    if (account is List && account.isNotEmpty && account.first is String) {
      final name = account.first as String;
      return name.isEmpty ? null : name;
    }
    return null;
  }

  static String _normalize(String id) =>
      id.startsWith('jm') ? id.substring(2) : id;
  bool get _enabled => appdata.settings['showFavoriteStatusOnTile'] == true;

  bool _matches(ComicSource source, String account, int generation) =>
      _generation == generation &&
      identical(_source, source) &&
      identical(ComicSource.find('jm'), source) &&
      _account == account && accountName(source) == account;

  bool isFavorite(String id) {
    final source = ComicSource.find('jm');
    final account = accountName(source);
    if (source == null || account == null ||
        !identical(source, _source) || _account != account) return false;
    id = _normalize(id);
    return _overrides.containsKey(id) ? _overrides[id] == true : _ids.contains(id);
  }

  void reset() {
    ++_generation;
    _source = null;
    _account = null;
    _ids.clear();
    _overrides.clear();
    _mutationRevisions.clear();
    _nextRefresh = DateTime.fromMillisecondsSinceEpoch(0);
    notifyListeners();
  }

  void ensureLoaded() {
    final source = ComicSource.find('jm');
    final account = accountName(source);
    if (!_enabled || source == null || account == null ||
        source.favoriteData?.loadComicForIndex == null || _scheduled || _running) {
      return;
    }
    if (identical(source, _source) && _account == account &&
        DateTime.now().isBefore(_nextRefresh)) return;
    _scheduled = true;
    scheduleMicrotask(() {
      _scheduled = false;
      if (!_enabled || _running || !identical(ComicSource.find('jm'), source) ||
          accountName(source) != account) return;
      if (identical(source, _source) && _account == account &&
          DateTime.now().isBefore(_nextRefresh)) return;
      unawaited(_scan(source, account));
    });
  }

  void requestRefresh() {
    if (_running) return;
    _nextRefresh = DateTime.fromMillisecondsSinceEpoch(0);
    ensureLoaded();
  }

  Future<void> _scan(ComicSource source, String account) async {
    _running = true;
    final sameAccount = identical(source, _source) && _account == account;
    if (!sameAccount) {
      ++_generation;
      _overrides.clear();
      _mutationRevisions.clear();
    }
    _source = source;
    _account = account;
    final generation = _generation;
    _ids.clear();
    _overrides.removeWhere((id, _) => !_mutationRevisions.containsKey(id));
    NetworkCacheManager().clear();
    _nextRefresh = DateTime.now().add(_errorInterval);
    var complete = false;
    notifyListeners();
    try {
      final fetch = source.favoriteData!.loadComicForIndex!;
      for (var page = 1; page <= _maxPages; page++) {
        if (!_enabled || !_matches(source, account, generation)) break;
        final res = await fetch(page, '0');
        if (!_matches(source, account, generation) || !_enabled) break;
        if (res.error) {
          Log.warning('Network favorite index', 'Page $page failed; scan stopped.');
          break;
        }
        final maxPage = res.subData;
        if (maxPage is! num || !maxPage.isFinite || maxPage < 0 ||
            maxPage != maxPage.roundToDouble()) break;
        _ids.addAll(res.data.map((comic) => _normalize(comic.id)));
        notifyListeners();
        if (page >= maxPage) {
          complete = true;
          break;
        }
        if (res.data.isEmpty) break;
        if (page < _maxPages) await Future<void>.delayed(_pageDelay);
      }
    } catch (_) {
      Log.warning('Network favorite index', 'Scan stopped unexpectedly.');
    } finally {
      _running = false;
      if (_matches(source, account, generation)) {
        _nextRefresh = DateTime.now().add(complete ? _refreshInterval : _errorInterval);
      }
      notifyListeners();
    }
  }

  void verifyMutation(ComicSource source, String id) {
    if (!_enabled || source.key != 'jm' || source.loadComicInfo == null) return;
    final account = accountName(source);
    if (account == null || !identical(ComicSource.find('jm'), source)) return;
    if (!identical(_source, source) || _account != account) {
      reset();
      _source = source;
      _account = account;
    }
    final generation = _generation;
    final key = _normalize(id);
    final revision = ++_revision;
    _mutationRevisions[key] = revision;
    _overrides[key] = null;
    notifyListeners();
    unawaited(_verify(source, account, generation, key, revision));
  }

  Future<void> _verify(ComicSource source, String account, int generation,
      String id, int revision) async {
    try {
      NetworkCacheManager().clear();
      final result = await source.loadComicInfo!(id);
      if (!_matches(source, account, generation) ||
          _mutationRevisions[id] != revision) return;
      if (result.success) _overrides[id] = result.data.isFavorite;
    } catch (_) {
      // Unknown if confirmation fails.
    } finally {
      if (_matches(source, account, generation) &&
          _mutationRevisions[id] == revision) {
        _mutationRevisions.remove(id);
        notifyListeners();
      }
    }
  }
}
