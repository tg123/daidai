# 呆呆虫之豆豆潭

📖 [English](Readme.en.md)

> 这是我小时候非常喜欢玩的一款游戏（作者：**樊一鹏**，1999 年开发，2004 年发布）。
>
> 百度百科：<https://baike.baidu.com/item/%E5%91%86%E5%91%86%E8%99%AB%E4%B9%8B%E8%B1%86%E8%B1%86%E6%BD%AD/265011>
>
> 致敬老一代程序员 🙏 —— 你们用一行行 C++/DirectX 写出了我们童年的快乐。
>
> 一直想把它复刻一下，无奈能力有限。感谢 AI 的出现，让这个心愿终于实现。

一个用 Godot 4 复刻、可在浏览器和原生平台运行的 3D 怀旧版《呆呆虫之豆豆潭》。

🎮 **在线试玩：** <https://tg123.github.io/daidai/> · <https://farmer1992.itch.io/daidai>

<a href="https://play.google.com/store/apps/details?id=io.github.tg123.daidai&hl=zh-CN"><img src="https://play.google.com/intl/zh-cn/badges/static/images/badges/zh-cn_badge_web_generic.png" alt="下载 Google Play 版" width="176" height="68" align="middle"></a>
<a href="https://apps.microsoft.com/detail/9MV7XJPTM52D?hl=zh-cn&gl=cn"><img src="https://get.microsoft.com/images/zh-cn%20dark.svg" alt="从 Microsoft 获取" width="190" height="52" align="middle"></a>
<a href="https://farmer1992.itch.io/daidai"><img src="https://static.itch.io/images/badge-color.svg" alt="Play on itch.io" width="169" height="52" align="middle"></a>

Microsoft Store 的 Xbox 版本现为原生 Godot 构建，不再使用 PWA 或 WebView。

## 玩法

- 方向键 / WASD — 控制呆呆虫移动（同时按两个方向键可斜着走）
- 鼠标 — 按住左键开始并朝光标方向移动，松开后沿当前方向继续前进
- 空格 — 暂停
- 回车 — 重开
- 移动端：屏幕滑动支持 360° 任意方向移动；右上角暂停，暂停后可静音或切换语言
- 手柄：左摇杆支持 360° 任意方向移动，方向键支持八方向；A 暂停 / 开始；B 重开

各个方向的移动速度一致，松开摇杆或结束滑动后会沿当前方向继续前进，不能直接反向掉头。

每吃一颗豆子长一节并得 5 分；每吃 20 颗蜕一次皮。
连续吃下 5 颗相同颜色的豆子会触发魔法：

| 颜色  | 魔法 | 效果                 |
| ----- | ---- | -------------------- |
| 🔴 红 | 变速 | 奔走如飞，每豆 +5    |
| 🟠 橙 | 圣光 | 物体变金豆，吃下 +30 |
| 🟢 绿 | 生机 | 蜕的皮重新变回豆子   |
| 🔵 蓝 | 降雨 | 天降骤雨，每豆 +10   |
| 🟣 紫 | 寸缩 | 长度减半             |

除了同色 5 连，**吃豆的颜色顺序**也能组成「混色连锁」配方（只看最近吃下的 5 颗，信息栏会实时显示这串颜色）：

| 配方         | 吃法（最近 5 颗）          | 效果                                              |
| ------------ | -------------------------- | ------------------------------------------------- |
| 🌈 彩虹      | 五种颜色各一颗，顺序不限   | 全场豆子变金豆 10 秒（到时未吃的变回原色），本次 5 颗得分翻倍 |
| 🎶 二重奏    | A B A B A 两色交替         | A、B 两种魔法各发动一半（加速 7.5 秒、降雨减半、激光射程减半、生机 3 段、寸缩 1/4） |
| 🎲 三加二    | A A A B B                  | A 的魔法发动一半，额外 +20 分                     |

任何连锁（同色或混色）触发后都会清空颜色记录和同色计数，每颗豆子只算进一次连锁，不会重复触发。
暂停时点右上角 📖（键盘 R / 手柄 RB）打开**配方书**：同色魔法一直可见，混色配方要亲自吃出来才会解锁（共 31 种变化，进度保存在本地）。

池塘里还住着几位邻居，大多无害，只是让池塘更热闹：

| 生物    | 行为                                                         |
| ------- | ------------------------------------------------------------ |
| 🐟 鱼   | 从水中游过，顺路把豆子拱到别处                               |
| 🪰 蜻蜓 | 停在某颗豆子上；趁它还在时吃掉那颗豆子额外 +20               |
| 🐸 青蛙 | 从水里跳出来用舌头抢豆子；靠近它会把它吓跑                   |
| 🐢 乌龟 | 入场前边缘会出现橙色警示圈，随后慢慢横穿池塘；撞上它就会死 |

乌龟遇到挡路的呆呆虫会停下等待，不会主动撞上来。

### 📅 每日挑战

开始界面或游戏结束后点 **📅 每日挑战**（键盘 Q / 手柄 L3）进入。以本地日期（如 `20261204`）为种子，同一天所有人拿到相同的开局豆子布局和天降豆时机，并随机启用一条当日规则。为保证成绩可比，每日挑战固定 1 条命、不出 1UP 蘑菇，与当前选择的模式无关：

