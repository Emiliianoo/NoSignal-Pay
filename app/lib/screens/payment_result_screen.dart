import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/dates.dart';
import '../core/error_messages.dart';
import '../core/money.dart';
import '../core/routes.dart';
import '../core/theme.dart';
import '../providers/payment_provider.dart';
import '../providers/transactions_provider.dart';
import '../providers/wallet_provider.dart';
import '../widgets/app_icon.dart';
import '../widgets/detail_card.dart';
import '../widgets/fill_or_scroll.dart';
import '../widgets/primary_button.dart';
import '../widgets/result_parts.dart';

/// "Le pagaste $X a {nombre}", or "No pudimos confirmar tu pago" with a safe
/// retry. Follows Result.dc.html.
class PaymentResultScreen extends StatelessWidget {
  const PaymentResultScreen({super.key});

  void _goHome(BuildContext context) {
    // The balance and the movements changed (or may have): ask again.
    context.read<WalletProvider>().load();
    context.read<TransactionsProvider>().refresh();
    Navigator.popUntil(context, ModalRoute.withName(Routes.home));
    context.read<PaymentProvider>().clear();
  }

  @override
  Widget build(BuildContext context) {
    final payment = context.watch<PaymentProvider>();

    final Widget body = switch (payment.status) {
      PaymentStatus.success => _Paid(onDone: () => _goHome(context)),
      PaymentStatus.paying ||
      PaymentStatus.error => _NotConfirmed(onHome: () => _goHome(context)),
      // The flow was cleared while this screen is closing.
      _ => const SizedBox.shrink(),
    };

    return PopScope(
      // System back behaves like "Listo" / "Volver al inicio".
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goHome(context);
      },
      child: Scaffold(
        body: SafeArea(child: FillOrScroll(top: 132, child: body)),
      ),
    );
  }
}

class _Paid extends StatelessWidget {
  const _Paid({required this.onDone});

  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final payment = context.read<PaymentProvider>();
    final result = payment.result!;
    final transaction = result.transaction;
    final text = Theme.of(context).textTheme;
    final name = transaction.counterpartyName ?? payment.request?.payeeName;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Align(
          alignment: Alignment.centerLeft,
          child: PopIn(child: ResultCircle.success()),
        ),
        const SizedBox(height: 32),
        RiseIn(
          delay: const Duration(milliseconds: 150),
          child: Semantics(
            liveRegion: true,
            child: Text(
              'Le pagaste ${formatCents(transaction.amountCents)} a $name',
              style: text.headlineLarge,
            ),
          ),
        ),
        const SizedBox(height: 32),
        RiseIn(
          delay: const Duration(milliseconds: 250),
          child: DetailCard(
            rows: [
              if (transaction.description case final description?)
                DetailRow('Concepto', description),
              DetailRow('Fecha', formatDateTime(transaction.createdAt)),
              DetailRow(
                'Tu saldo',
                formatCents(result.balanceCents),
                emphasize: true,
              ),
            ],
          ),
        ),
        const Spacer(),
        const SizedBox(height: 24),
        PrimaryButton(label: 'Listo', onPressed: onDone),
      ],
    );
  }
}

class _NotConfirmed extends StatelessWidget {
  const _NotConfirmed({required this.onHome});

  final VoidCallback onHome;

  @override
  Widget build(BuildContext context) {
    final payment = context.watch<PaymentProvider>();
    final text = Theme.of(context).textTheme;
    final isPaying = payment.status == PaymentStatus.paying;
    // A retry may come back with a clear "no" (for example, no funds left).
    final finalError = !isPaying && !payment.canRetry
        ? payment.errorCode
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Align(
          alignment: Alignment.centerLeft,
          child: ResultCircle.problem(AppIcons.noSignal),
        ),
        const SizedBox(height: 32),
        Semantics(
          liveRegion: true,
          child: Text(
            finalError == null
                ? 'No pudimos confirmar tu pago'
                : 'No se hizo el pago',
            style: text.headlineLarge,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          finalError == null
              ? 'No recibimos una respuesta clara del servidor. '
                    'Reintentar es seguro: no se te cobrará dos veces.'
              : errorMessage(finalError),
          style: text.bodyLarge?.copyWith(color: AppColors.textSecondary),
        ),
        const Spacer(),
        const SizedBox(height: 24),
        if (finalError == null) ...[
          PrimaryButton(
            label: 'Reintentar',
            isLoading: isPaying,
            // Same idempotency key as the first attempt.
            onPressed: () => context.read<PaymentProvider>().confirm(),
          ),
          const SizedBox(height: 4),
        ],
        TextButton(
          onPressed: isPaying ? null : onHome,
          child: const Text('Volver al inicio'),
        ),
      ],
    );
  }
}
