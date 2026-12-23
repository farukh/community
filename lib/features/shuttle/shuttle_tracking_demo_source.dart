/// Read-only presentation contract for shuttle position sources.
/// Positions are normalized route offsets, not GPS or device coordinates.
/// A future real source must separately enforce operator/vehicle authorization.
abstract interface class ShuttleTrackingSource {
  ShuttleTrackingSnapshot snapshot(DateTime now);
}

enum ShuttleSignal { stopped, fresh, stale, expired }

class ShuttleTrackingSnapshot {
  const ShuttleTrackingSnapshot({
    required this.signal,
    this.position,
    this.lastUpdate,
  });

  final ShuttleSignal signal;
  final double? position;
  final DateTime? lastUpdate;
}

/// Local-only synthetic source. Nothing is sent to the server or saved.
/// Ten-second updates and freshness policy match the proposed pilot.
class ShuttleDemoSource implements ShuttleTrackingSource {
  static const sampleInterval = Duration(seconds: 10);
  static const staleAfter = Duration(seconds: 30);
  static const expiresAfter = Duration(minutes: 1);

  DateTime? _startedAt;
  DateTime? _lastUpdate;
  bool _weakSignal = false;

  bool get running => _startedAt != null;
  bool get weakSignal => _weakSignal;

  void start(DateTime now) {
    _startedAt = now;
    _lastUpdate = now;
    _weakSignal = false;
  }

  void stop() {
    _startedAt = null;
    _lastUpdate = null;
    _weakSignal = false;
  }

  void loseSignal(DateTime now) {
    if (!running || _weakSignal) return;
    snapshot(now);
    _weakSignal = true;
  }

  void restoreSignal(DateTime now) {
    if (!running || !_weakSignal) return;
    _weakSignal = false;
    _lastUpdate = now;
  }

  @override
  ShuttleTrackingSnapshot snapshot(DateTime now) {
    final started = _startedAt;
    final last = _lastUpdate;
    if (started == null || last == null) {
      return const ShuttleTrackingSnapshot(signal: ShuttleSignal.stopped);
    }
    if (!_weakSignal && now.difference(last) >= sampleInterval) {
      _lastUpdate = now;
    }
    final observedAt = _lastUpdate!;
    final age = now.difference(observedAt);
    final signal = age >= expiresAfter
        ? ShuttleSignal.expired
        : age >= staleAfter
        ? ShuttleSignal.stale
        : ShuttleSignal.fresh;
    // A simulated round trip, interpolated from the last sample.
    final ticks = observedAt.difference(started).inSeconds ~/ 10;
    final cycle = ticks % 20;
    final offset = cycle <= 10 ? cycle / 10 : (20 - cycle) / 10;
    return ShuttleTrackingSnapshot(
      signal: signal,
      position: signal == ShuttleSignal.expired ? null : offset,
      lastUpdate: observedAt,
    );
  }
}
