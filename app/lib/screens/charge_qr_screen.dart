import 'dart:async';

import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/error_messages.dart';
import '../core/money.dart';
import '../core/routes.dart';
import '../core/theme.dart';
import '../models/payment_request.dart';
import '../providers/charge_provider.dart';
import '../providers/wallet_provider.dart';
import '../widgets/app_icon.dart';
import '../widgets/detail_card.dart';
import '../widgets/primary_button.dart';
import '../widgets/result_parts.dart';

/// The payee's QR, which turns by itself into "Recibiste $X" when the payment
/// arrives. Follows ChargeQr.dc.html and ChargePaid.dc.html.
class ChargeQrScreen extends StatefulWidget {
  const ChargeQrScreen({super.key});

  @override
  State<ChargeQrScreen> createState() => _ChargeQrScreenState();
}

class _ChargeQrScreenState extends State<ChargeQrScreen> {
  late final ChargeProvider _charge;
  late ChargeStatus _lastStatus;

  /// Kept here because the provider forgets the charge when it creates another
  /// one or when this screen is closing, and it still has to be drawn.
  PaymentRequest? _request;
  bool _isLeaving = false;

  @override
  void initState() {
    super.initState();
    _charge = context.read<ChargeProvider>();
    _request = _charge.request;
    _lastStatus = _charge.status;
    // build() must not load or navigate, so status changes are handled here.
    _charge.addListener(_onChargeChanged);
  }

  @override
  void dispose() {
    _charge.removeListener(_onChargeChanged);
    super.dispose();
  }

  void _onChargeChanged() {
    _request = _charge.request ?? _request;
    final status = _charge.status;
    if (status == _lastStatus) return;
    _lastStatus = status;

    if (status == ChargeStatus.paid) {
      context.read<WalletProvider>().load(); // the money just arrived
    } else if (status == ChargeStatus.idle && !_isLeaving) {
      // Cleared from outside: the session ended. Don't leave a QR on screen
      // that nobody is checking any more.
      Navigator.pushNamedAndRemoveUntil(context, Routes.login, (_) => false);
    }
  }

  void _onPopped() {
    _isLeaving = true;
    final wallet = context.read<WalletProvider>();
    _charge.clear();
    // The payment may have arrived between the last check and now.
    wallet.load();
  }

  void _goHome() => Navigator.pop(context);

  void _createAnother(PaymentRequest request) {
    _charge.create(
      amountCents: request.amountCents,
      description: request.description,
    );
  }

  @override
  Widget build(BuildContext context) {
    final charge = context.watch<ChargeProvider>();
    final request = _request;
    if (request == null) return const Scaffold();

    final Widget body = switch (charge.status) {
      // idle: the screen is closing; keep drawing what it showed.
      ChargeStatus.waiting ||
      ChargeStatus.idle => _Waiting(request: request, onBack: _goHome),
      ChargeStatus.paid => _Received(request: request, onDone: _goHome),
      ChargeStatus.expired => _Ended(
        title: 'Este código caducó',
        message: 'Genera otro para cobrar ${formatCents(request.amountCents)}.',
        onRetry: () => _createAnother(request),
        onHome: _goHome,
      ),
      ChargeStatus.creating => _Ended(
        title: 'Generando otro código',
        message: 'Cobro de ${formatCents(request.amountCents)}.',
        isLoading: true,
        onRetry: () {},
        onHome: _goHome,
      ),
      ChargeStatus.error => _Ended(
        title: 'No pudimos continuar con tu cobro',
        message: errorMessage(charge.errorCode!),
        onRetry: () => _createAnother(request),
        onHome: _goHome,
      ),
    };

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _onPopped();
      },
      child: Scaffold(
        body: SafeArea(
          child: _FillOrScroll(
            top:
                charge.status == ChargeStatus.waiting ||
                    charge.status == ChargeStatus.idle
                ? 56
                : 132,
            child: body,
          ),
        ),
      ),
    );
  }
}

/// Fills the screen when the content fits (so Spacer works) and scrolls when
/// it does not.
class _FillOrScroll extends StatelessWidget {
  const _FillOrScroll({required this.top, required this.child});

  final double top;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(24, top, 24, 32),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: constraints.maxHeight - top - 32,
          ),
          child: IntrinsicHeight(child: child),
        ),
      ),
    );
  }
}

// ---------- waiting ----------

class _Waiting extends StatelessWidget {
  const _Waiting({required this.request, required this.onBack});

  final PaymentRequest request;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Transform.translate(
            offset: const Offset(-10, 0),
            child: IconButton(
              tooltip: 'Volver al inicio',
              onPressed: onBack,
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              icon: const AppIcon(AppIcons.back, color: AppColors.ink),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Muéstrale este código a quien te paga',
          style: text.headlineMedium?.copyWith(fontSize: 26, height: 32 / 26),
        ),
        const SizedBox(height: 24),
        _QrCard(request: request),
        const SizedBox(height: 16),
        const _WaitingRow(),
        const Spacer(),
        const SizedBox(height: 16),
        _CodeRow(code: request.qrPayload),
      ],
    );
  }
}

/// White card, radius 28 and padding 16, so the QR inside uses radius 12.
class _QrCard extends StatelessWidget {
  const _QrCard({required this.request});

