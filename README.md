# TimeLedger 时间账本

看看每一级的时间都花在了哪里：打怪、跑路、坐飞行点，还是站着发呆、暂离、跑尸。

[English](#english)

## 功能
- **每级一本账**：每个等级用了多久，其中多少是真正在升级（战斗、跑路、飞行），多少是静止、暂离和死亡。
- **常去区域**：每个等级（或全部等级）在哪些区域待得最久。
- **图表**：每级用时的堆叠柱状图，以及每级的有效占比。鼠标指向某一级可以看到完整明细。
- **安装前的时间也算上**：第一次运行时会自动读取游戏里的总游戏时间（/played），把安装插件之前玩的时间补进总计。

## 命令
| 命令 | 作用 |
| --- | --- |
| `/tl` | 打开或关闭窗口（也可以用 `/timeledger`） |
| `/tl charts` | 直接打开图表页 |
| `/tl check` | 与游戏的总游戏时间（/played）对比 |
| `/tl interval 秒数` | 记录间隔，默认 60 秒，可设 1-600 |
| `/tl reset` | 清空本角色的记录（需要再输入 `/tl reset confirm` 确认） |
| `/tl help` | 列出以上命令 |

## 时间怎么分类
| 分类 | 含义 |
| --- | --- |
| 战斗 | 处于战斗状态的时间，按进出战斗精确计时 |
| 跑路 | 在移动（包括在主城里走动） |
| 飞行 | 乘坐飞行点 |
| 静止 | 在线但没有移动，比如和 NPC 对话、逛拍卖行、做专业 |
| 暂离 | 处于暂离（AFK）状态 |
| 死亡 | 死亡或灵魂状态，包括跑尸 |

**有效升级时间** = 战斗 + 跑路 + 飞行。静止、暂离、死亡算作无效时间，在条形图中用灰色画在后面。

## 需要知道的
- **安装前的时间**：游戏只提供总时长，没有分类和区域明细。当前等级在安装前玩过的部分会算进该等级；更早的等级合并成一行（例如 “Lv 1-11”），只显示总时长，不画进图表。
- **读条画面不计入**，所以插件的总计会比 /played 略少，`/tl check` 可以看到差额。
- 除战斗外，其他分类默认每分钟记录一次，按记录那一刻的状态归类。时间玩得越久，比例越准；单看几分钟会有误差。需要更精确可以用 `/tl interval` 调短间隔。
- 窗口每次记录时刷新，所以数字最多会晚一个间隔。
- 记录在登出或 `/reload` 时保存；如果游戏崩溃，这次上线的记录会丢失。
- 数据按角色分别保存。

---

## English

See where your leveling time goes: fighting, running around, taking flights, or standing still, AFK and corpse runs.

### Features
- **A ledger for every level**: how long each level took, how much of it was actual leveling (combat, travel, flights) and how much was idle, AFK or dead.
- **Top zones**: the zones you spent the most time in, for each level or for all levels.
- **Charts**: stacked columns of time per level and the effective share per level. Hover a level for its full breakdown.
- **Time before install counts too**: on first run the addon reads your total played time (/played) and adds the time you played before installing it.

### Commands
| Command | What it does |
| --- | --- |
| `/tl` | Open or close the window (`/timeledger` also works) |
| `/tl charts` | Open the Charts tab |
| `/tl check` | Compare with the game's total played time (/played) |
| `/tl interval <seconds>` | Recording interval, default 60, range 1-600 |
| `/tl reset` | Delete this character's records (confirm with `/tl reset confirm`) |
| `/tl help` | List these commands |

### Categories
| Category | Meaning |
| --- | --- |
| Combat | Time in combat, timed exactly from entering to leaving combat |
| Travel | Moving, including walking around a city |
| Flight | On a flight path |
| Idle | Online but not moving: talking to NPCs, browsing the auction house, crafting |
| AFK | Flagged as AFK |
| Dead | Dead or a ghost, including corpse runs |

**Effective leveling time** = combat + travel + flight. Idle, AFK and dead count as ineffective and are drawn in grey after it.

### Good to know
- **Time before install**: the game only reports a total, with no breakdown. Time you played at your current level before installing counts toward that level; earlier levels are merged into one row (for example "Lv 1-11") that shows only the total and is not charted.
- **Loading screens are not counted**, so the addon total is slightly lower than /played; `/tl check` shows the difference.
- Apart from combat, time is recorded once a minute by default and filed under what you were doing at that moment. The longer you play, the more accurate the shares get; a few minutes on their own can be off. Use `/tl interval` for a shorter interval.
- The window refreshes each time it records, so numbers can lag by up to one interval.
- Records are saved on logout or `/reload`; if the game crashes, that session's records are lost.
- Data is kept separately for each character.
