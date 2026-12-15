import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_dialogs.dart';
import '../../../core/widgets/state_message.dart';
import '../data/vault_lock_service.dart';
import 'pin_pad.dart';
import 'vault_session.dart';

/// Private Vault (design.md §4.8): locked with a PIN and, optionally, the
/// user's fingerprint.
///
/// This phase implements the lock. Importing and encrypting files is the
/// next vault step; until then the unlocked vault says so plainly.
class VaultScreen extends ConsumerWidget {
  const VaultScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(vaultSessionProvider);
    final unlocked = session.state == VaultLockState.unlocked;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Private'),
        actions: [
          if (unlocked)
            IconButton(
              tooltip: 'Lock vault',
              icon: const Icon(Icons.lock_outline_rounded),
              onPressed: ref.read(vaultSessionProvider.notifier).lock,
            ),
        ],
      ),
      body: switch (session.state) {
        VaultLockState.loading => const Center(
          child: CircularProgressIndicator(),
        ),
        VaultLockState.setupRequired => const _SetupView(),
        VaultLockState.locked => const _LockedView(),
        VaultLockState.unlocked => Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => ref.read(vaultSessionProvider.notifier).touch(),
          child: const _VaultHome(),
        ),
      },
    );
  }
}

// ----------------------------------------------------------------- Setup

class _SetupView extends ConsumerStatefulWidget {
  const _SetupView();

  @override
  ConsumerState<_SetupView> createState() => _SetupViewState();
}

enum _SetupStep { intro, enter, confirm }

class _SetupViewState extends ConsumerState<_SetupView> {
  _SetupStep _step = _SetupStep.intro;
  String? _first;
  String? _error;

  Future<void> _onPin(String pin) async {
    if (_step == _SetupStep.enter) {
      setState(() {
        _first = pin;
        _error = null;
        _step = _SetupStep.confirm;
      });
      return;
    }
    if (pin != _first) {
      setState(() {
        _first = null;
        _error = "PINs didn't match. Enter a new PIN.";
        _step = _SetupStep.enter;
      });
      return;
    }
    final controller = ref.read(vaultSessionProvider.notifier);
    await controller.createPin(pin);
    final session = ref.read(vaultSessionProvider);
    if (!mounted || !session.biometricAvailable) return;
    final useFinger = await showConfirmDialog(
      context,
      title: 'Use your fingerprint?',
      message:
          'Unlock the vault with your fingerprint. Your PIN will still work '
          'and is needed if your fingerprint is not recognised.',
      confirmLabel: 'Use fingerprint',
      cancelLabel: 'Not now',
    );
    if (useFinger) await controller.setBiometricEnabled(true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = AppPalette.of(context);

    if (_step == _SetupStep.intro) {
      return ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          const SizedBox(height: AppSpacing.md),
          Center(
            child: IconBadge(
              icon: Icons.shield_outlined,
              color: theme.colorScheme.secondary,
              size: 88,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Protect your Private Vault',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Set a PIN to lock the vault. You can also unlock it with your '
            'fingerprint.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: palette.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          AppCard(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.warning_amber_rounded, color: palette.warning),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(
                    "Remember your PIN. There's no online recovery: if you "
                    'forget it and your fingerprint is unavailable, the only '
                    'option is to reset the vault, which erases what is in '
                    'it.',
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          FilledButton.icon(
            onPressed: () => setState(() => _step = _SetupStep.enter),
            icon: const Icon(Icons.pin_outlined),
            label: const Text('Set PIN'),
          ),
        ],
      );
    }

    final confirming = _step == _SetupStep.confirm;
    return _PinLayout(
      title: confirming ? 'Confirm your PIN' : 'Create a PIN',
      subtitle: confirming
          ? 'Enter the same PIN again.'
          : 'Use ${VaultLockService.minPinLength} to '
                '${VaultLockService.maxPinLength} digits. Avoid easy PINs '
                'like 1234 or your birth year.',
      error: _error,
      pad: PinPad(key: ValueKey(_step), onSubmit: _onPin),
      footer: TextButton(
        onPressed: () => setState(() {
          _step = _SetupStep.intro;
          _first = null;
          _error = null;
        }),
        child: const Text('Cancel'),
      ),
    );
  }
}

// ---------------------------------------------------------------- Locked

class _LockedView extends ConsumerStatefulWidget {
  const _LockedView();

