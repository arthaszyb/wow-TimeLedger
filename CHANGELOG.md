# Changelog

## 2.2.0
**Alts › By level**: a second view on the Alts page (toggle at the top right) compares your characters level by level. Pick up to 6 characters; each gets its own colour, and every level shows one column per character, 10 levels per page (`<` `>` or the mouse wheel). Three measures:
- **Time per level**: time spent on each level, time before install included.
- **Effective per level**: combat, dungeons, travel and flights on each level, as recorded by TimeLedger.
- **Time to reach level**: the total time it took to get to each level, the fairest way to compare a new alt with your main. Blank where a level is not reached yet, or was played before install and cannot be told apart.
Hover a level for the exact numbers. The level bands view is unchanged. A character's summary gains what this needs the next time you log in with it.

Fixes:
- **Records changed by an outdated 0.4.0 build**: a build made from the old 0.3 source (never released here) set the data version of current records back to 2. Such records are now restored without running the upgrades again. If 2.1.0 already opened them, it moved the travel, idle and flight time of the dungeon runs recorded by 2.0.0 into Dungeon a second time; this is detected from the run records and moved back once, with a chat message saying how much. Mounted-travel time and the zone split of those minutes cannot be restored exactly. The 0.4.0 build also dropped the account summary; each character reappears on the Alts page after its next login.

## 2.1.0
**Sync between computers**: each computer keeps only the time played on it. The new **Sync** button (next to the window's close button, or `/tl sync`) exports a character's records as text on one computer and imports them on another; every page then shows the records of all computers together.
- Each computer's records are kept apart: importing never changes this computer's own records, a computer's records are only replaced by a newer export from that computer, and importing the same text twice changes nothing.
- An export also carries what that computer imported, so a third computer gets everything from one export.
- Time played before the addon was installed is counted once, even though every computer learns it from /played.
- The text is checked before anything is stored: text from another character, a damaged or incomplete copy, or an export from a newer TimeLedger is refused with a message. It is read as data only.
- New commands: `/tl sync`, `/tl export`, `/tl import`, `/tl import clear`. `/tl reset` also removes imported records.

Fixes:
- **Dungeon time per level** now covers the whole time inside an instance (except AFK and dead): running between pulls and waiting count as Dungeon instead of Travel / Idle, so a level's Dungeon time matches the length of the dungeon runs. Levels recorded with 2.0.0 are corrected on the first login: the travel, idle and flight time each dungeon run recorded is moved to Dungeon at that level. A run that spanned a level-up is filed under the level it started at, so the split between those two levels can be slightly off.
- **Endgame** showed dungeons run while leveling. The Endgame topic now only shows max-level runs and weeks; dungeons run while leveling are on the new **Leveling › Dungeons** page (`/tl dungeons`).
- **Leveling route** could show a capital city as the zone of a level (cities collect idle and travel time). The route now picks, for each level, the zone where you spent the most time fighting, dungeons included. Each dungeon is its own zone in the Zones table (classic instances have no map the game reports).
- **Play time per day** in Habits divided the last 14 days of play by 14 even when tracking started more recently. It now divides by the days since tracking started (at most 14) and says over how many days.

## 2.0.0
Topics: the window now has a row of topics at the top. **Leveling** holds the existing pages; new are **Reputation**, **Honor**, **Professions**, **Endgame** (This week, Instances) and **Gold**, each recorded from this version on, with estimates of the played time to the next goal at your recent pace.
- **Reputation**: standing, recent gains, gain per hour played, time to the next standing and to Exalted, and where the gains came from. Battleground reputations that give a legacy point are marked.
- **Honor**: PvP rank and the time to the next rank and the next legacy rank, honor and rank points per hour, honorable kills, battleground statistics (games, win rate, length, queue, honor per hour, kills) and recent games.
- **Professions**: skill, skill-ups per hour played, time to the next step and the cap, the played time each step took, gold spent on training, recipes and vendor supplies (and per skill point), and time with profession windows open.
- **Endgame**: at max level, each week's time per activity and what it was made of, the last 8 weeks, and time inside instances split into boss fights, trash, travel, waiting and corpse runs; every dungeon and raid run (any level) with typical and fastest times, deaths, kills and wipes.
- **Gold**: balance and net income, income and spending by source, looted gold per hour by activity and zone, and the net of each of the last 14 days.
- New commands: `/tl rep`, `honor`, `prof`, `combat` (`week`, `inst`), `gold`.
- Resource use: event driven; bursts of game events cause at most one short scan every 2 seconds. No combat log, bag, loot-message or auction house scanning.
- Recorded history is never deleted: finished records are packed into compact lines instead. This also lifts the old limit of 500 sessions.

## 1.62.0
- Combat is split into **World combat** (野外打怪) and **Dungeon** (副本): combat inside a dungeon, raid or battleground now has its own category and colour in the bars, charts, tooltips and legend, and counts as effective time. Levels recorded earlier keep all their combat under world combat.

## 1.61.0
New tabs and analyses:
- **Insights**: estimated time to max level (as a range, and in days at your recent play time), recent pace, personal records, milestones, and findings in plain words.
- **Charts**: the time-per-level chart marks the time your own trend predicts and labels unusually slow or fast levels; the second chart switches between the category mix per level (3-level average) and XP per hour.
- **Zones**: leveling route and a sortable zone table with time, effective share, XP per hour, deaths and level range.
- **Habits**: weekday-by-hour map of when you play, sessions, solo / group / instance with XP per hour, mount effect, rested bonus, XP sources, deaths and average corpse-run time.
- **Alts**: all your characters with average time per level in 10-level bands, and a head-to-head on shared levels.
- Level tooltips show the expected time, XP per hour, quest XP share and deaths.

Newly recorded (from this version on): XP per level and per zone, quest XP, rested bonus XP, deaths per zone, time per zone and category, solo / group / instance time, mounted travel, sessions and play hours.

Other:
- New look in the style of the quest frame: a parchment page inside the classic dialog border, the game's own fonts in dark ink, and colours chosen to read well on parchment.
- The window follows the game client's language: Simplified Chinese on zhCN clients, English everywhere else.
- Game values that are hidden from addons in restricted situations (for example during combat) are skipped safely.
- `/tl <tab>` opens a tab directly.
- Existing records are kept and upgraded automatically.

## 0.3.1
- Clearer wording in the window, tooltips and chat messages; the Chinese client uses the game's own term for AFK.
- Detail panel: times and percentages in aligned columns; zones show their share.
- The merged "Lv 1-N" row explains why it has no breakdown.
- The current level is highlighted in green; the "All" row stays at the top of the list.
- Hovering a level in the list shows its breakdown; tooltips include percentages.
- Charts: round time-axis steps and level labels; the effective-share chart uses the same gold as the effective numbers; time before install is drawn as an outlined box and is in the legend.
- Long zone names no longer wrap into the next row; times under half a minute show as "<1m".
- The last moments before a level-up are credited to the right level even right after logging in.
- New `/tl help`.

## 0.3.0
- Removed the Safe zone category: where you are no longer matters, so moving in a city counts as Travel.
- Removed the Loading category; loading screens are no longer counted.
- Time played before install only adds to the total and is not part of any percentage.

## 0.2.0
- Effective leveling time (combat / travel / flight) vs. ineffective time (grey, drawn after it).
- Every level and the total show their effective time.
- New Charts tab: time per level and effective share per level, with hover details.

## 0.1.1
- Fix: totals include time played before the addon was installed.
- Fix: truncated category names in the detail panel.

## 0.1.0
- First release: per-level playtime by category and zone, in-game chart, `/tl check`, `/tl interval`.
