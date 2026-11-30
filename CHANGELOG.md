# Changelog

## 0.3.1
- Clearer wording throughout the window, tooltips and chat messages; "AFK" is now shown as "暂离" in the Chinese client.
- Detail panel: times and percentages are in aligned columns; zones also show their share.
- The merged "Lv 1-N" row (played before install) now explains why it has no breakdown instead of listing empty rows.
- The current level is highlighted in green instead of marked with "*", and labelled "current" in titles and tooltips.
- Hovering a level in the list shows the same breakdown tooltip as the charts; tooltips now include percentages.
- Charts: the time axis uses round steps (for example 0 / 1h / 2h / 3h); level labels are round numbers; the effective-share chart uses the same gold as the "Effective" numbers.
- Long zone names no longer wrap into the next row.
- Times under half a minute show as "<1m" instead of "0m".
- The last moments before a level-up are now credited to the right level even right after logging in.
- New `/tl help`; unknown commands show the help instead of toggling the window.

- 窗口、提示和聊天信息的措辞更清楚；中文客户端中 “AFK” 改为 “暂离”。
- 详情面板的时长与百分比分列对齐；常去区域也显示占比。
- 合并的 “Lv 1-N” 一行（安装前完成的等级）改为说明为什么没有明细，不再列出一排空数据。
- 当前等级用绿色标出（不再用 “*”），标题和提示中注明 “当前”。
- 鼠标指向概览中的等级也会显示明细提示；提示中增加百分比。
- 图表：时间轴改为整点刻度（如 0 / 1h / 2h / 3h），等级标签取整；有效占比图改用与 “有效” 数值相同的金色。
- 过长的区域名不再折行压到下一行。
- 不足半分钟的时间显示为 “<1m”，不再显示 “0m”。
- 刚登录不久就升级时，升级前的那段时间也能记到正确的等级。
- 新增 `/tl help`；输入无法识别的命令时显示帮助，而不是开关窗口。

## 0.3.0
- Removed the Safe zone category: where you are no longer matters, so moving in a city counts as Travel.
- Removed the Loading category; loading screens are no longer counted.
- Time played before install now only adds to the total and is not part of any percentage.
- Existing records are converted automatically.

## 0.2.0
- Time is split into effective leveling time (combat / travel / flight) and ineffective time (grey tones, drawn after it).
- Every level and the total show their effective time.
- New Charts tab: time per level (effective vs ineffective) and effective share per level, with hover details.
- `/tl charts` opens the Charts tab directly.

## 0.1.1
- Fix: totals now include time played before the addon was installed (read once from /played).
- Fix: truncated category names in the detail panel.

## 0.1.0
- First release.
- Per-level playtime ledger: combat, travel, flight, safe zone, idle, AFK, dead, loading.
- Time per level and per zone; in-game stacked bar chart (`/tl`).
- Combat time is measured exactly from entering to leaving combat.
- Records once a minute by default (`/tl interval`), shown to the minute.
- `/tl check` compares the recorded total with /played.
