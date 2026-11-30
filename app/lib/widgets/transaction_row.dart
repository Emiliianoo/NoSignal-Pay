import 'package:material_ui/material_ui.dart';

import '../core/money.dart';
import '../core/theme.dart';
import '../models/transaction_item.dart';
import 'app_icon.dart';

/// White card that holds movement rows (Home and History): radius 20,
/// padding 4 by 16.
class TransactionsCard extends StatelessWidget {
  const TransactionsCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: Column(children: children),
    );
  }
}

/// One movement: icon box, title and [subtitle], and the signed amount.
/// Follows the rows of Home.dc.html and History.dc.html.
class TransactionRow extends StatelessWidget {
  const TransactionRow({super.key, required this.item, required this.subtitle});

  final TransactionItem item;

  /// The date line: "Hoy, 6:42 p. m." on Home, "6:42 p. m. · Comida" in History.
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final title = transactionTitle(item);
    // "+$250.00" in accent when money came in, "−$120.00" in ink when it left.
    final amount = item.isIncoming
        ? '+${formatCents(item.amountCents)}'
        : formatCents(-item.amountCents);

    // One sentence for screen readers instead of three loose pieces.
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.chip,
                borderRadius: BorderRadius.circular(AppRadius.small),
              ),
              child: AppIcon(
                transactionIcon(item),
                size: 20,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: text.bodyMedium, // 15/22 500
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    subtitle,
                    style: text.bodySmall, // 13/18
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              amount,
              style: text.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: item.isIncoming ? AppColors.accent : AppColors.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Recarga de prueba", "Cobro a Carla Ruiz" (money in) or "Pago a Luis
/// Méndez" (money out).
String transactionTitle(TransactionItem item) {
  if (item.type == 'top_up') return 'Recarga de prueba';
  final verb = item.isIncoming ? 'Cobro' : 'Pago';
  final name = item.counterpartyName;
  return name == null ? verb : '$verb a $name';
}

AppIcons transactionIcon(TransactionItem item) {
  if (item.type == 'top_up') return AppIcons.topUp;
  return item.isIncoming ? AppIcons.incoming : AppIcons.outgoing;
}
