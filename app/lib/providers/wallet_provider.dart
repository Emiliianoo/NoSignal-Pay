import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../core/api_client.dart';
import '../core/api_exception.dart';

enum WalletStatus { initial, loading, loaded, error }

/// The signed-in user's balance. Screens read [status], [balanceCents] and
/// [errorCode], and call [load] to refresh. [topUp] adds test money.
class WalletProvider extends ChangeNotifier {
  WalletProvider({required this._api, Uuid? uuid})
    : _uuid = uuid ?? const Uuid();

  /// The only amounts the server accepts, in cents: $100, $500 and $1,000.
  static const topUpAmountsCents = [10000, 50000, 100000];

  final ApiClient _api;
  final Uuid _uuid;

  WalletStatus _status = WalletStatus.initial;
  int? _balanceCents;
  String? _errorCode;

  bool _isToppingUp = false;
  String? _topUpErrorCode;

  /// The key of the top-up the user is trying to make, and the amount it
  /// belongs to. It survives a failure whose outcome is unknown, so the retry
  /// sends the same key and the server cannot add the money twice.
  String? _topUpKey;
  int? _topUpKeyAmountCents;

  /// Changes on every [clear]. A response that belongs to an older number
  /// arrived too late (the user already signed out) and is ignored.
  int _generation = 0;

  WalletStatus get status => _status;

  /// The last balance we got, or null if it never loaded. It stays visible
  /// while a refresh is running or after a refresh fails.
  int? get balanceCents => _balanceCents;
  String? get errorCode => _errorCode;

  /// True while a top-up is on its way; the sheet disables its button.
  bool get isToppingUp => _isToppingUp;

  /// Why the last [topUp] failed, or null.
  String? get topUpErrorCode => _topUpErrorCode;

  /// The key the next [topUp] would reuse. Exposed for tests.
  String? get topUpKey => _topUpKey;

  Future<void> load() async {
    if (_status == WalletStatus.loading) return;
    final generation = _generation;
    _status = WalletStatus.loading;
    _errorCode = null;
    notifyListeners();
    try {
      final wallet = await _api.getWallet();
      if (generation != _generation) return;
      _balanceCents = wallet.balanceCents;
      _status = WalletStatus.loaded;
    } on ApiException catch (error) {
      if (generation != _generation) return;
      _errorCode = error.code;
      _status = WalletStatus.error;
    }
    notifyListeners();
  }

  /// Adds [amountCents] of test money. Returns true when the server confirmed
  /// it; the balance is then the one the server sent back.
  Future<bool> topUp(int amountCents) async {
    // A second tap while the first is on its way.
    if (_isToppingUp) return false;

    // Same amount after an unknown outcome: same intent, same key.
    // Anything else is a new intent and gets a new key.
    if (_topUpKey == null || _topUpKeyAmountCents != amountCents) {
      _topUpKey = _uuid.v4();
      _topUpKeyAmountCents = amountCents;
    }
    final key = _topUpKey!;

    final generation = _generation;
    _isToppingUp = true;
    _topUpErrorCode = null;
    notifyListeners();

    try {
      final result = await _api.topUp(
        amountCents: amountCents,
        idempotencyKey: key,
      );
      if (generation != _generation) return false;
      _balanceCents = result.balanceCents;
      _status = WalletStatus.loaded;
      _errorCode = null;
      _forgetTopUpKey(); // done: the next top-up is a new intent
      return true;
    } on ApiException catch (error) {
      if (generation != _generation) return false;
      _topUpErrorCode = error.code;
      // A clear "no" means nothing was written, so the next try is a new
      // intent. If we don't know, the key is kept for the retry.
      if (!error.isOutcomeUnknown) _forgetTopUpKey();
      return false;
    } finally {
      if (generation == _generation) {
        _isToppingUp = false;
        notifyListeners();
      }
    }
  }

  /// Hides the last top-up error (the sheet calls this when it opens). The
  /// key is kept: an unknown top-up must still be retried with it.
  void clearTopUpError() {
    if (_topUpErrorCode == null) return;
    _topUpErrorCode = null;
    notifyListeners();
  }

  /// Forgets everything; AuthProvider calls this on sign out so the next user
  /// never sees the previous user's balance.
  void clear() {
    _generation++;
    _status = WalletStatus.initial;
    _balanceCents = null;
    _errorCode = null;
    _isToppingUp = false;
    _topUpErrorCode = null;
    _forgetTopUpKey();
    notifyListeners();
  }

  void _forgetTopUpKey() {
    _topUpKey = null;
    _topUpKeyAmountCents = null;
  }
}