  final PaymentRequest request;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.sheet),
      ),
      child: Column(
        children: [
          Semantics(
            label: 'Código QR del cobro',
            image: true,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 310),
              child: Padding(
                padding: const EdgeInsets.all(14), // white margin for scanners
                child: AspectRatio(
                  aspectRatio: 1,
                  child: CustomPaint(
                    painter: QrPainter(
                      data: request.qrPayload,
                      version: QrVersions.auto,
                      errorCorrectionLevel: QrErrorCorrectLevel.M,
                      gapless: true,
                      eyeStyle: const QrEyeStyle(
                        eyeShape: QrEyeShape.square,
                        color: AppColors.ink,
                      ),
                      dataModuleStyle: const QrDataModuleStyle(
                        dataModuleShape: QrDataModuleShape.square,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            formatCents(request.amountCents),
            style: text.headlineLarge?.copyWith(height: 40 / 32),
          ),
          if (request.description case final description?) ...[
            const SizedBox(height: 2),
            Text(
              description,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: text.bodyMedium?.copyWith(
                fontWeight: FontWeight.w400,
                color: AppColors.textSecondary,
              ),
            ),
          ],
          const SizedBox(height: 4),
        ],
      ),
    );
  }
}

/// Pulsing dot, "Esperando el pago" and the countdown.
class _WaitingRow extends StatefulWidget {
  const _WaitingRow();

  @override
  State<_WaitingRow> createState() => _WaitingRowState();
}

class _WaitingRowState extends State<_WaitingRow> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    // Only redraws the countdown; the provider decides when it is over.
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final charge = context.watch<ChargeProvider>();
    final text = Theme.of(context).textTheme.bodyMedium;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          const _PulsingDot(),
          const SizedBox(width: 12),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                charge.errorCode == null
                    ? 'Esperando el pago'
                    : 'Sin conexión, reintentando',
                style: text,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            'Caduca en ${formatCountdown(charge.remaining)}',
            style: text?.copyWith(
              fontWeight: FontWeight.w400,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// 9 minutes and 5 seconds -> "9:05".
String formatCountdown(Duration left) {
  final seconds = (left.inSeconds % 60).toString().padLeft(2, '0');
  return '${left.inMinutes}:$seconds';
}

/// Accent dot with a ring that grows and fades every 1.6 s. Still with reduced
/// motion.
class _PulsingDot extends StatefulWidget {
  const _PulsingDot();

  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.reset();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const dot = DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.accent,
        shape: BoxShape.circle,
      ),
      child: SizedBox.square(dimension: 10),
    );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            final t = Curves.easeOut.transform(_controller.value);
            return Opacity(
              opacity: 0.55 * (1 - t),
              child: Transform.scale(scale: 1 + 1.6 * t, child: child),
            );
          },
          child: dot,
        ),
        dot,
      ],
    );
  }
}

/// The QR's text with a copy button, for phones that cannot scan.
class _CodeRow extends StatelessWidget {
  const _CodeRow({required this.code});

  static const _background = Color(0xFFE9ECF0); // from the design

  final String code;

  Future<void> _copy(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: code));
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Código copiado')));
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
      decoration: BoxDecoration(
        color: _background,
        borderRadius: BorderRadius.circular(AppRadius.button),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              code,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.robotoMono(
                fontSize: 13,
                height: 20 / 13,
                fontWeight: FontWeight.w500,
                color: AppColors.ink,
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Copiar el código',
            onPressed: () => _copy(context),
            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            style: IconButton.styleFrom(
              backgroundColor: AppColors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.small),
              ),
            ),
            icon: const AppIcon(AppIcons.copy, size: 20, color: AppColors.ink),
          ),
        ],
      ),
    );
  }
}

// ---------- paid ----------

class _Received extends StatelessWidget {
  const _Received({required this.request, required this.onDone});

  final PaymentRequest request;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final wallet = context.watch<WalletProvider>();
    final text = Theme.of(context).textTheme;
    // Only a balance loaded after the payment; the previous one would be wrong.
    final balance = wallet.status == WalletStatus.loaded
        ? wallet.balanceCents
        : null;
    final rows = [
      if (request.description case final description?)
        DetailRow('Concepto', description),
      if (balance != null)
        DetailRow('Tu saldo', formatCents(balance), emphasize: true),
    ];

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
              'Recibiste ${formatCents(request.amountCents)}',
              style: text.headlineLarge,
            ),
          ),
        ),
        const SizedBox(height: 32),
        if (rows.isNotEmpty)
          RiseIn(
            delay: const Duration(milliseconds: 250),
            child: DetailCard(rows: rows),
          ),
        const Spacer(),
        const SizedBox(height: 24),
        PrimaryButton(label: 'Listo', onPressed: onDone),
      ],
    );
  }
}

// ---------- expired or failed ----------

class _Ended extends StatelessWidget {
  const _Ended({
    required this.title,
    required this.message,
    required this.onRetry,
    required this.onHome,
    this.isLoading = false,
  });

  final String title;
  final String message;
  final VoidCallback onRetry;
  final VoidCallback onHome;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Align(
          alignment: Alignment.centerLeft,
          child: ResultCircle.problem(AppIcons.close),
        ),
        const SizedBox(height: 32),
        Semantics(
          liveRegion: true,
          child: Text(title, style: text.headlineLarge),
        ),
        const SizedBox(height: 16),
        Text(
          message,
          style: text.bodyLarge?.copyWith(color: AppColors.textSecondary),
        ),
        const Spacer(),
        const SizedBox(height: 24),
        PrimaryButton(
          label: 'Generar otro código',
          isLoading: isLoading,
          onPressed: onRetry,
        ),
        const SizedBox(height: 4),
        TextButton(onPressed: onHome, child: const Text('Volver al inicio')),
      ],
    );
  }
}
