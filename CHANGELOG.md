# Changelog

## 0.3.0
- Removed the Safe zone category: location no longer matters; moving in a city counts as Travel.
- Removed the Loading category; loading screens are no longer tracked.
- Pre-install time is no longer a category: it only adds to the total and is excluded from percentages.
- Removed the median / P95 reference (deferred).
- Existing data is migrated automatically (DB version 2).

## 0.2.0 (superseded)
- Time categories: effective leveling time (combat / travel / flight) vs ineffective time (safe zone / idle / AFK / dead / loading / pre-install, grey tones, drawn last on the timeline).
- Every level and the total now show an extra effective-time value.
- New Charts tab: time per level (stacked, effective vs ineffective) and effective share per level, with hover details.
- Median and P95 of per-level time / effective time over complete levels, shown in the overview and as chart reference lines.
- `/tl charts` opens the Charts tab directly.

## 0.1.1
- Fix: totals now include time played before the addon was installed (calibrated once from the official `/played`).
- Fix: truncated state labels in the detail panel.

## 0.1.0
- First release.
- Per-level playtime ledger with states: combat, travel, flight, safe zone, idle, AFK, dead, loading.
- Per-level, per-map breakdown; in-game stacked-bar chart (`/tl`).
- Combat time is measured exactly from combat start/end events.
- Default sampling interval 60 s (`/tl interval`), minute-level display.
- `/tl check` compares the recorded total with the official `/played` total.
