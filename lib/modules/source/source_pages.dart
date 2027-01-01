import 'package:flutter/foundation.dart';
import 'package:mangayomi/eval/model/m_manga.dart';
import 'package:mangayomi/eval/model/m_pages.dart';

String? sourceTitleKey(String? link, String? name) =>
    (link ?? '').isNotEmpty ? link : name?.trim();

class SourcePages extends ChangeNotifier {
  final List<MManga> titles = [];
  final _listed = <String?>{};
  int _page = 1;

  int _shownOfAll = 50;
  bool _hasNextPage = true;
  bool _isLoading = false;
  bool _isRefreshing = false;
  bool _disposed = false;

  Object? _error;

  int _generation = 0;

  bool get isLoading => _isLoading;
  bool get isRefreshing => _isRefreshing;
  Object? get error => _error;

  bool hasMore({required bool fullData}) =>
      fullData ? titles.length > _shownOfAll : _hasNextPage;

  int count({required bool fullData}) =>
      fullData && titles.length > _shownOfAll ? _shownOfAll : titles.length;

  void seed(MPages first) {
    if (_page == 1 && !first.hasNextPage) _hasNextPage = false;
    if (titles.isEmpty) _addNew(first.list);
  }

  bool _addNew(List<MManga> page) {
    final before = titles.length;
    titles.addAll(
      page.where((m) => _listed.add(sourceTitleKey(m.link, m.name))),
    );
    return titles.length > before;
  }

  Future<void> loadNext({
    required bool fullData,
    required Future<MPages?> Function(int page) load,
  }) async {
    if (_isLoading) return;
    final generation = _generation;
    bool stale() => _disposed || generation != _generation;
    _isLoading = true;
    _error = null;
    notifyListeners();
    try {
      MPages? page;
      if (fullData) {
        _shownOfAll += 50;
      } else {
        page = await load(_page + 1);
      }
      if (stale()) return;
      if (page != null && _addNew(page.list)) {
        _page++;
        _hasNextPage = page.hasNextPage;
      } else {
        _hasNextPage = false;
      }
      notifyListeners();
    } catch (error) {
      if (stale()) return;
      _error = error;
      notifyListeners();
    } finally {
      if (!stale()) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> refresh(Future<Object?> Function() ask) async {
    if (_isRefreshing) return;
    final generation = _generation;
    bool stale() => _disposed || generation != _generation;
    _isRefreshing = true;
    try {
      await ask();
      if (!stale()) restart();
    } catch (_) {
      if (stale()) return;
      rethrow;
    } finally {
      if (!stale()) _isRefreshing = false;
      if (!_disposed) notifyListeners();
    }
  }

  void restart() {
    _generation++;
    titles.clear();
    _listed.clear();
    _page = 1;
    _shownOfAll = 50;
    _hasNextPage = true;
    _isLoading = false;
    _isRefreshing = false;
    _error = null;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