  @override
  ConsumerState<_LockedView> createState() => _LockedViewState();
}

class _LockedViewState extends ConsumerState<_LockedView> {
  String? _error;
  bool _keyLost = false;
  Duration _lockout = Duration.zero;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final remaining = await ref
          .read(vaultLockServiceProvider)
          .lockoutRemaining();
      if (!mounted) return;
      if (remaining > Duration.zero) {
        _startLockout(remaining);
      } else {
        unawaited(_tryBiometric());
      }
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _tryBiometric() async {
    if (!ref.read(vaultSessionProvider).canUseBiometric) return;
    await ref.read(vaultSessionProvider.notifier).unlockWithBiometric();
  }

  void _startLockout(Duration duration) {
    _ticker?.cancel();
    setState(() => _lockout = duration);
    _ticker = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      final next = _lockout - const Duration(seconds: 1);
      setState(() => _lockout = next.isNegative ? Duration.zero : next);
      if (_lockout == Duration.zero) t.cancel();
    });
  }

  Future<void> _onPin(String pin) async {
    final check = await ref
        .read(vaultSessionProvider.notifier)
        .unlockWithPin(pin);
    if (!mounted || check.ok) return;
    if (check.keyLost) {
      setState(() => _keyLost = true);
      return;
    }
    setState(() {
      _error = check.lockout > Duration.zero
          ? 'Too many wrong attempts.'
          : 'Wrong PIN. Try again.';
    });
    if (check.lockout > Duration.zero) _startLockout(check.lockout);
  }

  Future<void> _forgot() async {
    final reset = await showConfirmDialog(
      context,
      title: 'Reset the vault?',
      message:
          'Your PIN cannot be recovered. Resetting removes the PIN and '
          'fingerprint unlock and permanently erases everything stored in '
          'the vault. This cannot be undone.',
      confirmLabel: 'Erase and reset',
      destructive: true,
    );
    if (reset) await ref.read(vaultSessionProvider.notifier).resetVault();
  }

  String _format(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return m > 0 ? '$m min ${s.toString().padLeft(2, '0')} s' : '$s s';
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(vaultSessionProvider);
    final lockedOut = _lockout > Duration.zero;

    if (_keyLost) {
      return StateMessage(
        kind: StateKind.error,
        icon: Icons.key_off_outlined,
        title: "This vault can't be unlocked on this phone",
        message:
            'The security key that protects the PIN is missing, for example '
            'after moving app data to another phone. Reset the vault to set '
            'it up again.',
        primaryAction: StateAction(
          label: 'Reset vault',
          icon: Icons.restart_alt,
          onPressed: _forgot,
        ),
      );
    }

    return _PinLayout(
      title: 'Enter your PIN',
      subtitle: lockedOut
          ? 'Try again in ${_format(_lockout)}.'
          : 'The Private Vault is locked.',
      error: _error,
      pad: PinPad(
        enabled: !lockedOut,
        onSubmit: _onPin,
        leadingAction: session.canUseBiometric
            ? OutlinedButton.icon(
                onPressed: lockedOut ? null : _tryBiometric,
                icon: const Icon(Icons.fingerprint),
                label: const Text('Use fingerprint'),
              )
            : null,
      ),
      footer: TextButton(onPressed: _forgot, child: const Text('Forgot PIN?')),
    );
  }
}

class _PinLayout extends StatelessWidget {
  const _PinLayout({
    required this.title,
    required this.subtitle,
    required this.pad,
    this.error,
    this.footer,
  });

  final String title;
  final String subtitle;
  final String? error;
  final Widget pad;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          children: [
            Icon(
              Icons.lock_rounded,
              size: 40,
              color: theme.colorScheme.secondary,
            ),
            const SizedBox(height: AppSpacing.sm),
            Semantics(
              header: true,
              child: Text(title, style: theme.textTheme.titleLarge),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: AppPalette.of(context).textSecondary,
              ),
            ),
            SizedBox(
              height: 32,
              child: error == null
                  ? null
                  : Center(
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          error!,
                          style: TextStyle(color: theme.colorScheme.error),
                        ),
                      ),
                    ),
            ),
            pad,
            ?footer,
          ],
        ),
      ),
    );
  }
}

// -------------------------------------------------------------- Unlocked

class _VaultHome extends ConsumerWidget {
  const _VaultHome();

