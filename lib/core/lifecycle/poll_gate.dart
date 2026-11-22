import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_lifecycle.dart';

/// Holds a polling provider's next request while nobody can see the
/// reading, and lets it through once when someone can again (#133).
///
/// Nobody can see the reading when either is true:
///
/// - **The app is out of sight** — [appLifecycleProvider] is `hidden`,
///   `paused` or `detached`. The gate listens to the lifecycle itself
///   rather than muting the widget tree: Flutter stops scheduling frames
///   once the app is `hidden`, so a widget that rebuilt on the lifecycle
///   would not rebuild until the app was back.
/// - **Every listener is paused** — the provider's section is an offstage
///   branch of `StatefulShellRoute.indexedStack`, which wraps it in a
///   disabled `TickerMode`, and a Riverpod 3 `Consumer` under a disabled
///   `TickerMode` pauses its subscriptions. Riverpod reports that through
///   `Ref.isPaused` and `ref.onResume`.
///
/// A provider creates one gate in its body and routes its timer through
/// [whenVisible]. A request that comes due while the gate is closed is
/// remembered, not repeated: however many intervals pass, reopening the
/// gate runs it once, and a gate that reopens before anything came due
/// runs nothing — the pending timer simply fires on time.
class PollGate {
  PollGate(this._ref) {
    _ref
      ..listen(appLifecycleProvider, (_, _) => _release())
      ..onResume(_release)
      ..onDispose(() {
        _disposed = true;
        _pending = null;
      });
  }

  final Ref _ref;
  var _disposed = false;
  void Function()? _pending;

  /// Whether a request made now would be seen.
  ///
  /// `Ref.isPaused` rather than a flag kept from `onCancel`: a gate built
  /// while its provider is already paused gets no `onCancel`, and would
  /// otherwise take itself to be open.
  bool get isOpen =>
      !_ref.isPaused && _ref.read(appLifecycleProvider).showsContent;

  /// Runs [request] now if the gate is open; otherwise keeps it — replacing
  /// any request kept before — until the gate opens.
  void whenVisible(void Function() request) {
    if (isOpen) {
      request();
    } else {
      _pending = request;
    }
  }

  /// Checks the gate on the next microtask rather than in the callback that
  /// may have opened it: Riverpod forbids using a `Ref` inside `onResume`,
  /// and a resume arrives while the widget tree is updating its
  /// `TickerMode`, which is no moment to invalidate or fetch.
  void _release() {
    if (_pending == null) return;
    scheduleMicrotask(() {
      final request = _pending;
      if (request == null || _disposed || !isOpen) return;
      _pending = null;
      request();
    });
  }
}
