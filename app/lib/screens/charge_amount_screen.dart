import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/error_messages.dart';
import '../core/money.dart';
import '../core/routes.dart';
import '../core/theme.dart';
import '../providers/charge_provider.dart';
import '../widgets/app_icon.dart';
import '../widgets/app_text_field.dart';
import '../widgets/primary_button.dart';

/// "¿Cuánto vas a cobrar?": amount keypad and optional description.
/// Follows ChargeAmount.dc.html.
class ChargeAmountScreen extends StatefulWidget {
  const ChargeAmountScreen({super.key});

  @override
  State<ChargeAmountScreen> createState() => _ChargeAmountScreenState();
}

class _ChargeAmountScreenState extends State<ChargeAmountScreen> {
  final _description = TextEditingController();

  /// What was typed on the keypad, for example "85.5". Local to this screen.
  String _typed = '';

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  Future<void> _submit(int amountCents) async {
    FocusScope.of(context).unfocus();
    final description = _description.text.trim();
    final ok = await context.read<ChargeProvider>().create(
      amountCents: amountCents,
      description: description.isEmpty ? null : description,
    );
    if (!ok || !mounted) return;
    // "Back" from the QR goes home, not to this form.
    Navigator.pushReplacementNamed(context, Routes.chargeQr);
  }

  @override
  Widget build(BuildContext context) {
    final charge = context.watch<ChargeProvider>();
    final text = Theme.of(context).textTheme;
    final isCreating = charge.status == ChargeStatus.creating;
    final cents = parsePesosToCents(_typed) ?? 0;
    final isTooMuch = cents > ChargeProvider.maxAmountCents;
    final message = isTooMuch
        ? 'El máximo por cobro es '
              '${formatCents(ChargeProvider.maxAmountCents)}.'
        : charge.status == ChargeStatus.error
        ? errorMessage(charge.errorCode!)
        : null;

    return PopScope(
      // Leaving while the charge is being created ignores the late answer.
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) context.read<ChargeProvider>().clear();
      },
      child: Scaffold(
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 56, 24, 32),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: constraints.maxHeight - 56 - 32,
                ),
                child: IntrinsicHeight(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Transform.translate(
                        offset: const Offset(-10, 0),
                        child: IconButton(
                          tooltip: 'Volver al inicio',
                          onPressed: () => Navigator.maybePop(context),
                          constraints: const BoxConstraints.tightFor(
                            width: 44,
                            height: 44,
                          ),
                          icon: const AppIcon(
                            AppIcons.back,
                            color: AppColors.ink,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text('¿Cuánto vas a cobrar?', style: text.headlineMedium),
                      const SizedBox(height: 24),
                      Semantics(
                        liveRegion: true,
                        // Shrinks instead of wrapping if the text is too wide.
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            displayAmount(_typed),
                            style: text.displayLarge,
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      AppTextField(
                        label: 'Concepto (opcional)',
                        controller: _description,
                        enabled: !isCreating,
                        maxLength: 140,
                        textInputAction: TextInputAction.done,
                      ),
                      if (message != null) ...[
                        const SizedBox(height: 12),
                        Semantics(
                          liveRegion: true,
                          child: Text(message, style: text.labelLarge),
                        ),
                      ],
                      const Spacer(),
                      const SizedBox(height: 20),
                      _Keypad(
                        onKey: isCreating
                            ? null
                            : (key) =>
                                  setState(() => _typed = typeKey(_typed, key)),
                      ),
                      const SizedBox(height: 20),
                      PrimaryButton(
                        label: 'Generar código QR',
                        isLoading: isCreating,
                        onPressed: cents == 0 || isTooMuch
                            ? null
                            : () => _submit(cents),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const _point = '.';
const _backspace = 'back';

/// The text after pressing [key] (a digit, "." or "back"). Allows up to 5
/// digits and 2 decimals, so it is always readable by [parsePesosToCents].
String typeKey(String typed, String key) {
  if (key == _backspace) {
    return typed.isEmpty ? typed : typed.substring(0, typed.length - 1);
  }
  final hasPoint = typed.contains(_point);
  if (key == _point) {
    if (hasPoint) return typed;
    return typed.isEmpty ? '0.' : '$typed.';
  }
  if (hasPoint) {
    return typed.split(_point)[1].length >= 2 ? typed : typed + key;
  }
  if (typed == '0') return key; // no leading zeros
  return typed.length >= 5 ? typed : typed + key;
}

/// What is shown while typing: "1234.5" -> "$1,234.5".
String displayAmount(String typed) {
  final parts = typed.split(_point);
  final whole = parts[0].isEmpty ? '0' : parts[0];
  // formatCents adds the commas; its ".00" is replaced by what was typed.
  final pesos = formatCents(int.parse(whole) * 100).split(_point)[0];
  return parts.length == 2 ? '$pesos.${parts[1]}' : pesos;
}

class _Keypad extends StatelessWidget {
  const _Keypad({required this.onKey});

  static const _rows = [
    ['1', '2', '3'],
    ['4', '5', '6'],
    ['7', '8', '9'],
    [_point, '0', _backspace],
  ];

  /// Null disables the keys.
  final ValueChanged<String>? onKey;

  @override
  Widget build(BuildContext context) {
    return Column(
      spacing: 8,
      children: [
        for (final row in _rows)
          Row(
            spacing: 8,
            children: [
              for (final key in row)
                Expanded(
                  child: _Key(
                    value: key,
                    onPressed: onKey == null ? null : () => onKey!(key),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class _Key extends StatefulWidget {
  const _Key({required this.value, required this.onPressed});

  final String value;
  final VoidCallback? onPressed;

  @override
  State<_Key> createState() => _KeyState();
}

class _KeyState extends State<_Key> {
  static const _pressedColor = Color(0xFFDDE1E7); // from the design

  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final semanticLabel = switch (widget.value) {
      _backspace => 'Borrar',
      _point => 'Punto decimal',
      _ => widget.value,
    };

    return AnimatedScale(
      scale: _isPressed && !reduceMotion ? 0.96 : 1,
      duration: const Duration(milliseconds: 120),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.button),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onPressed,
          onHighlightChanged: (value) => setState(() => _isPressed = value),
          highlightColor: _pressedColor,
          splashFactory: NoSplash.splashFactory,
          child: Semantics(
            button: true,
            label: semanticLabel,
            excludeSemantics: true,
            child: SizedBox(
              height: 60,
              child: Center(
                child: widget.value == _backspace
                    ? const AppIcon(AppIcons.backspace, color: AppColors.ink)
                    : Text(
                        widget.value,
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(
                              fontWeight: FontWeight.w500,
                              letterSpacing: 0,
                            ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
