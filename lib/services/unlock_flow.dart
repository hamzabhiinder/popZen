import 'package:flutter/material.dart';

import 'ads_service.dart';
import 'sound_service.dart';
import 'unlock_service.dart';

/// Shared "watch a rewarded video to unlock X" flow.
/// Returns true if [id] is unlocked afterwards (already was, or just earned).
Future<bool> unlockWithRewardedAd(
  BuildContext context, {
  required String id,
  required String name,
}) async {
  if (UnlockService.instance.isUnlocked(id)) return true;

  final watch = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('Unlock $name?'),
      content: const Text('Watch a short video to unlock this forever.'),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Not now')),
        FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Watch video')),
      ],
    ),
  );
  if (watch != true || !context.mounted) return false;

  final earned = await AdsService.instance.showRewarded();
  if (!context.mounted) return false;
  if (!earned) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Video not available right now. Try again later.')));
    return false;
  }
  await UnlockService.instance.unlock(id);
  SoundService.instance.unlock();
  return true;
}
