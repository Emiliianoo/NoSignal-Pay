import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nosignal_pay/core/dates.dart';
import 'package:nosignal_pay/core/error_messages.dart';
import 'package:nosignal_pay/core/theme.dart';
import 'package:nosignal_pay/providers/transactions_provider.dart';
import 'package:nosignal_pay/screens/history_screen.dart';
import 'package:provider/provider.dart';

import '../support/fakes.dart';

void main() {
  late FakeApiClient api;

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day, 0, 30);
  final yesterday = DateTime(now.year, now.month, now.day - 1, 21, 3);
  final older = DateTime(now.year, now.month, now.day - 5, 20, 20);

  Future<void> pumpHistory(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 2000); // everything on screen
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => TransactionsProvider(api: api),
        child: const MaterialApp(home: HistoryScreen()),
      ),
    );
  }

  setUp(() => api = FakeApiClient());

  testWidgets('groups movements by local day', (tester) async {
    api.transactionPages[null] = pageOf([
      movement(
        'a',
        direction: 'in',
        amountCents: 25000,
        counterpartyName: 'Carla Ruiz',
        description: 'Boletos del cine',
        createdAt: today,
      ),
      movement('b', counterpartyName: 'Luis Méndez', createdAt: yesterday),
      movement('c', type: 'top_up', direction: 'in', createdAt: older),
    ]);

    await pumpHistory(tester);
    await tester.pumpAndSettle();

    expect(find.text('Tus movimientos'), findsOneWidget);
    expect(find.text('Hoy'), findsOneWidget);
    expect(find.text('Ayer'), findsOneWidget);
    expect(find.text(formatDayLabel(older)), findsOneWidget);
    expect(find.text('Cobro a Carla Ruiz'), findsOneWidget);
    expect(find.text('Pago a Luis Méndez'), findsOneWidget);
    expect(find.text('Recarga de prueba'), findsOneWidget);
    // Time and concept; the day is already in the header.
    expect(find.text('12:30 a. m. · Boletos del cine'), findsOneWidget);
    expect(find.text('9:03 p. m.'), findsOneWidget);
    expect(find.text('Cargar anteriores'), findsNothing); // last page
  });

  testWidgets('incoming amounts are accent with "+", outgoing ink with "−"', (
    tester,
  ) async {
    api.transactionPages[null] = pageOf([
      movement('a', direction: 'in', amountCents: 25000),
      movement('b', direction: 'out', amountCents: 12000),
    ]);

    await pumpHistory(tester);
    await tester.pumpAndSettle();

    final incoming = tester.widget<Text>(find.text(r'+$250.00'));
    final outgoing = tester.widget<Text>(find.text(r'−$120.00'));
    expect(incoming.style?.color, AppColors.accent);
    expect(outgoing.style?.color, AppColors.ink);
  });

  testWidgets('"Cargar anteriores" adds the older page', (tester) async {
    api.transactionPages[null] = pageOf([
      movement('a', counterpartyName: 'Nueva', createdAt: today),
    ], nextCursor: '7');
    api.transactionPages['7'] = pageOf([
      movement('b', counterpartyName: 'Vieja', createdAt: older),
    ]);

    await pumpHistory(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cargar anteriores'));
    await tester.pumpAndSettle();

    expect(api.transactionCursors, [null, '7']);
    expect(find.text('Pago a Nueva'), findsOneWidget);
    expect(find.text('Pago a Vieja'), findsOneWidget);
    expect(find.text('Cargar anteriores'), findsNothing);
  });

  testWidgets('a failed older page shows the error and keeps the button', (
    tester,
  ) async {
    api.transactionPages[null] = pageOf([movement('a')], nextCursor: '7');
    api.transactionPages['7'] = apiError(null, 'network_error');

    await pumpHistory(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cargar anteriores'));
    await tester.pumpAndSettle();

    expect(find.text(errorMessage('network_error')), findsOneWidget);
    expect(find.text('Cargar anteriores'), findsOneWidget);
  });

  testWidgets('shows a spinner while the first page loads', (tester) async {
    final gate = api.transactionsGate = Completer<void>();

    await pumpHistory(tester);
    await tester.pump(); // the first refresh started

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('empty history says so', (tester) async {
    await pumpHistory(tester);
    await tester.pumpAndSettle();

    expect(find.textContaining('Aún no tienes movimientos'), findsOneWidget);
  });

  testWidgets('an error with nothing loaded offers a retry', (tester) async {
    api.transactionPages[null] = apiError(null, 'timeout');

    await pumpHistory(tester);
    await tester.pumpAndSettle();

    expect(find.text(errorMessage('timeout')), findsOneWidget);

    api.transactionPages[null] = pageOf([movement('a')]);
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();

    expect(find.text('Pago a Luis Méndez'), findsOneWidget);
  });

  test('groupByLocalDay keeps the order and splits by day', () {
    final groups = groupByLocalDay([
      movement('a', createdAt: DateTime(2026, 11, 13, 20)),
      movement('b', createdAt: DateTime(2026, 11, 13, 1)),
      movement('c', createdAt: DateTime(2026, 11, 12, 23, 59)),
    ]);

    expect(groups.map((g) => g.day), [
      DateTime(2026, 11, 13),
      DateTime(2026, 11, 12),
    ]);
    expect(groups.first.items.map((i) => i.id), ['a', 'b']);
    expect(groups.last.items.map((i) => i.id), ['c']);
  });
}