| 规则 | 效果 |
| ---- | ---- |
| 🔴🔵 双色 | 只有红豆和蓝豆 |
| 📏 长身 | 开局长度 30（之后蜕皮也回到 30） |
| 🌧️ 全场雨 | 整局都按降雨计分，每豆 +10 |
| 🐍 快蜕 | 每 10 颗豆就蜕一次皮 |
| 🚫🟣 无紫 | 没有紫豆，无法减半救命 |

本地记录每天的最佳成绩和连续挑战天数（不上传，无在线排行榜）。挑战结束后会生成可复制的战绩文本，例如 `呆呆虫 12/04 挑战 380 分 🔴🔴🟠🟢`（表情为本局触发魔法的顺序），点 **📋 复制战绩**（键盘 C / 手柄 RT）即可分享到微信等。点 **🐛 经典模式** 返回普通玩法。

### 🏆 成就

20 个本地成就，涵盖入门（第一次蜕皮、第一次魔法）、技巧（红色倍率叠到 ×8、一发圣光转化 10 个以上目标、绿豆一次把 5 段皮变回豆子、心跳加速时用紫豆减半、天降豆落地 1 秒内吃掉、不用任何魔法拿到 200 分……）和收集（五种魔法全触发、累计 1000 颗豆、每日挑战连续 7 天）以及一个隐藏成就。解锁时弹出提示；开始/暂停/结束界面点 **🏆 成就**（键盘 E / 手柄 R3）打开成就墙查看进度。成就使用稳定的字符串 ID，方便日后对接 Google Play Games / Xbox / Microsoft Store 平台成就。God 模式（秘籍）期间不会解锁成就；呆呆模式（无限生命）下分数、长度和存活时间类成就不计。

每日记录与成就进度和最高分一起保存在 `user://settings.cfg`。

## 与原版的不同

复刻在保留 1999 原版核心玩法的基础上做了一些扩展和现代化调整：

- **3D 化** — 原版是 2D 像素图形，本版用 Godot 4 重写成俯视 3D（金属反光金豆、池塘水波、天气特效等）。
- **🔴 红豆变速增强** — 原版是加速 + 每豆 +5 分；本版加速 15 秒，期间每再触发一次倍率翻倍（×2 → ×4 → ×8 …），鼓励连击堆分。
- **🟠 橙豆圣光** — 原版是"光环照射"周围物体把它们变金豆；本版改成"激光发射"：从蛇头沿当前方向射出金色光束，命中的豆子和蜕下的皮都会变成金豆（与原版一致：所有物体都能被转化，金豆 +30 分）。
- **🟢 绿豆生机** — 蜕下的旧皮会重新变回可吃豆子（颜色重新随机），减少老皮挡路的尴尬。
- **🔵 蓝豆降雨** — 屏幕进入暴雨模式，期间所有豆子额外 +10 分。
- **🟣 紫豆寸缩** — 长度直接减半（向上取整），用来救命。
- **🌈 混色连锁 + 配方书** — 原版只有同色 5 连；本版新增按颜色顺序触发的彩虹 / 二重奏 / 三加二配方，鼓励规划路线，并在暂停菜单的配方书里记录已发现的配方。
- **🌧️ 天降豆子** — 取代原版"60s 随机删一颗豆"的设定。开局 60–120 秒后随机时点（最多每 60s 一次）从天而降 0–3 颗豆子，带溅水波纹。
- **🐍 蜕皮机制** — 每 20 颗蜕一次皮，蜕下的皮永久留在地图上、蛇撞到会死（与原版一致）。橙豆圣光/激光可把皮转成金豆（与原版一致）；绿豆生机可随机将最多 5 段皮转回豆子（与原版一致）。
- **🐸 池塘生物** — 新增鱼、蜻蜓、青蛙和乌龟，按游戏时间不定期出现（暂停时一起静止）。鱼会拱走豆子、青蛙会抢豆子、蜻蜓豆有额外分；只有乌龟是致命障碍，且入场前会提前警示。
- **🎵 音效 / 音乐** — 使用 Godot 音频系统重做，浏览器通过 Web Audio API 播放。
- **🎮 多端输入** — 键盘 / 触屏滑动 / Xbox & PlayStation 手柄全支持，并自动检测显示对应按键提示。

## 致谢

- 原作（C++/DirectX）：樊一鹏
- 原始源码归档：<https://github.com/StellaJiangChina/daidaiworm>
- 保留在本仓库 [`legacy/`](legacy/) 目录下作为纪念。

## 本地开发

主实现需要 Godot 4.7 或更高版本。用 Godot 导入 `godot/project.godot` 后按 **F5** 即可运行。

导出浏览器版本：

```sh
mkdir -p dist
godot --headless --path godot --export-release Web "$PWD/dist/index.html"
```

浏览器构建必须通过 HTTP 服务预览，例如使用 Python：

```sh
python -m http.server 8080 --directory dist
```

## 构建与测试

```sh
godot --headless --path godot --script res://tests/rules_test.gd
godot --headless --path godot --script res://tests/gameplay_test.gd
godot --headless --path godot --script res://tests/integration_test.gd
godot --headless --path godot --script res://tests/creatures_test.gd
godot --headless --path godot --script res://tests/regression_test.gd
godot --headless --path godot --script res://tests/progression_test.gd
godot --headless --path godot --script res://tests/performance_test.gd
godot --headless --path godot --quit-after 120
```

仓库仅保留 Godot 运行实现；`legacy/` 保存 1999 原版源码档案。GitHub Pages、PR Preview 和 itch.io 由 [`.github/workflows/deploy.yml`](.github/workflows/deploy.yml) 自动发布 Godot WebAssembly 构建。
