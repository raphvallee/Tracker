import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart'
    show HapticFeedback, OptionalMethodChannel;

/// What the phone lets the hand feel, named by what happened, so the same
/// thing feels the same everywhere. A plain button, a page opening and typing
/// stay silent. The phone's own settings turn touch feedback off.
abstract final class Haptics {
  /// `MainActivity.kt` plays [success] and [error] on Android: Flutter's own
  /// do nothing before Android 11.
  static const _android = OptionalMethodChannel('tracker/haptics');

  /// One step along something: a value stepped, the next segment, point,
  /// tab or place under the finger. Only when it changed.
  static void tick() => unawaited(HapticFeedback.selectionClick());

  /// A firmer [tick], on a round value.
  static void roundTick() => unawaited(HapticFeedback.lightImpact());

  /// Something let go lands in its place.
  static void drop() => unawaited(HapticFeedback.lightImpact());

  /// Something takes hold: a row lifted, a swipe or a drag past the point
  /// where letting go acts, a clock started or stopped.
  static void grab() => unawaited(HapticFeedback.mediumImpact());

  /// It worked, and it matters: a set logged, a workout saved.
  static void success() => unawaited(
    defaultTargetPlatform == TargetPlatform.android
        ? _android.invokeMethod<void>('success')
        : HapticFeedback.successNotification(),
  );

  /// A set beat the best ever: one heavy thud, a plate set down, in place of
  /// [success].
  static void record() => unawaited(HapticFeedback.heavyImpact());

  /// It did not go through: a set that cannot be logged as typed. One told in
  /// a toast is a `showFailureToast`, which plays this itself.
  static void error() => unawaited(
    defaultTargetPlatform == TargetPlatform.android
        ? _android.invokeMethod<void>('error')
        : HapticFeedback.errorNotification(),
  );

  /// Calls for attention when nothing was touched: a timer that ran out.
  static void alarm() => unawaited(HapticFeedback.vibrate());
}
