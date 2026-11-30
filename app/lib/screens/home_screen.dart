import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/dates.dart';
import '../core/error_messages.dart';
import '../core/money.dart';
import '../core/routes.dart';
import '../core/theme.dart';
import '../providers/auth_provider.dart';
import '../providers/transactions_provider.dart';
import '../providers/wallet_provider.dart';
import '../widgets/app_icon.dart';
import '../widgets/top_up_sheet.dart';
import '../widgets/transaction_row.dart';

/// Greeting, balance card with Cobrar / Pagar / Recargar, and recent
/// movements. Follows Home.dc.html.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  @override
  void initState() {
    super.initState();
    // load() notifies listeners; doing that while the first frame is being
    // built throws, so we wait until it is on screen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refresh();
    });
  }

  /// Balance and recent movements together (first frame and pull-to-refresh).
  Future<void> _refresh() async {
    await Future.wait([
      context.read<WalletProvider>().load(),
      context.read<TransactionsProvider>().refresh(),
    ]);
  }

  Future<void> _topUp() async {
    final transactions = context.read<TransactionsProvider>();
    // The sheet already updated the balance; the new top-up must be listed.
    if (await TopUpSheet.show(context)) transactions.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    final text = Theme.of(context).textTheme;

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          color: AppColors.accent,
          onRefresh: _refresh,
          child: ListView(
            // Lets pull-to-refresh work even when the content is short.
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenSide,
              AppSpacing.screenTop,
              AppSpacing.screenSide,
              32,
            ),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Hola, ${user?.displayName ?? ''}',
                      style: text.headlineSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Transform.translate(
                    offset: const Offset(10, 0), // margin-right: -10px
                    child: IconButton(
                      tooltip: 'Cerrar sesión',
                      // SessionGuard opens login.
                      onPressed: () => context.read<AuthProvider>().logout(),
                      iconSize: 24,
                      constraints: const BoxConstraints.tightFor(
                        width: 44,
                        height: 44,
                      ),
                      icon: const AppIcon(
                        AppIcons.logout,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 32),
              _BalanceCard(
                onCharge: () =>
                    Navigator.pushNamed(context, Routes.chargeAmount),
                onPay: () => Navigator.pushNamed(context, Routes.payScan),
                onTopUp: _topUp,
              ),
              const SizedBox(height: 32),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        'Últimos movimientos',
                        style: text.titleMedium,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () =>
                        Navigator.pushNamed(context, Routes.history),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.accent,
                      padding: EdgeInsets.zero,
                      textStyle: text.labelLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: const Text('Ver todos'),
                  ),
                ],
              ),
              // The design's header row is 44 high plus a 12 gap; ours is 48
              // (the button's touch area), so 8 keeps the same total.
              const SizedBox(height: 8),
              const _RecentTransactions(),
            ],
          ),
        ),
      ),
    );
  }
}

/// The last [count] movements, or what to show while they load or fail.
class _RecentTransactions extends StatelessWidget {
  const _RecentTransactions();

  static const count = 4;

  @override
  Widget build(BuildContext context) {
    final transactions = context.watch<TransactionsProvider>();
    final text = Theme.of(context).textTheme;
    final items = transactions.items.take(count).toList();
    final errorCode = transactions.errorCode;

    if (items.isNotEmpty) {
      return TransactionsCard(
        children: [
          for (final item in items)
            TransactionRow(
              item: item,
              subtitle: formatRecentDateTime(item.createdAt),
            ),
        ],
      );
    }

    final Widget content = switch (transactions.status) {
      TransactionsStatus.error => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(errorMessage(errorCode ?? ''), style: text.bodySmall),
          ),
          TextButton(
            onPressed: () => context.read<TransactionsProvider>().refresh(),
            style: TextButton.styleFrom(padding: EdgeInsets.zero),
            child: const Text('Reintentar'),
          ),
        ],
      ),
      TransactionsStatus.loaded => Text(
        'Aquí verás tus cobros, pagos y recargas.',
        style: text.bodySmall,
      ),
      _ => const Center(
        child: SizedBox.square(
          dimension: 24,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: AppColors.accent,
            semanticsLabel: 'Cargando movimientos',
          ),
        ),
      ),
    };

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: content,
    );
  }
}

/// Dark card: outer radius 28, padding 8, so the buttons inside use 20.
class _BalanceCard extends StatelessWidget {
  const _BalanceCard({
    required this.onCharge,
    required this.onPay,
    required this.onTopUp,
  });

  final VoidCallback onCharge;
  final VoidCallback onPay;
  final VoidCallback onTopUp;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: AppColors.ink,
        borderRadius: BorderRadius.circular(AppRadius.sheet),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: _Balance(),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _CardAction(
                  icon: AppIcons.charge,
                  label: 'Cobrar',
                  onPressed: onCharge,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _CardAction(
                  icon: AppIcons.pay,
                  label: 'Pagar',
                  onPressed: onPay,
                  isPrimary: true, // the only accent button on the screen
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _CardAction(
                  icon: AppIcons.topUp,
                  label: 'Recargar',
                  onPressed: onTopUp,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// "Saldo disponible" and the amount, or what to show while it loads or fails.
class _Balance extends StatelessWidget {
  const _Balance();

  @override
  Widget build(BuildContext context) {
    final wallet = context.watch<WalletProvider>();
    final text = Theme.of(context).textTheme;
    final balance = wallet.balanceCents;
    final errorCode = wallet.errorCode;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Saldo disponible',
          style: text.labelLarge?.copyWith(
            fontWeight: FontWeight.w400,
            color: AppColors.textOnDarkSecondary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          // "—" until the first balance arrives.
          balance == null ? '—' : formatCents(balance),
          style: text.displayMedium?.copyWith(color: Colors.white),
          semanticsLabel: balance == null ? 'Cargando saldo' : null,
        ),
        if (errorCode != null) ...[
          const SizedBox(height: 4),
          Semantics(
            liveRegion: true,
            child: Text(
              errorMessage(errorCode),
              style: text.bodySmall?.copyWith(
                color: AppColors.textOnDarkSecondary,
              ),
            ),
          ),
          TextButton(
            onPressed: () => context.read<WalletProvider>().load(),
            style: TextButton.styleFrom(
              foregroundColor: Colors.white,
              padding: EdgeInsets.zero,
            ),
            child: const Text('Reintentar'),
          ),
        ],
      ],
    );
  }
}

class _CardAction extends StatelessWidget {
  const _CardAction({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.isPrimary = false,
  });

  final AppIcons icon;
  final String label;
  final VoidCallback onPressed;
  final bool isPrimary;

  @override
  Widget build(BuildContext context) {
    final background = isPrimary ? AppColors.accent : AppColors.inkRaised;

    return Material(
      color: background,
      borderRadius: BorderRadius.circular(AppRadius.card),
      clipBehavior: Clip.antiAlias, // keeps the ripple inside the corners
      child: InkWell(
        onTap: onPressed,
        child: SizedBox(
          height: 80,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AppIcon(icon, color: Colors.white),
              const SizedBox(height: 8),
              Text(
                label,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
