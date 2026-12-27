import 'notification_sound_stub.dart'
    if (dart.library.js_interop) 'notification_sound_web.dart';

/// Plays a gentle industrial chime when actionable notifications arrive.
/// Safely respects browser autoplay policies and mute preference.
class NotificationSound {
  const NotificationSound._();

  static bool muted = false;

  /// Call once from a user gesture (tap/click) to unlock browser Web Audio.
  static void unlockAudio() => unlockWebAudio();

  /// Play a short alert chime (urgent = two-tone higher chime).
  static void play({bool critical = false}) {
    if (muted) return;
    playWebChime(critical: critical);
  }
}
