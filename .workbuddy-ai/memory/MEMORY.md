# FNF-NovaFlare-Engine 长期项目记忆

## 本地 PE 参考源码（铁镐 2026-10-08 提供）

改谱面格式 / 编辑器 / 音符语义时对照这两棵**本地**仓库，比翻 GitHub 快，且就是铁镐手上的版本：

| 世代 | 路径 | 要点 |
|---|---|---|
| PE 0.7.3 | `D:\FNF-PsychEngine-0.7.3` | `source/backend/Song.hx`：`SwagSong` **无 format / mania 字段**，`onLoadJson()` 不转 lane。`source/states/editors/ChartingState.hx` 的 `saveLevel()` 存 `{"song": _song}` 包裹层、**不带 format**。 |
| PE 1.0.4 | `J:\FNF-PsychEngine-1.0.4` | `source/backend/Song.hx` 的 `convert()` 含 lane 转换两行（见下）。`source/states/editors/ChartingState.hx` 的 `saveChart()` 走 `PsychJsonPrinter.print(PlayState.SONG)`，**无包裹层**。 |

## 谱面世代（NF 的混合架构）

- **运行期**：全局 `Song.chartEngineVersion`（`'Pe-0.7.3'` / `'Pe-1.0.4'`）决定
  `PlayState.generateSong` 怎么解释 note 归属（`PlayState.hx:1872-1884`）。
  `Song.convert()` **故意不转 lane**（`parseJSON` 里注了 `never convert note lanes`），
  否则老谱面会被转 lane 却仍按 `Pe-0.7.3` 解释 —— 双重转换。
- **两种语义**（`cols` = `Note.getColumnsPerPlayer(song)`）：
  - `Pe-1.0.4`（psych_v1，绝对）：`note[1]` ∈ `0..cols-1` = 玩家侧，`cols..` = 对手侧。
  - `Pe-0.7.3`（Legacy，相对）：`note[1]` ∈ `0..cols-1` = `mustHitSection` 侧，`cols..` = 反侧。
- 官方 PE 1.0.4 `convert()` 的 lane 转换（NF 删掉了，改由 `Song.convertNoteLanesToPsychV1()` 承担）：
  ```haxe
  var gottaHitNote:Bool = (note[1] < 4) ? section.mustHitSection : !section.mustHitSection;
  note[1] = (note[1] % 4) + (gottaHitNote ? 0 : 4);
  ```
- **编辑器**（`developer/editors/pe/PEChartingState.hx`）内部**统一 psych_v1 绝对语义**：
  `ensurePsychV1Chart()` 在 `create()` 与 `loadChart()` 里强制执行；`saveChart(canQuickSave, legacy)`
  负责两种输出（Save → psych_v1 无包裹层；Save (Legacy) → `{"song": {...}}` 包裹层 + 不带 format）。
- **lane 语义判定看包裹层，不看 format 字段**：`Song.chartLaneSemantics`（`'legacy'` / `'absolute'`）
  由 `parseJSON` 按 `hasWrapper` 写入。legacy 编辑器 `saveLevel()` 会把 `format: "psych_v1"`
  写进包裹层，按 format 判定会把相对 lane 当绝对 lane → 整侧反转。
  凡是产出绝对 lane 的路径（V-Slice 载入 / 外部格式导入 / 老编辑器回切）都要把该静态量设成 `'absolute'`。
- **老编辑器 `developer/editors/ChartingState.hx` 已下线**（文件保留、引用全注释）：
  编辑器入口只有 `PEChartingState.openChartEditor()`；`ChartingState.noteTypeList` 一律用
  `Note.defaultNoteTypes` 代替（内容一致），否则那个类还是会被编译进来。
- `parseJSON` 的版本判定用 `hasWrapper` 兜底（无包裹层判 `Pe-1.0.x`），
  所以 **Legacy 输出必须带包裹层**，否则下次加载会被当成 psych_v1。

## 帧模型：逻辑时钟 / 渲染帧

- 常态是 variable timestep（`fixedTimestep = false`，InitState 设），lime 按 `window.frameRate`（= TPS）派发
  `ENTER_UPDATE`，一 tick 一步。
- **无限 FPS**（`ClientPrefs.applyFrameTiming()` 的 unlimited 分支）下主循环 uncap，`ENTER_UPDATE`
  变成每轮循环一次、速率等于绘制帧率，所以切回固定步长累加器（`FlxGame.onEnterUpdate`）守逻辑时钟。
- 固定步长的两条硬约束，动 flixel 时要一起看：
  - 步长用 `FlxG.fixedStepMSExact`（Float，`1000/tps`）。`fixedStepMS` 是 Int，120 TPS 落成 8ms → 125 步/秒，快 4%。
  - 累加器只夹「单 tick 最多补多少」（`FlxGame.maxCatchUpMS`，默认 100ms），**不能**夹成一两步：
    tick 一稀差额就永久丢掉 → 逻辑慢于真实时间 → 慢动作。
- 渲染侧的闸是 lime fork 的 `lockRender` / `window.drawFrameRate`：只 uncap 主循环不会抬高绘制频率，
  无限 FPS 必须把 `drawFrameRate` 抬到 `UNLIMITED_DRAW_FRAMERATE`（10000）。
- `DataCalc.updateFPS` 取 `FlxGame.steps` 的增量（真实 TPS），不是 `ENTER_UPDATE` 的次数。

## Lime 8.4.0 / OpenFL 9.6.0 弃用分支（长期工作）

- 交接文档：`docs/LIME_OPENFL_840_960_HANDOVER.md`（先读它，再看当日日志）。
- 工作树：`D:/NF-forks/lime`（`NF-Lime-8.4.0-sync`）、`D:/NF-forks/openfl`（`NF-OpenFL-9.6.0-sync`）。
- 现状：两个库编译通过、NF 引擎用它们完整构建成功；22 个子模块全部对齐 8.4.0 pin；SDLApplication 帧相位/GPU/ADPF 采样（`71123ab86`）、GL 对象作用域管理（`e09797603`）与 8.4.0 pixman 源文件列表（`cf619f280`）已接入。
- 运行期：拆分渲染线程（`lockRender`）下新 ndll 实机通过；本地 openfl 稳定。openfl 44 个上游提交已评估为 16 跳过 / 17 独立修复 / 11 渲染高风险，暂不改代码；未跟进项还有 `SetStableUpdatePacing` 空实现。
- CI：开发形态 `*-sync` 分支跑 NF 精简 CI（`nf-hybrid.yml`），成功后发布库形态 `nf-haxelib` 分支；引擎 `hmm.json` 只钉库分支，消费成品。引擎补丁步骤已拆成 composite action，`-HybridLibs` 跳过 lime/openfl 侧补丁。
- 两条世代**无共同祖先**，只能文件级 diff 应用；冲突处理原则见文档第 6 节
  （收益大者优先 / 能合就合 / 完全互斥才列清单问用户）。
