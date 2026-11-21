import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether the app's figures can be seen in a lifecycle state.
///
/// `inactive` counts as visible. On the desktop targets it is the state of
/// a window that has lost focus but is still on screen — a dashboard on a
/// second monitor — and on mobile it is the short step between `resumed`
/// and `hidden`, which ends in `hidden` when the app really leaves the
/// screen. `hidden`, `paused` and `detached` mean nobody can see a figure.
extension AppLifecycleVisibility on AppLifecycleState {
  bool get showsContent => switch (this) {
    AppLifecycleState.resumed || AppLifecycleState.inactive => true,
    AppLifecycleState.hidden ||
    AppLifecycleState.paused ||
    AppLifecycleState.detached => false,
  };
}

/// The app's lifecycle state, as Flutter reports it to an
/// [AppLifecycleListener].
///
/// Starts from the binding's current state; before the platform has
/// reported one, the app is taken to be in the foreground — it is being
/// built, so it is about to be seen.
final appLifecycleProvider =
    NotifierProvider<AppLifecycleNotifier, AppLifecycleState>(
      AppLifecycleNotifier.new,
    );

class AppLifecycleNotifier extends Notifier<AppLifecycleState> {
  @override
  AppLifecycleState build() {
    final listener = AppLifecycleListener(
      onStateChange: (next) => state = next,
    );
    ref.onDispose(listener.dispose);
    return WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed;
  }
}
