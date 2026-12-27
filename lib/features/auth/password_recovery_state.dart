/// Pure-memory Riverpod state for active Supabase password recovery flows.
/// Ensures GoRouter redirects NEVER override an active recovery flow, and
/// guarantees recovery tokens are cleared immediately on completion/exit.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/live/recovery_callback.dart';

class PasswordRecoveryState {
  const PasswordRecoveryState({
    this.isActive = false,
    this.callback = RecoveryCallbackData.none,
  });

  final bool isActive;
  final RecoveryCallbackData callback;

  PasswordRecoveryState copyWith({
    bool? isActive,
    RecoveryCallbackData? callback,
  }) =>
      PasswordRecoveryState(
        isActive: isActive ?? this.isActive,
        callback: callback ?? this.callback,
      );
}

/// Overridden in `main.dart` with the result of `captureAndScrubRecoveryCallback()`.
final initialRecoveryCallbackProvider = Provider<RecoveryCallbackData>(
  (ref) => RecoveryCallbackData.none,
);

class PasswordRecoveryController extends Notifier<PasswordRecoveryState> {
  @override
  PasswordRecoveryState build() {
    final initial = ref.watch(initialRecoveryCallbackProvider);
    return PasswordRecoveryState(
      isActive: initial.hasRecoveryIntent,
      callback: initial,
    );
  }

  /// Clears all in-memory recovery tokens and releases the GoRouter recovery lock.
  void clear() {
    state = const PasswordRecoveryState(
      isActive: false,
      callback: RecoveryCallbackData.none,
    );
  }
}

final passwordRecoveryProvider =
    NotifierProvider<PasswordRecoveryController, PasswordRecoveryState>(
  PasswordRecoveryController.new,
);
