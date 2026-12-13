# TimeLedger

See where your time goes. On the way to max level: every level split into fighting in the open world or in dungeons, running around, taking flights, standing still, AFK or dead, with charts, your own leveling pace and an estimate of the time to max level, the zones that pay off best, when you play, and how your characters compare. Alongside and after leveling: reputation, honor and PvP rank, professions, dungeons, raids and battlegrounds, and gold, each with what it cost you in played time and how long the next goal takes at your recent pace.

The addon switches between English and Simplified Chinese automatically, following the game client's language.

![Insights](docs/screenshots/insights.jpg)

## Features

The window has a row of topics at the top: **Leveling**, **Reputation**, **Honor**, **Professions**, **Endgame** and **Gold**. Leveling and Endgame have pages of their own in a second row.

### Leveling

**Overview** - every level with a stacked bar of how its time was spent, the effective leveling time, and the zones you spent it in.

**Charts**
- Time per level, with a marker for the time your own trend predicts. Levels that were much slower or faster than that are labelled.
- Switch the second chart between the mix of categories per level and XP per hour.

**Insights**
- Pace: estimated played time to max level, as a range, and in days at your recent play time.
- Personal records: fastest and slowest level, best effective share, best XP per hour, most deaths, longest session.
- Milestones: hours played, in combat and on flights, and deaths.
- Findings in plain words, for example which level was slowest compared with your trend and what the extra time was spent on, where your XP comes from, your best zone, and whether grouping pays off for you.

**Zones** - your leveling route (for each level the zone where you fought most, dungeons included), and a sortable table of zones with time, effective share, XP per hour, deaths and level range. Each dungeon counts as a zone of its own.

**Dungeons** - the dungeons you ran while leveling: runs, typical and fastest time, deaths, boss kills and wipes, and the most recent runs.

**Habits** - a weekday-by-hour map of when you play, sessions and play time per day, solo vs. group vs. instance, the effect of your mount, the rested bonus, and deaths with the average corpse-run time.

**Alts** - every character that uses TimeLedger, with the average time per level in 10-level bands, plus a head-to-head with the character you have the most completed levels in common with. **By level** compares up to 6 characters level by level: time per level, effective time per level, or the total time it took to reach each level.

### Progress beside and after leveling

Estimates in these topics use the last 14 days: what you gained divided by the time you played on those days, so "12h" means 12 hours of play at the way you have been playing lately (the tooltip adds roughly how many days that is).

**Reputation** - every faction with its standing, gains in the last 14 days, gain per hour played, and the played time to the next standing and to Exalted. The tooltip shows where the reputation came from (zone, and open world / dungeon / battleground). Battleground reputations, whose Exalted gives a legacy point, are marked.

**Honor** - PvP rank with the played time to the next rank and to the next rank that gives a legacy point (3, 7, 10, 13, 14), honor and rank points per hour, honorable kills, and per battleground: games, win rate, typical length and queue, honor per hour and kills per game. The last games are listed with their result.

**Professions** - skill, recent skill-ups per hour played, the played time to the next step (75 / 150 / 225 / 300) and to the cap, how much played time each step actually took, the gold spent on training, recipes and supplies bought from vendors (with gold per skill point), and how long profession windows were open. Professions whose 150 / 225 / 300 give a legacy point are marked.

**Endgame**
- *This week*: at max level, the week's time per activity (open world, cities and inns, dungeons, raids, battlegrounds) with what it was made of, the last 8 weeks side by side, and the time inside dungeons and raids split into boss fights, trash, travel, waiting and corpse runs. Weeks follow the game's weekly reset.
- *Instances*: every dungeon and raid you entered at max level with runs, typical and fastest time, deaths per run, boss kills and wipes, and the most recent runs. Going back in within 15 minutes, after a wipe or a corpse run, continues the same run.

**Gold** - gold now, net income over the last 7 days, per hour played and since tracking, where gold came from and where it went (loot, quests, vendors, auction house, mail, trade, trainers, flights), looted gold per hour by activity and the best zones for it, and the net of each of the last 14 days.

## Commands

| Command | What it does |
| --- | --- |
| `/tl` | Open or close the window (`/timeledger` also works) |
| `/tl overview`, `charts`, `insights`, `zones`, `dungeons`, `habits`, `alts` | Open a leveling page |
| `/tl rep`, `honor`, `prof`, `combat`, `gold` | Open a topic (`/tl week` and `/tl inst` open the endgame pages) |
| `/tl sync` | Open the window for moving records between computers (`/tl export`, `/tl import` open it ready to export or import) |
| `/tl import clear` | Remove the records imported from other computers (confirm with `/tl import clear confirm`) |
| `/tl check` | Compare with the game's total played time (/played) |
| `/tl interval <seconds>` | Recording interval, default 60, range 1-600 |
| `/tl reset` | Delete this character's records, imported ones included (confirm with `/tl reset confirm`) |
| `/tl help` | List the commands |

## Categories

| Category | Meaning |
| --- | --- |
| World combat | Time in combat in the open world, timed exactly from entering to leaving combat |
| Dungeon | Time inside an instance (dungeon, raid, battleground) that is not AFK or dead: fighting, running between pulls, waiting |
| Travel | Moving, including walking around a city |
| Flight | On a flight path |
| Idle | Online but not moving: talking to NPCs, browsing the auction house, crafting |
| AFK | Flagged as AFK |
| Dead | Dead or a ghost, including corpse runs |

**Effective leveling time** = world combat + dungeon + travel + flight.

