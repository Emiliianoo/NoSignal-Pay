import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/dates.dart';
import '../core/error_messages.dart';
import '../core/theme.dart';
import '../models/transaction_item.dart';
import '../providers/transactions_provider.dart';
import '../widgets/app_icon.dart';
import '../widgets/transaction_row.dart';

/// "Tus movimientos": every movement grouped by local day, with "Cargar
/// anteriores" for older pages. Follows History.dc.html.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  @override
  void initState() {
    super.initState();
    // Fresh first page on every visit; after the first frame because
    // refresh() notifies listeners.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<TransactionsProvider>().refresh();
    });
  }

  @override
  Widget build(BuildContext context) {
    final history = context.watch<TransactionsProvider>();
    final text = Theme.of(context).textTheme;

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          color: AppColors.accent,
          onRefresh: () => context.read<TransactionsProvider>().refresh(),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenSide,
              AppSpacing.screenTop,
              AppSpacing.screenSide,
              32,
            ),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Transform.translate(
                  offset: const Offset(-10, 0), // margin-left: -10px
                  child: IconButton(
                    tooltip: 'Volver al inicio',
                    onPressed: () => Navigator.maybePop(context),
                    constraints: const BoxConstraints.tightFor(
                      width: 44,
                      height: 44,
                    ),
                    icon: const AppIcon(AppIcons.back, color: AppColors.ink),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Semantics(
                header: true,
                child: Text('Tus movimientos', style: text.headlineMedium),
              ),
              const SizedBox(height: 24),
              ..._body(context, history),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _body(BuildContext context, TransactionsProvider history) {
    final text = Theme.of(context).textTheme;
    final items = history.items;
    final errorCode = history.errorCode;

    // Nothing to show yet: loading, error or empty take the whole body.
    if (items.isEmpty) {
      return switch (history.status) {
        TransactionsStatus.error => [
          _Message(errorMessage(errorCode ?? '')),
          const SizedBox(height: 16),
          _OutlineButton(
            label: 'Reintentar',
            onPressed: () => context.read<TransactionsProvider>().refresh(),
          ),
        ],
        TransactionsStatus.loaded => [
          TransactionsCard(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'Aún no tienes movimientos. Aquí verás tus cobros, '
                  'pagos y recargas.',
                  style: text.bodySmall,
                ),
              ),
            ],
          ),
        ],
        _ => [
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 48),
            child: Center(
              child: CircularProgressIndicator(color: AppColors.accent),
            ),
          ),
        ],
      };
    }

    final groups = groupByLocalDay(items);
    return [
      // A refresh failed but older data is still useful: show both.
      if (errorCode != null) ...[
        _Message(errorMessage(errorCode)),
        const SizedBox(height: 16),
      ],
      for (final (index, group) in groups.indexed) ...[
        if (index > 0) const SizedBox(height: 24),
        _DayGroup(group),
      ],
      if (history.hasMore) ...[
        const SizedBox(height: 24),
        if (history.loadMoreErrorCode case final code?) ...[
          _Message(errorMessage(code)),
          const SizedBox(height: 16),
        ],
        _OutlineButton(
          label: 'Cargar anteriores',
          isLoading: history.isLoadingMore,
          onPressed: () => context.read<TransactionsProvider>().loadMore(),
        ),
      ],
    ];
  }
}

/// The movements of one local day, newest first.
typedef DayGroup = ({DateTime day, List<TransactionItem> items});

/// Splits [items] (already newest first) into one group per local day. Uses
/// the phone's time zone: a payment at 11 p. m. in Mexico is "today" here even
/// if it is already tomorrow in UTC.
List<DayGroup> groupByLocalDay(List<TransactionItem> items) {
  final groups = <DayGroup>[];
  for (final item in items) {
    final day = localDay(item.createdAt);
    if (groups.isNotEmpty && groups.last.day == day) {
      groups.last.items.add(item);
    } else {
      groups.add((day: day, items: [item]));
    }
  }
  return groups;
}

class _DayGroup extends StatelessWidget {
  const _DayGroup(this.group);

  final DayGroup group;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            formatDayLabel(group.day),
            style: text.labelLarge?.copyWith(
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
        ),
        const SizedBox(height: 8),
        TransactionsCard(
          children: [
            for (final item in group.items)
              TransactionRow(
                item: item,
                // The day is in the header, so only the time and the concept.
                subtitle: [
                  formatTime(item.createdAt),
                  ?item.description,
                ].join(' · '),
              ),
          ],
        ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Text(message, style: Theme.of(context).textTheme.labelLarge),
    );
  }
}

/// Secondary button from the design: 52 high, radius 16, 1.5 border.
class _OutlineButton extends StatelessWidget {
  const _OutlineButton({
    required this.label,
    required this.onPressed,
    this.isLoading = false,
  });

  final String label;
  final VoidCallback onPressed;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: isLoading ? null : onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        foregroundColor: AppColors.ink,
        textStyle: Theme.of(context).textTheme.titleSmall, // 15/22 600
        side: const BorderSide(color: AppColors.fieldBorder, width: 1.5),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.button),
        ),
      ),
      child: isLoading
          ? Semantics(
              label: label,
              child: const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.ink,
                ),
              ),
            )
          : Text(label),
    );
  }
}
