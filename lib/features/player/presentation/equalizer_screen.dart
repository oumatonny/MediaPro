import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../application/audio_engine.dart';

/// Android system equalizer attached to the music player.
///
/// The bands come from the device's audio effect, so their number and
/// range differ between phones. Some devices have no equalizer; then the
/// entry point is hidden and this screen explains why if reached.
class EqualizerScreen extends ConsumerStatefulWidget {
  const EqualizerScreen({super.key});

  static const path = '/equalizer';

  @override
  ConsumerState<EqualizerScreen> createState() => _EqualizerScreenState();
}

class _EqualizerScreenState extends ConsumerState<EqualizerScreen> {
  late final AndroidEqualizer? _eq = ref.read(audioEngineProvider).equalizer;
  late final Future<AndroidEqualizerParameters?> _params = _load();

  Future<AndroidEqualizerParameters?> _load() async {
    final eq = _eq;
    if (eq == null) return null;
    try {
      return await eq.parameters.timeout(const Duration(seconds: 3));
    } on Object {
      return null;
    }
  }

  String _hz(double hz) => hz >= 1000
      ? '${(hz / 1000).toStringAsFixed(hz >= 10000 ? 0 : 1)} kHz'
      : '${hz.round()} Hz';

  @override
  Widget build(BuildContext context) {
    final eq = _eq;
    final palette = AppPalette.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Equalizer'),
        actions: [
          if (eq != null)
            StreamBuilder<bool>(
              stream: eq.enabledStream,
              initialData: eq.enabled,
              builder: (context, snap) => Switch(
                value: snap.data ?? false,
                onChanged: (v) => unawaited(eq.setEnabled(v)),
              ),
            ),
        ],
      ),
      body: FutureBuilder<AndroidEqualizerParameters?>(
        future: _params,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final params = snap.data;
          if (eq == null || params == null || params.bands.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(AppSpacing.xl),
                child: Text(
                  'This device has no equalizer available, or nothing has '
                  'been played yet. Start a song and try again.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return StreamBuilder<bool>(
            stream: eq.enabledStream,
            initialData: eq.enabled,
            builder: (context, enabled) {
              final on = enabled.data ?? false;
              return ListView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                children: [
                  Text(
                    on
                        ? 'Drag a band to boost or cut it.'
                        : 'Turn the equalizer on to change the sound.',
                    style: TextStyle(color: palette.textSecondary),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  for (final band in params.bands)
                    StreamBuilder<double>(
                      stream: band.gainStream,
                      initialData: band.gain,
                      builder: (context, gain) {
                        final g = (gain.data ?? 0).clamp(
                          params.minDecibels,
                          params.maxDecibels,
                        );
                        return Row(
                          children: [
                            SizedBox(
                              width: 64,
                              child: Text(_hz(band.centerFrequency)),
                            ),
                            Expanded(
                              child: Slider(
                                value: g,
                                min: params.minDecibels,
                                max: params.maxDecibels,
                                onChanged: on
                                    ? (v) => unawaited(band.setGain(v))
                                    : null,
                                semanticFormatterCallback: (v) =>
                                    '${_hz(band.centerFrequency)}: '
                                    '${v.toStringAsFixed(1)} decibels',
                              ),
                            ),
                            SizedBox(
                              width: 56,
                              child: Text(
                                '${g >= 0 ? '+' : ''}${g.toStringAsFixed(1)} dB',
                                textAlign: TextAlign.end,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  const SizedBox(height: AppSpacing.md),
                  OutlinedButton.icon(
                    onPressed: on
                        ? () {
                            for (final b in params.bands) {
                              unawaited(b.setGain(0));
                            }
                          }
                        : null,
                    icon: const Icon(Icons.restart_alt_rounded),
                    label: const Text('Reset to flat'),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