Since version 2.1.0 a level's Dungeon time is all the time it spent in instances (except AFK and dead), so it matches the length of the runs on the Dungeons page; travel, idle and flight are time outside instances. Levels recorded with 2.0.0 are converted on the first login with 2.1.0, using the dungeon runs 2.0.0 recorded (see the changelog). Levels recorded with 1.62.0 up to 2.0.0 without a run (versions before 2.0.0 did not record runs) count only combat inside instances as Dungeon, and levels recorded before 1.62.0 file all combat, including instances, under world combat. The Endgame topic keeps the finer split inside instances (boss fights, trash, travel, waiting, corpse runs).

## Good to know

- **Time before install**: on first run the addon reads your total played time and adds the time you played before installing it. The game only reports a total, so that time has no breakdown; earlier levels are merged into one row (for example "Lv 1-11").
- **XP, deaths, zones per category, sessions and play hours** are recorded from version 1.61.0 on. Levels recorded with older versions show their time but not these details.
- **Loading screens are not counted**, so the total is slightly lower than /played; `/tl check` shows the difference.
- Apart from combat, time is recorded once a minute by default and filed under what you were doing at that moment. Over many minutes this gives accurate shares; a single short level can be off by several percent, which is why the category chart averages neighbouring levels.
- The estimate of the time to max level extrapolates your recent levels. It is played time, and it gets better the more levels you complete.
- Records are saved on logout or `/reload`; if the game crashes, that session's records are lost.
- Data is kept per character and per computer (the game saves addon data on the computer you play on); a compact summary of each character is shared across your account for the Alts tab. To see one character's records from several computers in one place, see below.
- **Reputation, honor, professions, instances and gold are recorded from version 2.0.0 on**; what you already had at that point is the starting point, not a gain. Gold is filed under the window that was open when it changed: repairs count as vendors, auction sales arrive by mail. Profession gold covers training, recipes and supplies bought from vendors; gathered materials and auction house trades are not included.
- A reputation under a collapsed header in the reputation panel is picked up once you expand it (or watch it); gains before that are not recorded.
- **Resource use**: everything is driven by game events. Bursts of events (reputation, skills, currencies, gold) trigger at most one short scan every 2 seconds, and nothing reads the combat log, bags, loot messages or the auction house. Nothing you have recorded is ever deleted automatically: finished days, weeks and instance runs are packed into one compact line each, so a heavy year of play at max level (every day, about 1,100 dungeons, raids and battlegrounds) adds about 0.5 MB to the character's saved file, a typical year 0.1-0.2 MB.

## Playing on several computers

The game keeps addon data on the computer you play on, so each computer only knows the time played on it. The **Sync** button in the window's title bar (or `/tl sync`) moves a character's records between computers as text you copy and paste:

1. On the computer you just played on: **Export**, then copy the selected text (Ctrl+C) and get it to the other computer (a message to yourself, a shared file, a note).
2. On the other computer, logged in with the same character: **Import**, paste (Ctrl+V), **Import now**.

Every page then shows the records of both computers together. Each computer's records are kept as their own part: importing never changes this computer's own records, a part is only replaced by a newer export of the same computer, and importing the same text twice changes nothing. An export also carries the parts this computer imported, so a third computer gets everything from one export. Time played before the addon was installed on each computer is counted once.

The text is plain letters and digits, typically 20,000-50,000 characters; a long history at max level can reach a few hundred thousand, and pasting that may take the game a few seconds. It contains only this character's TimeLedger records. Copying the saved file (`WTF\Account\<account>\<realm>\<character>\SavedVariables\TimeLedger.lua`) from one computer to another replaces the records there instead of combining them.

## Preview

**Leveling**

| Overview | Charts |
| --- | --- |
| ![Overview](docs/screenshots/overview-lv37.jpg) | ![Charts](docs/screenshots/charts-hover.jpg) |
| **Zones** | **Habits** |
| ![Zones](docs/screenshots/zones.jpg) | ![Habits](docs/screenshots/habits.jpg) |
| **Alts** | |
| ![Alts](docs/screenshots/alts.jpg) | |

**Beside and after leveling**

| Reputation | Honor |
| --- | --- |
| ![Reputation](docs/screenshots/rep.jpg) | ![Honor](docs/screenshots/honor.jpg) |
| **Professions** | **Gold** |
| ![Professions](docs/screenshots/prof.jpg) | ![Gold](docs/screenshots/gold.jpg) |
| **Endgame: week** | **Endgame: instances** |
| ![Endgame week](docs/screenshots/week.jpg) | ![Endgame instances](docs/screenshots/instances.jpg) |

The previews are rendered from the addon's own code with demo data (`tools/preview/screenshots.sh` regenerates them); fonts differ slightly from the game.

## Development

- `tests/run.sh` runs everything: luacheck, unit tests of the analysis, simulated play sessions against the real addon code (events, timers, restricted values, data upgrades, reputation, professions, battlegrounds, dungeon runs, gold, every tab and control in both languages) and layout checks of every tab. `tests/run.sh --no-render` skips the browser part.
- `docs/PLAN.md` (Chinese) is the roadmap: what is planned, the resource assessment and what still needs checking in the game.
- `tools/preview/run.sh <dir>` renders every tab to PNG; see `tools/preview/README.md`.
- Releases: raising `## Version` in `TimeLedger.toc` on `main` (or pushing a tag such as `v1.61.0`) packages the addon and uploads it to CurseForge; see `.github/workflows/release.yml`.

## License

MIT, see [LICENSE](LICENSE).
