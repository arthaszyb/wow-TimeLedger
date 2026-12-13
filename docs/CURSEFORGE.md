# 时间账本 TimeLedger

**看看你的游戏时间都花在了哪里。** 升级路上，每一级的时间被拆成野外打怪、副本战斗、跑路、飞行、静止、暂离和死亡，配上图表、你自己的升级节奏和预计满级时间。升级之外和满级之后，还记录声望、荣誉与军衔、专业、副本团本战场和金币：每一项都告诉你花了多少游戏时间，按你最近的节奏还要多久达成下一个目标。

为《魔兽世界：无限》制作。界面随游戏客户端语言自动切换简体中文 / 英文。输入 **/tl** 打开。

![洞察](https://raw.githubusercontent.com/arthaszyb/wow-TimeLedger/main/docs/screenshots/insights.jpg)

## 功能

窗口顶部是六个主题：**升级旅程、声望、荣誉、专业、满级战斗、金币**。

### 升级旅程
- **总览**：每一级的时间构成条、有效升级时间和所在区域。
- **图表**：每级用时与你自己的趋势线对比，标出明显偏快偏慢的等级；可切换为每级时间构成或每小时经验。
- **洞察**：预计满级还要多少游戏时间（以及按你最近每天的游戏时长约几天）、个人纪录、里程碑，以及用大白话写出的发现：哪一级最慢、多出来的时间花在哪、经验主要来自哪里、组队是否划算。
- **区域**：你的升级路线（每级打怪时间最多的区域，副本也算），以及每个区域的时间、有效占比、每小时经验、死亡和等级范围。
- **副本**：升级途中打过的副本：次数、常见用时与最快用时、死亡、首领击杀与团灭。
- **习惯**：一周 × 24 小时的游戏时间热力图、单刷 / 组队 / 副本对比、坐骑和休息奖励的效果、死亡与平均跑尸时间。
- **角色对比**：账号下所有装了插件的角色，按 10 级一段比较平均每级用时；也可以选最多 6 个角色逐级对比每级用时、每级有效时间，或升到每一级一共花了多久。

### 升级之外与满级后
以下预计都按最近 14 天计算：获得量 ÷ 这些天的游戏时间，"12h"指按你最近的玩法还需 12 小时游戏时间。

- **声望**：每个声望的等级、最近获得量、每小时游戏获得量、到下一级与到崇拜的预计时间；鼠标提示显示声望来自哪个区域、野外还是副本战场。
- **荣誉**：军衔进度、到下一军衔和下一个给传承点的军衔（3 / 7 / 10 / 13 / 14）的预计时间、每小时荣誉、各战场的场次 / 胜率 / 时长 / 排队 / 每小时荣誉，以及最近的对局。
- **专业**：技能值、最近每小时涨多少点、到下一门槛与上限的预计时间、每个门槛实际花了多少游戏时间，以及训练、配方、商人材料与工具的**金币花费**和每点技能花费。
- **满级战斗**：满级后每周各类活动的时间与构成（最近 8 周对比），副本内时间拆成首领战、小怪、跑路、等待和跑尸；满级后每个副本 / 团本的次数、常见用时与最快用时、死亡、首领击杀与团灭。
- **金币**：当前金币、最近 7 天净收入、每小时游戏净收入，收入和支出按来源（拾取、任务、商人、拍卖行、邮件、交易、训练师、飞行）、各活动与区域的每小时拾取金币、最近 14 天每天的净收支。

### 多端同步
在几台电脑上玩同一个角色？每台电脑只保存在它上面玩的记录。点窗口右上角的 **多端同步**：在刚玩过的电脑上导出一段文本，到另一台电脑上导入，所有页面就会合并显示两台电脑的记录。重复导入不会重复计算，本机自己的记录不会被改动。

## 资源占用与数据安全
- 全部由游戏事件驱动；连续触发的事件（声望、技能、货币、金币）最多每 2 秒合并扫描一次。不读战斗日志、背包、拾取消息或拍卖行。
- **记录的历史永不自动删除。** 过去的天、周和副本记录会无损压缩成一行，重度玩家一年约增加 0.5 MB 存档，一般玩家 0.1–0.2 MB。

## 命令
- `/tl` 打开或关闭窗口
- `/tl rep`、`honor`、`prof`、`combat`、`gold` 打开对应主题；`/tl overview`、`charts`、`insights`、`zones`、`dungeons`、`habits`、`alts` 打开升级页
- `/tl sync` 打开多端同步（`/tl export` 导出、`/tl import` 导入）
- `/tl check` 与游戏总时长（/played）对比
- `/tl help` 列出全部命令

## 须知
- 第一次运行时会读取游戏总时长，把装插件前的时间补进来（游戏只给总数，所以这部分没有细分）。
- 声望、荣誉、专业、副本和金币从 2.0.0 版开始记录，之前已有的只作为起点。
- 专业金币只统计训练、配方和从商人购买的材料与工具；自己采集的材料和拍卖行交易不计入。
- 记录在下线或 /reload 时保存；游戏崩溃会丢失该次会话的记录。

---

# TimeLedger (English)

**See where your play time goes.** On the way to max level, every level is split into fighting in the open world or in dungeons, travelling, flights, standing still, AFK and dead, with charts, your own leveling pace and an estimate of the time to max level. Alongside and after leveling: reputation, honor and PvP rank, professions, dungeons, raids and battlegrounds, and gold, each with what it cost you in played time and how long the next goal takes at your recent pace.

Made for World of Warcraft: Wuxian. English and Simplified Chinese, following the client language. Type **/tl**.

## Features

Six topics at the top of the window: **Leveling, Reputation, Honor, Professions, Endgame, Gold**.

**Leveling**: Overview, Charts (time per level against your own trend), Insights (time to max level, personal records, findings in plain words), Zones (your route and the zones that pay off best), Dungeons (the runs you did while leveling), Habits (when you play, solo vs. group, mount, rested bonus, deaths) and Alts (all your characters compared, by level band or level by level).

**Reputation**: standing, recent gains, gain per hour played, time to the next standing and to Exalted, and where the reputation came from.

**Honor**: PvP rank and the time to the next rank and the next legacy rank, honor per hour, and per battleground games, win rate, length, queue and honor per hour.

**Professions**: skill-ups per hour, time to the next step and the cap, the played time each step took, and the gold spent on training, recipes and vendor supplies, with gold per skill point.

**Endgame**: each week's time per activity at max level, time inside instances split into boss fights, trash, travel, waiting and corpse runs, and every dungeon and raid at max level with runs, times, deaths, kills and wipes.

**Several computers**: each computer only keeps what was played on it. The **Sync** button exports a character's records as text on one computer and imports them on another, so every page shows both. Importing the same text twice counts nothing twice, and this computer's own records are never changed.

**Gold**: net income, income and spending by source, looted gold per hour by activity and zone, and the net of each of the last 14 days.

## Resource use and your data
- Event driven; bursts of events cause at most one short scan every 2 seconds. No combat log, bag, loot message or auction house scanning.
- **Recorded history is never deleted.** Finished days, weeks and runs are packed into one compact line each: about 0.5 MB per year for heavy play, 0.1-0.2 MB typical.

## Commands
`/tl` opens the window; `/tl rep`, `honor`, `prof`, `combat`, `gold` open a topic; `/tl sync` (`export`, `import`) moves records between computers; `/tl check` compares with /played; `/tl help` lists all commands.

## Screenshots

![Overview](https://raw.githubusercontent.com/arthaszyb/wow-TimeLedger/main/docs/screenshots/overview-lv37.jpg)
![Charts](https://raw.githubusercontent.com/arthaszyb/wow-TimeLedger/main/docs/screenshots/charts-hover.jpg)
![Reputation](https://raw.githubusercontent.com/arthaszyb/wow-TimeLedger/main/docs/screenshots/rep.jpg)
![Honor](https://raw.githubusercontent.com/arthaszyb/wow-TimeLedger/main/docs/screenshots/honor.jpg)
![Professions](https://raw.githubusercontent.com/arthaszyb/wow-TimeLedger/main/docs/screenshots/prof.jpg)
![Endgame](https://raw.githubusercontent.com/arthaszyb/wow-TimeLedger/main/docs/screenshots/week.jpg)
![Gold](https://raw.githubusercontent.com/arthaszyb/wow-TimeLedger/main/docs/screenshots/gold.jpg)

Source, issues and full documentation: https://github.com/arthaszyb/wow-TimeLedger
