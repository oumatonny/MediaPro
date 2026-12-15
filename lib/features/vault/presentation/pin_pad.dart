import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../data/vault_lock_service.dart';

/// PIN entry: dots plus a numeric keypad. Calls [onSubmit] when the user
/// confirms, then clears the entered digits.
class PinPad extends StatefulWidget {
  const PinPad({
    super.key,
    required this.onSubmit,
    this.enabled = true,
    this.leadingAction,
  });

  final Future<void> Function(String pin) onSubmit;
  final bool enabled;

  /// Optional key in the bottom-left slot (for example fingerprint).
  final Widget? leadingAction;

  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> {
  String _pin = '';
  bool _submitting = false;

  bool get _active => widget.enabled && !_submitting;

  void _add(String digit) {
    if (!_active || _pin.length >= VaultLockService.maxPinLength) return;
    HapticFeedback.selectionClick();
    setState(() => _pin += digit);
  }

  void _backspace() {
    if (!_active || _pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  Future<void> _submit() async {
    if (!_active || _pin.length < VaultLockService.minPinLength) return;
    final pin = _pin;
    setState(() {
      _submitting = true;
      _pin = '';
    });
    try {
      await widget.onSubmit(pin);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = AppPalette.of(context);
    final canSubmit = _pin.length >= VaultLockService.minPinLength;

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            liveRegion: true,
            label: '${_pin.length} digits entered',
            child: SizedBox(
              height: 24,
              child: _submitting
                  ? const SizedBox.square(
                      dimension: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (
                          var i = 0;
                          i <
                              _pin.length.clamp(
                                VaultLockService.minPinLength,
                                12,
                              );
                          i++
                        )
                          AnimatedContainer(
                            duration: AppDurations.fast,
                            margin: const EdgeInsets.symmetric(horizontal: 5),
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: i < _pin.length
                                  ? theme.colorScheme.primary
                                  : Colors.transparent,
                              border: Border.all(
                                color: i < _pin.length
                                    ? theme.colorScheme.primary
                                    : palette.textSecondary,
                                width: 1.5,
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          for (final row in const [
            ['1', '2', '3'],
            ['4', '5', '6'],
            ['7', '8', '9'],
          ])
            Row(
              children: [
                for (final d in row)
                  _Key(onTap: () => _add(d), label: d, child: Text(d)),
              ],
            ),
          Row(
            children: [
              _Key(
                onTap: _backspace,
                label: 'Delete',
                child: const Icon(Icons.backspace_outlined),
              ),
              _Key(onTap: () => _add('0'), label: '0', child: const Text('0')),
              _Key(
                onTap: canSubmit ? _submit : null,
                label: 'Confirm PIN',
                highlighted: canSubmit,
                child: const Icon(Icons.check_rounded),
              ),
            ],
          ),
          if (widget.leadingAction != null) ...[
            const SizedBox(height: AppSpacing.sm),
            widget.leadingAction!,
          ],
        ],
      ),
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({
    required this.onTap,
    required this.label,
    required this.child,
    this.highlighted = false,
  });

  final VoidCallback? onTap;
  final String label;
  final Widget child;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = AppPalette.of(context);
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Semantics(
          button: true,
          label: label,
          excludeSemantics: true,
          child: Material(
            color: highlighted
                ? theme.colorScheme.primary
                : palette.surfaceElevated,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: onTap,
              child: SizedBox(
                height: 58,
                child: Center(
                  child: DefaultTextStyle.merge(
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                    child: IconTheme.merge(
                      data: IconThemeData(
                        color: highlighted
                            ? theme.colorScheme.onPrimary
                            : (onTap == null
                                  ? palette.textSecondary
                                  : theme.colorScheme.onSurface),
                      ),
                      child: child,
                    ),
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