  Future<void> _changePin(BuildContext context) async {
    final changed = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => const _ChangePinPage()));
    if (changed == true && context.mounted) {
      showAppSnackBar(context, 'PIN changed.');
    }
  }

  Future<void> _reset(BuildContext context, WidgetRef ref) async {
    final reset = await showConfirmDialog(
      context,
      title: 'Reset the vault?',
      message:
          'This removes your PIN and fingerprint unlock and permanently '
          'erases everything stored in the vault. This cannot be undone.',
      confirmLabel: 'Erase and reset',
      destructive: true,
    );
    if (reset) await ref.read(vaultSessionProvider.notifier).resetVault();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final palette = AppPalette.of(context);
    final session = ref.watch(vaultSessionProvider);
    final controller = ref.read(vaultSessionProvider.notifier);

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.xl,
      ),
      children: [
        AppCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconBadge(
                icon: Icons.lock_open_rounded,
                color: theme.colorScheme.secondary,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Vault unlocked', style: theme.textTheme.titleMedium),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Locks when you leave this tab, switch apps or after '
                      '${VaultSessionController.idleTimeout.inMinutes} '
                      'minutes without activity. Screenshots are blocked '
                      'while it is open.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: palette.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SectionHeader(title: 'Files'),
        AppCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconBadge(
                icon: Icons.inventory_2_outlined,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Text(
                  'Importing files is not available yet. It will arrive with '
                  'encrypted storage, so files you add are encrypted on '
                  'this phone, not just hidden.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: palette.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SectionHeader(title: 'Security'),
        AppCard(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.pin_outlined),
                title: const Text('Change PIN'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _changePin(context),
              ),
              if (session.biometricAvailable)
                SwitchListTile(
                  secondary: const Icon(Icons.fingerprint),
                  title: const Text('Unlock with fingerprint'),
                  value: session.biometricEnabled,
                  onChanged: (v) async {
                    final ok = await controller.setBiometricEnabled(v);
                    if (!ok && context.mounted) {
                      showAppSnackBar(context, 'Fingerprint not confirmed.');
                    }
                  },
                )
              else
                const ListTile(
                  leading: Icon(Icons.fingerprint),
                  title: Text('Fingerprint unlock unavailable'),
                  subtitle: Text(
                    'Add a fingerprint in Android settings to use it here.',
                  ),
                ),
              ListTile(
                leading: Icon(
                  Icons.delete_forever_outlined,
                  color: theme.colorScheme.error,
                ),
                title: Text(
                  'Reset vault',
                  style: TextStyle(color: theme.colorScheme.error),
                ),
                onTap: () => _reset(context, ref),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ChangePinPage extends ConsumerStatefulWidget {
  const _ChangePinPage();

  @override
  ConsumerState<_ChangePinPage> createState() => _ChangePinPageState();
}

enum _ChangeStep { current, next, confirm }

class _ChangePinPageState extends ConsumerState<_ChangePinPage> {
  _ChangeStep _step = _ChangeStep.current;
  String? _current;
  String? _next;
  String? _error;

  Future<void> _onPin(String pin) async {
    final controller = ref.read(vaultSessionProvider.notifier);
    controller.touch();
    switch (_step) {
      case _ChangeStep.current:
        final check = await ref.read(vaultLockServiceProvider).verifyPin(pin);
        if (!mounted) return;
        if (!check.ok) {
          setState(
            () => _error = check.lockout > Duration.zero
                ? 'Too many wrong attempts. Try again later.'
                : 'Wrong PIN.',
          );
          return;
        }
        setState(() {
          _current = pin;
          _error = null;
          _step = _ChangeStep.next;
        });
      case _ChangeStep.next:
        setState(() {
          _next = pin;
          _step = _ChangeStep.confirm;
        });
      case _ChangeStep.confirm:
        if (pin != _next) {
          setState(() {
            _error = "PINs didn't match. Enter a new PIN.";
            _step = _ChangeStep.next;
          });
          return;
        }
        final check = await controller.changePin(_current!, pin);
        if (mounted) Navigator.of(context).pop(check.ok);
    }
  }

  @override
  Widget build(BuildContext context) {
    final (title, subtitle) = switch (_step) {
      _ChangeStep.current => ('Current PIN', 'Enter your current PIN.'),
      _ChangeStep.next => (
        'New PIN',
        'Use ${VaultLockService.minPinLength} to '
            '${VaultLockService.maxPinLength} digits.',
      ),
      _ChangeStep.confirm => ('Confirm new PIN', 'Enter the new PIN again.'),
    };
    // If the vault locks while this page is open, close it.
    ref.listen(vaultSessionProvider.select((s) => s.state), (_, state) {
      if (state != VaultLockState.unlocked) Navigator.of(context).pop(false);
    });
    return Scaffold(
      appBar: AppBar(title: const Text('Change PIN')),
      body: _PinLayout(
        title: title,
        subtitle: subtitle,
        error: _error,
        pad: PinPad(key: ValueKey(_step), onSubmit: _onPin),
      ),
    );
  }
}
