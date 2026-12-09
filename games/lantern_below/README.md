# Lantern Below

A standalone Node game: explore a forgotten underground garden, recover three
seeds, and return to the sanctuary before your lantern goes dark.

## Run

```sh
cd games/lantern_below
flutter pub get
flutter run -d macos --enable-flutter-gpu
# Or: flutter run -d chrome
```

WASD/arrows move; E gathers seeds, plants them at home, refills the lantern,
and powers the northern sun-lock. Q shutters the lantern, conserving charge
and avoiding moths but letting shades approach. Space spends 8 light on a
repelling flare. M opens the field journal; Escape pauses.

Planted seeds and the opened gate save locally. Carried seeds are at risk:
running out of light returns you home and restores them to their original beds.
Plant all three seeds to complete the first descent.

## Structure

- `assets/first_descent.lua`: handcrafted room layout, seeds, creatures, tuning.
- `lib/expedition.dart`: Node plugin, fixed-step simulation, ECS scene construction.
- `lib/main.dart`: Flutter Scene host, journal, controls, and local persistence.

This first playable uses original procedural geometry and a fixed overhead
camera. It is a short prototype, not the final 10–15 minute expedition. Audio,
controller/touch movement, expanded encounters, and production art are future work.
The game imports only Node's public umbrella API; engine internals remain separate.

## Verify

```sh
flutter analyze
flutter test
flutter build web
```
