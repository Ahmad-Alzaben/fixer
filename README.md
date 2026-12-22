# Fixer

<img src="docs/icon/fixer-icon-1024.png" width="96" alt="Fixer icon">

Split a shared bill fairly. Each person enters their items; service fee, delivery fee and discount are shared in proportion to what each person ordered, and the per-person amounts always add up exactly to the bill total.

Flutter app, Android first (iOS-ready structure). Dark, cyberpunk-inspired theme with selectable accent colors. Works offline.

<p>
  <img src="docs/screenshots/split-entry.png" width="240" alt="Bill entry">
  <img src="docs/screenshots/results.png" width="240" alt="Results">
  <img src="docs/screenshots/settings-accent.png" width="240" alt="Accent colors">
</p>

## Status
- ✅ Calculation engine: integer minor units, largest-remainder rounding, fully tested ([rounding rule](docs/ROUNDING.md))
- ✅ Bill entry, live totals, results, copy & share, accent colors
- ✅ History (auto-saved, offline SQLite, sync-ready), search, multiple tags per bill
- ✅ Add people from contacts; send each person their share via WhatsApp or SMS
- ✅ Outings: put several bills together, record who paid each, and settle up in as few payments as possible
- ✅ Monthly report of your own share, by tag, with recent months
- ✅ Saved message templates (one default), placeholders, live preview
- ✅ Settings: your name (auto-marks "Me"), default currency, country code, tax rate
- ✅ Tax per bill: none, included in prices, or added on top (items + service, after discount)
- ✅ Phase 4 review: accessibility, large text, limits, iOS project ([report](docs/PHASE4_REVIEW.md))
- ✅ App icon (source: `docs/icon/fixer-icon.svg`, regenerate with `docs/icon/make_icons.ps1`)
- ⏳ iOS build needs a Mac

## Run
```sh
flutter pub get
flutter test
flutter run
```

## Structure
```
lib/
  core/       money (Money, Currency, allocation), theme, shared widgets
  features/   bill, results, messaging, settings: each split into domain / application / data / presentation
test/         unit tests for money + domain, widget tests for the main flow
docs/         brief, plan, rounding rule, screenshots
```
