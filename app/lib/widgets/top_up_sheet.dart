import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/error_messages.dart';
import '../core/money.dart';
import '../core/theme.dart';
import '../providers/wallet_provider.dart';
import 'app_icon.dart';
import 'primary_button.dart';

/// "¿Cuánto quieres recargar?": three fixed amounts and the top-up button.
/// Follows TopUp.dc.html. Open it with [TopUpSheet.show].
class TopUpSheet extends StatefulWidget {
  const TopUpSheet({super.key});

  /// Opens the sheet. Completes with true when the top-up went through.
  static Future<bool> show(BuildContext context) async {
    context.read<WalletProvider>().clearTopUpError(); // an old error is stale
    final done = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true, // lets the sheet grow past half the screen
      backgroundColor: AppColors.surface,
      barrierColor: AppColors.scrim,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadius.sheet),
        ),
      ),
      builder: (_) => const TopUpSheet(),
    );
    return done ?? false;
  }

  @override
  State<TopUpSheet> createState() => _TopUpSheetState();
}

class _TopUpSheetState extends State<TopUpSheet> {
  /// $500 is preselected, as in the design.
  int _selectedCents = WalletProvider.topUpAmountsCents[1];

  Future<void> _topUp() async {
    final wallet = context.read<WalletProvider>();
    final ok = await wallet.topUp(_selectedCents);
    if (ok && mounted) Navigator.pop(context, true);
  }

  void _select(int cents) {
    setState(() => _selectedCents = cents);
    // The error was about the previous amount.
    context.read<WalletProvider>().clearTopUpError();
  }

  @override
  Widget build(BuildContext context) {
    final wallet = context.watch<WalletProvider>();
    final text = Theme.of(context).textTheme;
    final isLoading = wallet.isToppingUp;
    final errorCode = wallet.topUpErrorCode;

    return PopScope(
      // While the top-up is on its way the sheet stays, so its result is seen.
      canPop: !isLoading,
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.handle,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        '¿Cuánto quieres recargar?',
                        style: text.headlineSmall,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Transform.translate(
                    offset: const Offset(10, -8), // margin: -8px -10px 0 0
                    child: IconButton(
                      tooltip: 'Cerrar',
                      onPressed: isLoading
                          ? null
                          : () => Navigator.pop(context, false),
                      constraints: const BoxConstraints.tightFor(
                        width: 44,
                        height: 44,
                      ),
                      icon: const AppIcon(AppIcons.close, color: AppColors.ink),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Es dinero de prueba. Puedes recargar hasta '
                '${formatCents(1000000)} cada 24 horas.',
                style: text.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w400,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 24),
              for (final cents in WalletProvider.topUpAmountsCents) ...[
                _AmountOption(
                  cents: cents,
                  isSelected: cents == _selectedCents,
                  onTap: isLoading ? null : () => _select(cents),
                ),
                const SizedBox(height: 12),
              ],
              const SizedBox(height: 12), // 12 + 12 = 24 above the button
              if (errorCode != null) ...[
                Semantics(
                  liveRegion: true,
                  child: Text(errorMessage(errorCode), style: text.labelLarge),
                ),
                const SizedBox(height: 16),
              ],
              PrimaryButton(
                label: 'Recargar ${formatCents(_selectedCents)}',
                isLoading: isLoading,
                onPressed: _topUp,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One amount: 64 high, radius 16. The selected one has a 2 px accent border,
/// the soft accent background and a check mark.
class _AmountOption extends StatelessWidget {
  const _AmountOption({
    required this.cents,
    required this.isSelected,
    required this.onTap,
  });

  final int cents;
  final bool isSelected;

  /// Null while a top-up is on its way.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppRadius.button);

    return Semantics(
      inMutuallyExclusiveGroup: true, // read as a radio button
      checked: isSelected,
      child: Material(
        color: isSelected ? AppColors.accentSoft : AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: isSelected ? AppColors.accent : AppColors.handle,
            width: 2,
          ),
        ),
        clipBehavior: Clip.antiAlias, // keeps the ripple inside the corners
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 64,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      formatCents(cents),
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(fontSize: 22, letterSpacing: 0),
                    ),
                  ),
                  if (isSelected)
                    Container(
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                        color: AppColors.accent,
                        shape: BoxShape.circle,
                      ),
                      child: const AppIcon(
                        AppIcons.done,
                        size: 18,
                        color: Colors.white,
                        strokeWidth: 2.25,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
