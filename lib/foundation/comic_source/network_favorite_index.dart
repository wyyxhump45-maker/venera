part of 'comic_source.dart';

/// Read-only favorite indices keyed by source, never by comic ID alone.
class NetworkFavoriteIndex extends ChangeNotifier {
  NetworkFavoriteIndex._(this.sourceKey);
  final String sourceKey;
  static final _indices = <String, NetworkFavoriteIndex>{};
  factory NetworkFavoriteIndex([String sourceKey = 'jm']) =>
      _indices.putIfAbsent(sourceKey, () => NetworkFavoriteIndex._(sourceKey));

  static void resetAll() {
    for (final index in _indices.values.toList()) {
      index.reset();
    }
  }

  static bool supports(String key) {
    final data = ComicSource.find(key)?.favoriteData;
    return data != null &&
        (data.loadComicForIndex != null || data.loadNextForIndex != null) &&
        (!data.multiFolder || key == 'jm' ||
            data.allFavoritesId != null || data.loadFoldersForIndex != null);
  }

  static const _pageDelay = Duration(seconds: 2);
  static const _refreshInterval = Duration(minutes: 30);
  static const _errorInterval = Duration(minutes: 10);
  static const _maxPages = 250;
  ComicSource? _source;
  String? _account;
  int _generation = 0;
  bool _scheduled = false;
  bool _running = false;
  bool _refreshRequested = false;
  DateTime _nextRefresh = DateTime.fromMillisecondsSinceEpoch(0);
  final Set<String> _ids = {};
  final Map<String, bool?> _overrides = {};
  final Map<String, int> _mutationRevisions = {};
  int _revision = 0;
  bool get _jm => sourceKey == 'jm';
  DateTime _lastSuccess = DateTime.fromMillisecondsSinceEpoch(0);
  bool _forceJm = false;

  File? _cacheFile(String account) {
    if (!_jm || !account.startsWith('user:')) return null;
    try {
      final key = sha256.convert(utf8.encode(account)).toString();
      return File(FilePath.join(App.dataPath, 'jm-favorite-index-$key.json'));
    } catch (_) { return null; }
  }
  void _restore(String account) {
    _lastSuccess = DateTime.fromMillisecondsSinceEpoch(0);
    try {
      final file = _cacheFile(account);
      if (file == null) return;
      // Read the earlier iOS format only when the new account file is absent.
      // Leave the old copy in place so a rollback remains possible.
      final migrate = !file.existsSync();
      final input = migrate
          ? File(FilePath.join(App.dataPath,
              'jm-favorite-index-${base64Url.encode(utf8.encode(account))}.json'))
          : file;
      if (!input.existsSync()) return;
      final data = jsonDecode(input.readAsStringSync());
      final ids = List<String>.from(data['ids'] as List);
      final saved = DateTime.fromMillisecondsSinceEpoch(data['lastSuccess'] as int);
      if (ids.any((id) => id.isEmpty)) return;
      _ids.addAll(ids);
      if (!saved.isAfter(DateTime.now())) _lastSuccess = saved;
      if (migrate) _persist(account);
    } catch (_) {}
  }
  void _persist(String account) {
    try {
      final file = _cacheFile(account);
      if (file == null) return;
      final temp = File('${file.path}.tmp');
      temp.writeAsStringSync(jsonEncode({'ids': _ids.toList(), 'lastSuccess': _lastSuccess.millisecondsSinceEpoch}));
      temp.renameSync(file.path);
    } catch (_) {}
  }

  // The application stores 'ok' for webview/cookie login, and a list
  // for password login. Never store or log the password/cookie itself.
  static String? accountName(ComicSource? source) {
    final account = source?.data['account'];
    if (account is List && account.isNotEmpty && account.first is String) {
      final name = account.first as String;
      return name.isEmpty ? null : 'user:$name';
    }
    return account == 'ok' ? 'webview-session' : null;
  }

  String _normalize(String id) =>
      sourceKey == 'jm' && id.startsWith('jm') ? id.substring(2) : id;
  bool get _enabled => appdata.settings['showFavoriteStatusOnTile'] == true;

  bool _matches(ComicSource source, String account, int generation) =>
      _generation == generation && identical(_source, source) &&
      identical(ComicSource.find(sourceKey), source) &&
      _account == account && accountName(source) == account;

  bool isFavorite(String id) {
    final source = ComicSource.find(sourceKey);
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
    _forceJm = false;
    _refreshRequested = false;
    _nextRefresh = DateTime.fromMillisecondsSinceEpoch(0);
    notifyListeners();
  }

  void ensureLoaded() {
    final source = ComicSource.find(sourceKey);
    final account = accountName(source);
    if (!_enabled || source == null || account == null ||
        !supports(sourceKey) || _scheduled || _running) return;
    if (identical(source, _source) && _account == account &&
        DateTime.now().isBefore(_nextRefresh)) return;
    _scheduled = true;
    scheduleMicrotask(() {
      _scheduled = false;
      if (!_enabled || _running || !identical(ComicSource.find(sourceKey), source) ||
          accountName(source) != account || !supports(sourceKey)) return;
      if (identical(source, _source) && _account == account &&
          DateTime.now().isBefore(_nextRefresh)) return;
      unawaited(_scan(source, account));
    });
  }

