# Warcraft III 陪玩 AI（Reforged）

一个打法像真人的电脑对手。官方 AI 弱在操作和套路固定，这个 AI 的设计目标是：

- **开局库 + 风格人格**：四个种族各有几套流派，每局按权重随机一种（兽族：剑圣快科技 / 猎头萨满 / 先知狼骑；暗夜：熊鹿 / 女猎手 / 弓箭手转角鹰；人族：火枪法师 / 速开矿 / 山丘转空军；亡灵：死亡骑士食尸鬼蜘蛛），不再每局一个样。
- **真人式操作**：集火、残血后撤、英雄喝药、剑圣疾风步杀小精灵、萨满嗜血、狼骑诱捕、打不过回城卷轴回家、拉农民进地洞。
- **拟人限制**：APM 上限、反应延迟、视角注意力（在前线打架时家里的建筑会慢）、打架时偶尔忘记补兵、闲置农民发现得慢。难度调的是这些，**不作弊、不开图**（只用自己视野内能看到的信息）。
- **会打野、会分矿、会防守、会进攻、会撤退**。

当前范围：**四族 AI（兽族、暗夜、人族、亡灵），Echo Isles**（W3Champions 天梯版）。

## 在 Windows 上运行

1. 把这个仓库拉到 Windows（`git pull`），双击 `install.bat`。
   它会把 `dist\*.w3x` 复制到 `文档\Warcraft III\Maps\AI\`。
2. 游戏里：**自定义游戏 → 创建游戏 → Maps/AI → EchoIsles_AI**。
3. 对手槽位设为 **电脑**，种族任选（或随机）。
4. 开始。

`install.bat play` 会尝试直接启动游戏并载入地图（`-launch -loadfile`）；如果你的游戏版本不支持这个参数，就手动开。

### 难度

大厅里的电脑难度决定起始档位，游戏中可以随时改：

| 大厅 | AI 档位 | APM | 反应 |
|---|---|---|---|
| 简单 | easy | 70 | ~0.9s |
| 普通 | normal | 130 | ~0.55s |
| 疯狂 | hard | 200 | ~0.35s |
| （命令） | insane | 300 | ~0.2s |

### 游戏内命令（聊天框输入）

```
-ai help                     命令列表
-ai easy|normal|hard|insane  难度
-ai style <流派>             换流派（-ai help 列出当前种族可用的流派）
                             兽族 standard|hunters|macro|rush，暗夜 bears|hunts|archers，
                             人族 rifles|expand|mountain，亡灵 ghouls
-ai status                   AI 当前在干什么（流派、模式、开局进度、人口、实际APM）
-ai debug                    显示 AI 的决策日志（造什么、打哪个野、为什么撤退）
-ai mute                     关掉 AI 打字
-ai save                     立即把日志写入文件
```

### 日志文件

AI 会把决策日志、报错和每 30 秒一次的状态快照（流派、模式、资源、农民分工、英雄）写到：

```
文档\Warcraft III\CustomMapData\WarcraftAI_log.txt
```

- 不用开 `-ai debug` 也会记录；每 30 秒自动保存一次，基地被拆时也会保存。
- 想马上保存就输入 `-ai save`。
- **下一局会覆盖这个文件**，要留存就在开新局之前把它复制出来。
- 文件每行都包在 `call Preload( "..." )` 里，这是游戏写文件的格式，正常。

## 第一次实测请帮忙看这些

这些点离线测不了（游戏引擎的具体行为）。打完一局把 `CustomMapData\WarcraftAI_log.txt` 发过来就行（也可以开 `-ai debug` 实时看）：

- [ ] AI 开局能正常采金、砍木头，祭坛/兵营/地洞造在合理位置（没卡在矿和基地之间）
- [ ] 英雄出来后会去打野、加技能点
- [ ] 剑圣 2 级后会疾风步去你家杀小精灵
- [ ] 你打它家时，农民会进地洞（battle stations），打完会出来继续干活
- [ ] 英雄死了会在祭坛复活
- [ ] 会在商店买药/回城（这条最不确定）
- [ ] 二本后会去分矿（会先清掉矿点的野怪）
- [ ] 打不过会撤退；英雄残血离家远会用回城

## 开发

```
src/                 AI 源码（Lua 5.3，按文件名顺序打包）
  00_core            命名空间、工具函数
  10_human           拟人层：APM 预算、反应延迟、视角注意力、难度档位
  20_world           地图知识：金矿、野点、商店、树
  30_tracker         己方单位/生产队列追踪、敌方建筑记忆（只记看到过的）
  40_orc_data        兽族数据：单位、造价、开局流派、英雄加点
  41_night_elf_data  暗夜数据（同上）
  42_human_data      人族数据（同上）
  43_undead_data     亡灵数据（同上）
  50_build           建筑选址与建造任务（含分矿选址）
  51_economy         农民：采金/砍木、多矿、地洞避难
  52_production      开局执行、人口、按比例出兵、分矿、后续科技
  60_hero            英雄：加点、复活、买药、喝药、回城、捡宝物
  61_army            军队模式：集结/打野/骚扰/进攻/防守/撤退
  62_micro           战斗微操：集火、拉残血、英雄技能、诱捕
  70_chat            聊天命令与 AI 打字
  85_logfile         日志文件：决策、报错、状态快照写到 CustomMapData
  90_brain           每 0.25s 一次的主循环
  99_hook            替换 MeleeStartingAI：四族电脑都用本 AI
maps/base/           原版地图（W3Champions 天梯版，Lua 脚本）
dist/                构建产物 <Map>_AI.w3x
tools/
  build.py           打包 src → 注入地图 → dist/
  mpq.py             MPQ 读写（无依赖，原地追加，不改动其他文件）
  check_api.py       对照 common.j / Blizzard.j 检查所有原生函数名、参数个数、常量
  sim/run.sh         离线模拟器：假引擎跑 15 分钟，看开局时间线和报错
```

改完代码：

```sh
python3 tools/check_api.py          # API 名称/参数检查
tools/sim/run.sh 900 1              # 模拟一局（SIM_PERSONA=rush SIM_DIFF=insane SIM_QUIET=1 可选）
python3 tools/build.py              # 生成 dist/*.w3x
```

### 联机同步规则（必须遵守）

多人游戏里每个客户端都在跑这份 AI，任何不确定性都会导致掉线（desync）：

- 不要用 `pairs()` 遍历哈希表来决定下什么命令；用数组 + 数字下标循环
- 不要用 `math.random` / `os.*`；用 `W.rand` / `W.randf`（底层是 `GetRandomInt/Real`）
- 不要根据 `GetLocalPlayer()` 分支

### 加新地图

把 W3Champions 版（Lua 脚本）的 `.w3x` 放进 `maps/base/`，运行 `python3 tools/build.py`。AI 开局时会自己扫描金矿和野点，不需要额外配置。
