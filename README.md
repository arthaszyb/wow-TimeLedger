# TimeLedger 时间账本

Records how long you spend at each character level, split into effective leveling time and ineffective time, with an in-game overview and charts.
按等级记录游戏时长，区分有效升级时间与无效时间，并用图表显示。

## Usage
- `/tl` — open / close the window (`/timeledger` also works); tabs: **Overview** / **Charts**
- `/tl charts` — open directly on the Charts tab
- `/tl check` — compare the addon total (incl. pre-install time) with the official `/played` total
- `/tl interval <seconds>` — sampling interval, default 60, range 1-600
- `/tl reset` — then `/tl reset confirm` to wipe this character's data

## Time categories
**Effective leveling time** (colored): Combat, Travel, Flight.
**Ineffective time** (grey tones, always drawn after the effective part): Idle, AFK, Dead.

- **Combat** is timed exactly from `PLAYER_REGEN_DISABLED` / `PLAYER_REGEN_ENABLED`, independent of the sampling interval.
- The rest of each interval is classified by a snapshot at sample time, highest priority first: Dead > AFK > Flight (taxi) > Travel (moving) > Idle.
- Where you are does not matter: moving inside a city counts as Travel, standing in a rest area counts as Idle.
- Every level and the total show an extra **effective time** value.

## Pre-install time and loading screens
- **Pre-install time is a historical fact, not a category.** On first run the addon silently asks the server for the official `/played` numbers and adds the time you played before installing. It only increases the **total**; it is not part of any category and not part of any percentage (percentages use the time the addon recorded itself). The current level's pre-install time is exact; earlier levels are merged into one "Lv1-N" row, because the server keeps no per-level history. In the bars it is drawn as a faint placeholder.
- **Loading screens are not tracked** and are not a category, so the addon total can be slightly lower than the official `/played` total (`/tl check` shows the difference).

## Charts
- **Time per level**: stacked columns, effective at the bottom, grey ineffective on top.
- **Effective share per level**: share of recorded time that was effective.
- Hover a column for the full breakdown of that level.

## Notes
- Time is sampled once per minute by default (minute-level precision): the elapsed minute is credited to the state at the moment of sampling, so non-combat states are approximate; over long periods the totals are a statistical estimate, not an exact count. The remainder is also settled on logout, `/reload`, zoning and level-up. A gap longer than 3x the interval (freeze / system sleep) is discarded.
- The window updates at each sample, so it can lag by up to one interval.
- Data is written to disk on logout or `/reload`; a client crash loses that session.
- Stored per character in `TimeLedgerDB` as integer milliseconds. Data from earlier versions is migrated automatically (the removed safe-zone and loading categories are folded into Idle).
