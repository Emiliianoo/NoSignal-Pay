import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/api_client.dart';
import '../core/api_exception.dart';
import '../models/payment_request.dart';

enum ChargeStatus {
  /// Typing the amount.
  idle,

  /// Asking the server for the charge; the button is disabled.
  creating,

  /// The QR is on screen and we ask every 2 seconds whether it was paid.
  waiting,
  paid,
  expired,

  /// The charge could not be created or read; see [ChargeProvider.errorCode].
  error,
}

/// The payee's side of a QR payment: create the charge and wait for the money.
class ChargeProvider extends ChangeNotifier {
  ChargeProvider({required this._api, DateTime Function()? now})
    : _now = now ?? DateTime.now;

  /// Most that one charge can ask for: $10,000, the API's limit.
  static const maxAmountCents = 1000000;

  static const pollInterval = Duration(seconds: 2);

  final ApiClient _api;
  final DateTime Function() _now; // tests pass their own clock

  ChargeStatus _status = ChargeStatus.idle;
  PaymentRequest? _request;
  DateTime? _receivedAt;
  String? _errorCode;
  Timer? _timer;
  bool _isPolling = false;

  /// Changes on every [create] and [clear]. A response that belongs to an
  /// older number arrived too late (the user already left) and is ignored.
  int _generation = 0;

  ChargeStatus get status => _status;

  /// The charge to show; its `qrPayload` is the text of the QR.
  PaymentRequest? get request => _request;

  /// The last failure. While [status] is waiting it means that the last check
  /// had no answer; the provider keeps trying and clears it when one arrives.
  String? get errorCode => _errorCode;

  /// Time left before the charge expires, only to show it (the server decides).
  ///
  /// It counts the server's own duration from the moment the charge arrived,
  /// so a phone with the wrong time still shows the right countdown.
  Duration get remaining {
    final request = _request;
    final receivedAt = _receivedAt;
    if (request == null || receivedAt == null) return Duration.zero;
    final lifetime = request.expiresAt.difference(request.createdAt);
    final left = lifetime - _now().difference(receivedAt);
    return left.isNegative ? Duration.zero : left;
  }

  /// Returns true when the charge exists and the QR can be shown.
  Future<bool> create({required int amountCents, String? description}) async {
    if (_status == ChargeStatus.creating) return false;
    _stopPolling();
    final generation = ++_generation;
    _request = null;
    _errorCode = null;
    _status = ChargeStatus.creating;
    notifyListeners();

    try {
      final request = await _api.createPaymentRequest(
        amountCents: amountCents,
        description: description,
      );
      if (generation != _generation) return false;
      _request = request;
      _receivedAt = _now();
      _status = ChargeStatus.waiting;
      _timer = Timer.periodic(pollInterval, (_) => _poll(generation));
      notifyListeners();
      return true;
    } on ApiException catch (error) {
      if (generation != _generation) return false;
      _errorCode = error.code;
      _status = ChargeStatus.error;
      notifyListeners();
      return false;
    }
  }

  /// Leaves the flow: stops asking and forgets the charge. The charge itself
  /// stays on the server until it expires.
  void clear() {
    _generation++;
    _stopPolling();
    _request = null;
    _errorCode = null;
    _status = ChargeStatus.idle;
    notifyListeners();
  }

  @override
  void dispose() {
    _generation++;
    _stopPolling();
    super.dispose();
  }

  // ---------- internals ----------

  Future<void> _poll(int generation) async {
    // A slow answer can take longer than 2 seconds: never ask twice at once.
    if (_isPolling) return;
    _isPolling = true;
    try {
      final request = await _api.getPaymentRequest(_request!.id);
      if (generation != _generation) return;
      _request = request;
      _errorCode = null;
      if (request.status == PaymentRequest.paid) {
        _finish(ChargeStatus.paid);
      } else if (request.status == PaymentRequest.expired) {
        _finish(ChargeStatus.expired);
      }
      notifyListeners();
    } on ApiException catch (error) {
      if (generation != _generation) return;
      _errorCode = error.code;
      // No answer or a server failure may be temporary: keep asking. A 4xx
      // (for example, the charge does not exist) will not change.
      final statusCode = error.statusCode;
      if (statusCode != null && statusCode < 500) _finish(ChargeStatus.error);
      notifyListeners();
    } finally {
      // After clear() the flag belongs to the next charge.
      if (generation == _generation) _isPolling = false;
    }
  }

  void _finish(ChargeStatus status) {
    _status = status;
    _stopPolling();
  }

  void _stopPolling() {
    _timer?.cancel();
    _timer = null;
    _isPolling = false;
  }
}
