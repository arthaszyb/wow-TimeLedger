# TimeLedger

See where your leveling time goes, level by level: fighting in the open world or in dungeons, running around, taking flights, standing still, AFK or dead. TimeLedger turns that into charts, your own leveling pace with an estimate of the time to max level, the zones that pay off best, when you play, and how your characters compare.

The addon switches between English and Simplified Chinese automatically, following the game client's language.

![Insights](docs/screenshots/insights.jpg)

## Features

**Overview** - every level with a stacked bar of how its time was spent, the effective leveling time, and the zones you spent it in.

**Charts**
- Time per level, with a marker for the time your own trend predicts. Levels that were much slower or faster than that are labelled.
- Switch the second chart between the mix of categories per level and XP per hour.

**Insights**
- Pace: estimated played time to max level, as a range, and in days at your recent play time.
- Personal records: fastest and slowest level, best effective share, best XP per hour, most deaths, longest session.
- Milestones: hours played, in combat and on flights, and deaths.
- Findings in plain words, for example which level was slowest compared with your trend and what the extra time was spent on, where your XP comes from, your best zone, and whether grouping pays off for you.

**Zones** - your leveling route, and a sortable table of zones with time, effective share, XP per hour, deaths and level range.

**Habits** - a weekday-by-hour map of when you play, sessions, solo vs. group vs. instance, the effect of your mount, the rested bonus, and deaths with the average corpse-run time.

**Alts** - every character that uses TimeLedger, with the average time per level in 10-level bands, plus a head-to-head with the character you have the most completed levels in common with.

## Commands

| Command | What it does |
| --- | --- |
| `/tl` | Open or close the window (`/timeledger` also works) |
| `/tl overview`, `charts`, `insights`, `zones`, `habits`, `alts` | Open a tab |
| `/tl check` | Compare with the game's total played time (/played) |
| `/tl interval <seconds>` | Recording interval, default 60, range 1-600 |
| `/tl reset` | Delete this character's records (confirm with `/tl reset confirm`) |
| `/tl help` | List the commands |

## Categories

| Category | Meaning |
| --- | --- |
| World combat | Time in combat in the open world, timed exactly from entering to leaving combat |
| Instance | Time in combat inside an instance (dungeon, raid, battleground), timed the same way |
| Travel | Moving, including walking around a city |
| Flight | On a flight path |
| Idle | Online but not moving: talking to NPCs, browsing the auction house, crafting |
| AFK | Flagged as AFK |
| Dead | Dead or a ghost, including corpse runs |

**Effective leveling time** = world combat + instance + travel + flight.

Only combat is split by where it happens; travel, idle and the other categories include time spent inside instances. Levels recorded by earlier versions file all combat, including instances, under world combat.

## Good to know

- **Time before install**: on first run the addon reads your total played time and adds the time you played before installing it. The game only reports a total, so that time has no breakdown; earlier levels are merged into one row (for example "Lv 1-11").
- **XP, deaths, zones per category, sessions and play hours** are recorded from version 1.61.0 on. Levels recorded with older versions show their time but not these details.
- **Loading screens are not counted**, so the total is slightly lower than /played; `/tl check` shows the difference.
- Apart from combat, time is recorded once a minute by default and filed under what you were doing at that moment. Over many minutes this gives accurate shares; a single short level can be off by several percent, which is why the category chart averages neighbouring levels.
- The estimate of the time to max level extrapolates your recent levels. It is played time, and it gets better the more levels you complete.
- Records are saved on logout or `/reload`; if the game crashes, that session's records are lost.
- Data is kept per character; a compact summary of each character is shared across your account for the Alts tab.

## Preview

| Overview | Charts |
| --- | --- |
| ![Overview](docs/screenshots/overview-lv37.jpg) | ![Charts](docs/screenshots/charts-hover.jpg) |
| **Zones** | **Habits** |
| ![Zones](docs/screenshots/zones.jpg) | ![Habits](docs/screenshots/habits.jpg) |
| **Alts** | |
| ![Alts](docs/screenshots/alts.jpg) | |

The previews are rendered from the addon's own code with demo data (see `tools/preview`); fonts differ slightly from the game.

## Development

- `tests/run.sh` runs everything: luacheck, unit tests of the analysis, simulated play sessions against the real addon code (events, timers, restricted values, data upgrades, every tab and control in both languages) and layout checks of every tab. `tests/run.sh --no-render` skips the browser part.
- `tools/preview/run.sh <dir>` renders every tab to PNG; see `tools/preview/README.md`.
- Releases: raising `## Version` in `TimeLedger.toc` on `main` (or pushing a tag such as `v1.61.0`) packages the addon and uploads it to CurseForge; see `.github/workflows/release.yml`.

## License

MIT, see [LICENSE](LICENSE).
