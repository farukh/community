import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/network/api_config.dart';
import 'shuttle_tracking_demo_source.dart';

/// Never enable the demonstration from a URL, override, or runtime setting.
/// Only explicitly compiled staging builds may show it.
const shuttleTrackingDemoEnabled = ApiConfig.buildEnvironment == 'staging';

class ShuttleTrackingDemo extends StatelessWidget {
  const ShuttleTrackingDemo({super.key});

  @override
  Widget build(BuildContext context) {
    if (!shuttleTrackingDemoEnabled) return const SizedBox.shrink();
    return const Card(
      child: ExpansionTile(
        leading: Icon(Icons.directions_bus_outlined),
        title: Text('Shuttle tracking demo'),
        subtitle: Text('Simulation only · Not live'),
        children: [_DemoSession()],
      ),
    );
  }
}

class _DemoSession extends StatefulWidget {
  const _DemoSession();

  @override
  State<_DemoSession> createState() => _DemoSessionState();
}

class _DemoSessionState extends State<_DemoSession> {
  final _source = ShuttleDemoSource();
  final _elapsed = Stopwatch()..start();
  final _epoch = DateTime.utc(2026, 1, 1);
  Duration _advance = Duration.zero;
  Timer? _timer;
  bool _operatorView = false;

  DateTime get _now => _epoch.add(_elapsed.elapsed).add(_advance);

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _source.running) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _elapsed.stop();
    super.dispose();
  }

  Widget _controls() {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton.icon(
          onPressed: _source.running
              ? null
              : () => setState(() => _source.start(_now)),
          icon: const Icon(Icons.play_arrow),
          label: const Text('Start demo'),
        ),
        OutlinedButton.icon(
          onPressed: !_source.running
              ? null
              : () => setState(_source.stop),
          icon: const Icon(Icons.stop),
          label: const Text('Stop demo'),
        ),
        OutlinedButton(
          onPressed: !_source.running || _source.weakSignal
              ? null
              : () => setState(() {
                  _source.loseSignal(_now);
                  _advance += const Duration(seconds: 30);
                }),
          child: const Text('Simulate weak signal'),
        ),
        OutlinedButton(
          onPressed: !_source.running || !_source.weakSignal
              ? null
              : () => setState(() => _advance += const Duration(seconds: 30)),
          child: const Text('Advance demo 30s'),
        ),
        OutlinedButton(
          onPressed: !_source.running || !_source.weakSignal
              ? null
              : () => setState(() => _source.restoreSignal(_now)),
          child: const Text('Restore signal'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = _now;
    final state = _source.snapshot(now);
    final lastUpdate = state.lastUpdate;
    final age = lastUpdate == null ? 0 : now.difference(lastUpdate).inSeconds;
    final message = switch (state.signal) {
      ShuttleSignal.stopped => 'Tracking stopped · No simulated shuttle',
      ShuttleSignal.fresh => 'Simulated position · Updated ${age}s ago',
      ShuttleSignal.stale => 'Weak signal · Last seen ${age}s ago',
      ShuttleSignal.expired => 'Signal lost · No current position',
    };
    final colors = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Illustrative route only. Not GPS, an official route, or an ETA. '
            'No location permission or driver account is used.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Resident view'),
                selected: !_operatorView,
                onSelected: (_) => setState(() => _operatorView = false),
              ),
              ChoiceChip(
                label: const Text('Operator demo'),
                selected: _operatorView,
                onSelected: (_) => setState(() => _operatorView = true),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(message, style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                _SampleRoute(state: state),
                if (!_operatorView)
                  const Text('Sample resident near Lilly · Nearest sample stop: Lilly'),
                if (_operatorView)
                  const Text('Operator preview only. Real tracking requires an approved operator and vehicle.'),
              ],
            ),
          ),
          if (_operatorView) ...[
            const SizedBox(height: 12),
            _controls(),
          ] else if (!_source.running) ...[
            const SizedBox(height: 8),
            const Text('Open Operator demo to start the simulation.'),
          ],
        ],
      ),
    );
  }
}

class _SampleRoute extends StatelessWidget {
  const _SampleRoute({required this.state});
  final ShuttleTrackingSnapshot state;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      children: [
        SizedBox(
          height: 58,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final offset = state.position;
              final span = (width - 48).clamp(0.0, width).toDouble();
              return Stack(
                children: [
                  Positioned(
                    left: 24, right: 24, top: 28,
                    child: Container(height: 4, color: colors.outlineVariant),
                  ),
                  for (final point in [0.0, 0.5, 1.0])
                    Positioned(
                      left: 18 + span * point, top: 24,
                      child: Icon(Icons.circle, size: 12, color: colors.primary),
                    ),
                  // Offset is entirely from the synthetic source.
                  if (offset != null)
                    Positioned(
                      left: 10 + span * offset, top: 7,
                      child: Tooltip(
                        message: state.signal == ShuttleSignal.stale
                            ? 'Last simulated position'
                            : 'Simulated shuttle',
                        child: Icon(
                          Icons.directions_bus_filled,
                          key: const ValueKey('demo-shuttle-pin'),
                          size: 28,
                          color: state.signal == ShuttleSignal.stale
                              ? colors.outline
                              : colors.primary,
                        ),
                      ),
                    ),
                  Positioned(
                    left: 18 + span * 0.5, top: 40,
                    child: Icon(Icons.person_pin_circle, size: 14, color: colors.tertiary),
                  ),
                ],
              );
            },
          ),
        ),
        const Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(child: Text('Main Gate', textAlign: TextAlign.start)),
            Expanded(child: Text('Lilly', textAlign: TextAlign.center)),
            Expanded(child: Text('Oleander', textAlign: TextAlign.end)),
          ],
        ),
      ],
    );
  }
}
