import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nosignal_pay/core/api_exception.dart';
import 'package:nosignal_pay/providers/transactions_provider.dart';

import '../support/fakes.dart';

void main() {
  late FakeApiClient api;
  late TransactionsProvider transactions;

  setUp(() {
    api = FakeApiClient();
    transactions = TransactionsProvider(api: api);
  });

  List<String> ids() => [for (final item in transactions.items) item.id];

  test('refresh loads the first page', () async {
    api.transactionPages[null] = pageOf([
      movement('a'),
      movement('b'),
    ], nextCursor: '7');

    await transactions.refresh();

    expect(transactions.status, TransactionsStatus.loaded);
    expect(ids(), ['a', 'b']);
    expect(transactions.hasMore, isTrue);
    expect(api.transactionCursors, [null]);
  });

  test('loadMore adds the next page with the cursor', () async {
    api.transactionPages[null] = pageOf([movement('a')], nextCursor: '7');
    api.transactionPages['7'] = pageOf([movement('b')]);
    await transactions.refresh();

    await transactions.loadMore();

    expect(ids(), ['a', 'b']);
    expect(api.transactionCursors, [null, '7']);
    expect(transactions.hasMore, isFalse);
  });

  test('loadMore does nothing on the last page', () async {
    api.transactionPages[null] = pageOf([movement('a')]);
    await transactions.refresh();

    await transactions.loadMore();

    expect(api.transactionCursors, [null]);
  });

  test('a second loadMore while the first runs is ignored', () async {
    api.transactionPages[null] = pageOf([movement('a')], nextCursor: '7');
    api.transactionPages['7'] = pageOf([movement('b')]);
    await transactions.refresh();
    final gate = api.transactionsGate = Completer<void>();

    final first = transactions.loadMore();
    await transactions.loadMore();
    gate.complete();
    await first;

    expect(api.transactionCursors, [null, '7']);
    expect(ids(), ['a', 'b']);
  });

  test('a failed loadMore keeps the list and can be retried', () async {
    api.transactionPages[null] = pageOf([movement('a')], nextCursor: '7');
    api.transactionPages['7'] = apiError(null, ApiException.networkError);
    await transactions.refresh();

    await transactions.loadMore();

    expect(transactions.loadMoreErrorCode, ApiException.networkError);
    expect(ids(), ['a']);
    expect(transactions.hasMore, isTrue);

    api.transactionPages['7'] = pageOf([movement('b')]);
    await transactions.loadMore();

    expect(transactions.loadMoreErrorCode, isNull);
    expect(ids(), ['a', 'b']);
  });

  test('a failed refresh keeps the last list and sets errorCode', () async {
    api.transactionPages[null] = pageOf([movement('a')]);
    await transactions.refresh();
    api.transactionPages[null] = apiError(503, 'unknown_error');

    await transactions.refresh();

    expect(transactions.status, TransactionsStatus.error);
    expect(transactions.errorCode, 'unknown_error');
    expect(ids(), ['a']);
  });

  test('refresh replaces the pages loaded before', () async {
    api.transactionPages[null] = pageOf([movement('a')], nextCursor: '7');
    api.transactionPages['7'] = pageOf([movement('b')]);
    await transactions.refresh();
    await transactions.loadMore();

    api.transactionPages[null] = pageOf([
      movement('new'),
      movement('a'),
    ], nextCursor: '8');
    await transactions.refresh();

    expect(ids(), ['new', 'a']);
    expect(transactions.hasMore, isTrue);
  });

  test('a loadMore that ends after a refresh is dropped', () async {
    api.transactionPages[null] = pageOf([movement('a')], nextCursor: '7');
    api.transactionPages['7'] = pageOf([movement('old-page-2')]);
    await transactions.refresh();
    final gate = api.transactionsGate = Completer<void>();
    final oldLoadMore = transactions.loadMore();

    api.transactionsGate = null;
    api.transactionPages[null] = pageOf([movement('new'), movement('a')]);
    await transactions.refresh(); // for example, right after a payment
    gate.complete();
    await oldLoadMore;

    expect(ids(), ['new', 'a']);
    expect(transactions.isLoadingMore, isFalse);
  });

  test('the newest refresh wins over an older slow one', () async {
    api.transactionPages[null] = pageOf([movement('old')]);
    final gate = api.transactionsGate = Completer<void>();
    final slow = transactions.refresh();

    api.transactionsGate = null;
    api.transactionPages[null] = pageOf([movement('fresh')]);
    await transactions.refresh();
    gate.complete();
    await slow;

    expect(ids(), ['fresh']);
  });

  test('clear forgets everything', () async {
    api.transactionPages[null] = pageOf([movement('a')], nextCursor: '7');
    await transactions.refresh();

    transactions.clear();

    expect(transactions.status, TransactionsStatus.initial);
    expect(transactions.items, isEmpty);
    expect(transactions.hasMore, isFalse);
  });

  for (final (name, late) in [
    ('page', pageOf([movement('previous-user')]) as Object),
    ('error', apiError(401, 'token_expired')),
  ]) {
    test('a late $name of the previous user is ignored', () async {
      api.transactionPages[null] = late;
      final gate = api.transactionsGate = Completer<void>();
      final oldRefresh = transactions.refresh();

      transactions.clear(); // sign out while it was loading
      gate.complete();
      await oldRefresh;

      expect(transactions.status, TransactionsStatus.initial);
      expect(transactions.items, isEmpty);
      expect(transactions.errorCode, isNull);
    });
  }
}
