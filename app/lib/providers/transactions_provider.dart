import 'package:flutter/foundation.dart';

import '../core/api_client.dart';
import '../core/api_exception.dart';
import '../models/transaction_item.dart';

enum TransactionsStatus { initial, loading, loaded, error }

/// The signed-in user's movements, newest first. Home shows the first few and
/// HistoryScreen all of them, page by page.
///
/// [refresh] loads the first page again and [loadMore] adds the next one.
class TransactionsProvider extends ChangeNotifier {
  TransactionsProvider({required this._api});

  static const pageSize = 20;

  final ApiClient _api;

  TransactionsStatus _status = TransactionsStatus.initial;
  List<TransactionItem> _items = const [];
  String? _nextCursor;
  String? _errorCode;
  bool _isLoadingMore = false;
  String? _loadMoreErrorCode;

  /// Changes on every [refresh] and [clear]. A response that belongs to an
  /// older number is ignored: the user signed out, or a newer refresh started
  /// (for example right after a payment) and its answer is the fresh one.
  int _generation = 0;

  /// Status of the first page.
  TransactionsStatus get status => _status;

  /// What we have so far. Stays visible while a refresh runs or after it fails.
  List<TransactionItem> get items => _items;

  /// Why the first page failed, or null.
  String? get errorCode => _errorCode;

  /// True when the server has older movements ("Cargar anteriores").
  bool get hasMore => _nextCursor != null;
  bool get isLoadingMore => _isLoadingMore;

  /// Why the last [loadMore] failed, or null.
  String? get loadMoreErrorCode => _loadMoreErrorCode;

  /// Loads the first page and replaces the list with it.
  Future<void> refresh() async {
    // A newer request wins: an older refresh or a loadMore still on its way
    // would add pages that no longer line up with the new first page.
    final generation = ++_generation;
    _status = TransactionsStatus.loading;
    _errorCode = null;
    _isLoadingMore = false;
    _loadMoreErrorCode = null;
    notifyListeners();
    try {
      final page = await _api.getTransactions(limit: pageSize);
      if (generation != _generation) return;
      _items = page.items;
      _nextCursor = page.nextCursor;
      _status = TransactionsStatus.loaded;
    } on ApiException catch (error) {
      if (generation != _generation) return;
      _errorCode = error.code;
      _status = TransactionsStatus.error;
    }
    notifyListeners();
  }

  /// Adds the next (older) page at the end of the list.
  Future<void> loadMore() async {
    final cursor = _nextCursor;
    if (cursor == null ||
        _isLoadingMore ||
        _status == TransactionsStatus.loading) {
      return;
    }
    final generation = _generation;
    _isLoadingMore = true;
    _loadMoreErrorCode = null;
    notifyListeners();
    try {
      final page = await _api.getTransactions(limit: pageSize, cursor: cursor);
      if (generation != _generation) return;
      _items = [..._items, ...page.items];
      _nextCursor = page.nextCursor;
    } on ApiException catch (error) {
      if (generation != _generation) return;
      _loadMoreErrorCode = error.code; // the cursor is kept for the retry
    }
    _isLoadingMore = false;
    notifyListeners();
  }

  /// Forgets everything; AuthProvider calls this on sign out so the next user
  /// never sees the previous user's movements.
  void clear() {
    _generation++;
    _status = TransactionsStatus.initial;
    _items = const [];
    _nextCursor = null;
    _errorCode = null;
    _isLoadingMore = false;
    _loadMoreErrorCode = null;
    notifyListeners();
  }
}
