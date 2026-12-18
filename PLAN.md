# PopZen — plan

Target audience: **teens and adults (13+)**, not children. This keeps us out of
Google Play Families Policy / COPPA restrictions and allows personalized ads
(much higher eCPM). Do NOT mark the app as child-directed in AdMob or Play Console.

## Games
| Game | Status | Unlock model |
|------|--------|--------------|
| Pop-It | v2 | Swipe-to-pop, musical combo (pentatonic notes rise with combo), particles/rings, timed boards + best times, confetti on clear. 5 boards: Rainbow/Candy free, Heart/Circle/Galaxy via rewarded ad |
| Slime | v2 | Soft-body blob, squelch/snap sounds, glitter (free) + beads (rewarded) add-ins; 1 free color, 3 via rewarded ad |
| Kinetic Sand | v1 | Height-field sandbox: Dig/Pour/Smooth, cohesive sand that holds shape, flying grains; 1 color free, 3 via rewarded ad |
| Cut It | v1 | ASMR slicing: swipe through Soap block, pieces fall/settle with squash; Jelly/Ice/Gold via rewarded ad |

### Game backlog (ideas, in rough priority)
- Bubble Wrap (hold-to-squeeze then crack) · Paint/foam squish · Ice crush · Soap carving · Daily challenge · Sound/theme packs
- Each game should be *video-friendly* (looks good in a 15s screen recording): discovery is the real risk, see research notes below.

## Monetization rules
- Rewarded video: only on explicit user choice (unlocking themes). Main earner.
- Interstitial: only when leaving a game, max once per 3 minutes.
- No banner during gameplay (accidental taps, lower retention). Optionally on home screen.
- No ad on first session's first 2 minutes.

## Before release (TODO)
1. Replace AdMob **test** IDs: app id in `android/app/src/main/AndroidManifest.xml`,
   unit ids in `lib/services/ads_service.dart`.
2. Sounds are synthesized by `tools/gen_sounds.py` (no licence issues). Tweak/re-run it, or replace
   `assets/sounds/*.wav` with recorded ASMR-quality samples for a more premium feel.
3. App icon + splash, real package id (currently `com.popzen.popzen`).
4. Privacy policy URL, Play Data Safety form, UMP consent (GDPR) via `google_mobile_ads`.
5. Release signing config.
6. Check name "PopZen" is free on Play Store and not trademarked.

## Validation
Launch Pop-It only, watch 2-3 weeks of data: D1/D7 retention, ARPDAU, install country mix.
Then decide whether to build the other games or clone the format.

## Market research (Dec 2026, Play Store, US)
- Pop-it/slime: Super Slime Simulator 100M+, Fidget Toys Trading 100M+, Pop It Antistress 10M+, Slime Art 10M+.
- New entrants with similar feature sets sit at 100-1K downloads after ~6 weeks (e.g. "Pop It: Fidget Bubble Popper" 100+, SlimeLab 1K+).
  => Quality alone does not get discovered. Plan distribution: ASO (keyword in title), 15s TikTok/Shorts clips of each game, update cadence.