  void requestRefresh() {
    if (_jm) _forceJm = true;
    if (_running) {
      _refreshRequested = true;
      return;
    }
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
    if (!_jm || !sameAccount) _ids.clear();
    if (_jm && !sameAccount) _restore(account);
    final scanned = <String>{};
    final forced = _forceJm;
    _forceJm = false;
    int? expectedPages;
    if (_jm && !forced && !sameAccount &&
        DateTime.now().isBefore(_lastSuccess.add(_refreshInterval))) {
      _running = false;
      _nextRefresh = _lastSuccess.add(_refreshInterval);
      notifyListeners();
      return;
    }
    _overrides.removeWhere((id, _) => !_mutationRevisions.containsKey(id));
    _nextRefresh = DateTime.now().add(_errorInterval);
    var complete = false;
    var requests = 0;
    bool active() => _enabled && _matches(source, account, generation);
    notifyListeners();
    try {
      NetworkCacheManager().clear();
      final data = source.favoriteData!;
      final folders = <String?>[];
      if (!data.multiFolder) {
        folders.add(null);
      } else if (sourceKey == 'jm') {
        folders.add('0');
      } else if (data.allFavoritesId != null) {
        folders.add(data.allFavoritesId);
      } else {
        final result = await data.loadFoldersForIndex!();
        if (!active() || result.error) return;
        folders.addAll(result.data.keys);
        if (folders.isNotEmpty) await Future<void>.delayed(_pageDelay);
      }

      for (final folder in folders) {
        var page = 1;
        String? next;
        final cursors = <String>{};
        while (true) {
          if (!active() || requests >= _maxPages) return;
          if (requests > 0) await Future<void>.delayed(_pageDelay);
          if (!active()) return;
          requests++;
          final fetch = data.loadComicForIndex;
          final res = fetch != null
              ? await fetch(page, folder)
              : await data.loadNextForIndex!(next, folder);
          if (!active()) return;
          if (res.error) {
            Log.warning('Network favorite index', 'Favorite page failed; scan stopped.');
            return;
          }
          final pageIds = res.data.map((comic) => _normalize(comic.id));
          if (_jm) {
            // Only a consistent, complete scan can remove cached badges.
            if (fetch != null) {
              final count = res.subData;
              if (count is! num || !count.isFinite || count < 0 ||
                  count != count.toInt()) return;
              expectedPages ??= count.toInt();
              if (count != expectedPages ||
                  (res.data.isEmpty && !(page == 1 && count == 0)) ||
                  (res.data.isNotEmpty && page > count)) return;
            }
            for (final id in pageIds) {
              if (id.isEmpty || !scanned.add(id)) return;
              if (!_overrides.containsKey(id) &&
                  !_mutationRevisions.containsKey(id)) _ids.add(id);
            }
          } else {
            _ids.addAll(pageIds);
          }
          notifyListeners();
          if (fetch != null) {
            final maxPage = res.subData;
            if (res.data.isEmpty) break;
            if (maxPage is num && maxPage.isFinite && maxPage >= 0 &&
                page >= maxPage) break;
            page++;
          } else {
            final cursor = res.subData;
            if (cursor == null || cursor == '') break;
            if (cursor is! String || !cursors.add(cursor)) return;
            next = cursor;
          }
        }
      }
      if (_jm) {
        if (!active()) return;
        // A readback arriving after this scan began wins over older pages.
        for (final id in {..._overrides.keys, ..._mutationRevisions.keys}) {
          if (_ids.contains(id)) {
            scanned.add(id);
          } else {
            scanned.remove(id);
          }
        }
        _ids..clear()..addAll(scanned);
        _lastSuccess = DateTime.now();
        _persist(account);
      }
      complete = true;
    } catch (_) {
      Log.warning('Network favorite index', 'Scan stopped unexpectedly.');
    } finally {
      _running = false;
      if (_matches(source, account, generation)) {
        _nextRefresh = DateTime.now().add(complete ? _refreshInterval : _errorInterval);
        if (_refreshRequested) {
          _refreshRequested = false;
          _nextRefresh = DateTime.fromMillisecondsSinceEpoch(0);
        }
      }
      notifyListeners();
      if (_jm && _forceJm) ensureLoaded();
    }
  }

  void verifyMutation(ComicSource source, String id) {
    if (!_enabled || source.key != sourceKey || !supports(sourceKey)) return;
    final account = accountName(source);
    if (account == null || !identical(ComicSource.find(sourceKey), source)) return;
    if (!identical(_source, source) || _account != account) {
      reset();
      _source = source;
      _account = account;
      if (_jm) _restore(account);
    }
    final generation = _generation;
    final key = _normalize(id);
    final revision = ++_revision;
    _mutationRevisions[key] = revision;
    if (!_jm) _overrides[key] = null;
    notifyListeners();
    unawaited(_verify(source, account, generation, key, revision));
  }

  Future<void> _verify(ComicSource source, String account, int generation,
      String id, int revision) async {
    var confirmed = false;
    try {
      final load = source.loadComicInfo;
      if (load != null) {
        NetworkCacheManager().clear();
        final result = await load(id);
        if (!_matches(source, account, generation) ||
            _mutationRevisions[id] != revision) return;
        if (result.success && result.data.isFavorite != null) {
          _overrides[id] = result.data.isFavorite;
          if (_jm) {
            if (result.data.isFavorite == true) {
              _ids.add(id);
            } else {
              _ids.remove(id);
            }
            _persist(account);
          }
          confirmed = true;
        }
      }
    } catch (_) {
      // Do not mark a failed lookup as a confirmed favorite.
    } finally {
      if (_matches(source, account, generation) &&
          _mutationRevisions[id] == revision) {
        _mutationRevisions.remove(id);
        if (!confirmed && !_jm) {
          requestRefresh();
        } else if (!confirmed) {
          // Keep the last known state and let the next visit reconcile it.
          _lastSuccess = DateTime.fromMillisecondsSinceEpoch(0);
          _nextRefresh = DateTime.now().add(const Duration(minutes: 1));
          _persist(account);
        }
        notifyListeners();
      }
    }
  }
}
