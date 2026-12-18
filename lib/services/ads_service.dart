import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

/// Wraps AdMob. Uses Google's TEST ad units — replace with real IDs
/// before release.
///
/// The app targets teens/adults (13+), so child-directed treatment is NOT set.
/// If the store listing ever targets children, this must change.
class AdsService {
  AdsService._();
  static final AdsService instance = AdsService._();

  static const _testRewardedAndroid = 'ca-app-pub-3940256099942544/5224354917';
  static const _testInterstitialAndroid =
      'ca-app-pub-3940256099942544/1033173712';

  /// Minimum gap between interstitials so the app never feels spammy.
  static const _interstitialCooldown = Duration(minutes: 3);

  RewardedAd? _rewarded;
  InterstitialAd? _interstitial;
  DateTime? _lastInterstitial;

  bool get _supported => !kIsWeb && Platform.isAndroid;
  bool get isRewardedReady => _rewarded != null;

  Future<void> init() async {
    if (!_supported) return;
    await MobileAds.instance.initialize();
    _loadRewarded();
    _loadInterstitial();
  }

  void _loadRewarded() {
    RewardedAd.load(
      adUnitId: _testRewardedAndroid,
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) => _rewarded = ad,
        onAdFailedToLoad: (_) => _rewarded = null,
      ),
    );
  }

  void _loadInterstitial() {
    InterstitialAd.load(
      adUnitId: _testInterstitialAndroid,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) => _interstitial = ad,
        onAdFailedToLoad: (_) => _interstitial = null,
      ),
    );
  }

  /// Shows a rewarded ad. Returns true only if the user earned the reward.
  Future<bool> showRewarded() async {
    final ad = _rewarded;
    if (ad == null) {
      _loadRewarded();
      return false;
    }
    _rewarded = null;

    var earned = false;
    final closed = Completer<void>();
    void finish(RewardedAd a) {
      a.dispose();
      _loadRewarded();
      if (!closed.isCompleted) closed.complete();
    }

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: finish,
      onAdFailedToShowFullScreenContent: (a, _) => finish(a),
    );
    await ad.show(onUserEarnedReward: (_, _) => earned = true);
    await closed.future;
    return earned;
  }

  /// Call at natural breaks only (e.g. leaving a game). Throttled.
  void maybeShowInterstitial() {
    final ad = _interstitial;
    if (ad == null) return;
    final last = _lastInterstitial;
    if (last != null &&
        DateTime.now().difference(last) < _interstitialCooldown) {
      return;
    }
    _interstitial = null;
    _lastInterstitial = DateTime.now();
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (a) {
        a.dispose();
        _loadInterstitial();
      },
      onAdFailedToShowFullScreenContent: (a, _) {
        a.dispose();
        _loadInterstitial();
      },
    );
    ad.show();
  }
}
