# Lime 8.4.0 / OpenFL 9.6.0 弃用分支：交接与剩余工作

> 状态日期：2026-12-08
> 目标：把 NF 自有的 8.3.0 / 9.5.0 运行时（含渲染更新）完整并入上游 8.4.0 / 9.6.0，形成下一代正式分支。
> 当前阶段：**两个库均已编译通过，NF 引擎用它们完整构建成功**；功能补全未完成。
> 本文档视为长期工作的接续点，后续会话先读本文，再看 `.workbuddy-ai/memory/` 当日日志。

---

## 1. 一页结论

### 1.1 已经到哪一步

| 仓库 | 分支 | 最新提交 | 状态 |
|---|---|---|---|
| `D:/NF-forks/lime` | `NF-Lime-8.4.0-sync` | `7be2fbb2a` | 远程 CI 五平台全绿，`nf-haxelib` 已发布（`8edacb6536`） |
| `D:/NF-forks/openfl` | `NF-OpenFL-9.6.0-sync` | `7afa88865` | 远程 CI 全绿，`nf-haxelib` 已发布（`0aaec02a50`） |
| `F:/FNF-NovaFlare-Engine` | `remigrate/upstream-3da8af7c` | `fe9755fa` | `hmm.json` 钉两边 `nf-haxelib`，已推送远程 |

- 本地验证基线不变：lime 单测工程、openfl XML 测试工程、NF 引擎三处类型检查全部 `exit=0`；lime ndll 与引擎完整构建成功。

- lime 单测工程、openfl XML 测试工程、NF 引擎三处类型检查全部 `exit=0`。
- 原生编译：lime ndll 成功；引擎链接成功（18 分钟，release）。
- `project/lib` 的 22 个子模块已全部对齐 8.4.0 pin。
- **运行期**：拆分渲染线程（`lockRender`）下新 ndll 实机运行成功、未发现异常；其余帧模型 / 缩放 / 批处理场景仍待覆盖。

### 1.2 还差什么（按重要性）

1. openfl 17 个独立修复已移植 13 个；Dictionary 弱键与 Keyboard keyCode 四项因本地是上一代实现暂缓（见 5.2）。
2. 渲染线程、GL 批处理、分辨率缩放等运行期场景仍待覆盖。
3. 三档稳定帧需要实机对比：`off` / `lime` / `nf` 三档在固定步长与无限 FPS 下的 TPS 波动与 CPU 占用。

---

## 2. 背景：三个仓库、两条世代

### 2.1 世代与分支

```
NF 8.3.0 / 9.5.0（现役，快照重建仓库，无上游历史）
  lime   D:/HaxeToolkit/haxe/lib/lime/git        HEAD 92f31b0b
  openfl D:/HaxeToolkit/haxe/lib/openfl/git      HEAD df895452b

上游 8.4.0 / 9.6.0（弃用分支，有完整上游历史）
  lime   D:/NF-forks/lime      NF-Lime-8.4.0-sync      e09797603
  openfl D:/NF-forks/openfl    NF-OpenFL-9.6.0-sync    7fb14b6c4
```

**关键结构事实：两条世代之间没有共同祖先。** 8.3.0 / 9.5.0 是 `git init` 重建的快照仓库（根提交是"lime 8.3.0 加全环境配置"这类），与 8.4.0 / 9.6.0 的 `git merge-base` 为空。
因此**不能 `git merge`，只能文件级 diff 应用**（`git apply --3way` 或手工块级合并）。

### 2.2 NF 特性的来源基线

- lime 8.4.0 分支的 NF 特性来自旧 fork 提交 `e4adfed0`（"Restore original NF runtime paths"）。
- 8.3.0 的渲染更新是 `b2dfd189` + `fb41f368` 两条并行分支，合并为 `92f31b0b`。
- 本次并入的就是 `diff(e4adfed0, 92f31b0b)` 加上 8.3.0 工作区的未提交热修。
- openfl 同理：并入 `diff(89a29e6eb, df895452b)`，即 9.5.0 的渲染更新批。

### 2.3 渲染更新批包含什么

lime：渲染线程换代（`ContextState` 状态机、`WaitForFrame`/`ReturnFrame`）、`FrameTimeline`、`AndroidPerformanceHints`、`ImageDecodeScale`、GL 批处理（`lime_gl_queue_quad_buffer` 等）、`GpuFrameUsage`（GL timer query）、`stableUpdatePacing`。

openfl：`Context3DQuadBatch` / `Context3DTileVertices` / `Context3DTriangleBatch`、`StageRenderTarget`、`NFShaderCompat`、`GLSLSourceAssembler`、`BitmapDataUtil`、`GraphicsTessellator`、render target 处理重写。

---

## 3. 已完成的工作

### 3.1 提交

| 提交 | 内容 |
|---|---|
| lime `773b50f4a` | 上一轮合并遗留：`AL.hx` 删除重复函数、单测 `currentTime` 改 Float |
| lime `b251fc136` | 并入 NF 8.3.0 渲染更新 + 工作区热修；清理 SDLWindow 重复定义、Cairo registry、RenderThread 新架构 |
| lime `8a2f58f9b` | 编译修复：GL 对象注册表、min/max 宏、openal C++20、zlib-ng 路径、pixman 门控 |
| lime `71123ab86` | 把更新/渲染帧相位、GPU 查询与 ADPF 采样接入上游 `DispatchFrame` 主循环 |
| lime `e09797603` | 恢复 GL 对象作用域管理与跨上下文延迟删除 |
| lime `cf619f280` | 按 8.4.0 pixman 恢复 region64f 与 riscv 源文件 |
| lime `eacf1f73d` | 接入 NF 精简 CI 并跳过全量 CI |
| lime `2ff1b4937` | 精简 CI 成功后发布 nf-haxelib 库分支（本地，待推） |
| lime `e97ed0eec` | 精简 CI 的 Linux / Android / iOS 构建参数对齐全量 `main.yml` |
| lime `890fc44d1` | 修复 `hl_gl_unmap_buffer`：去掉合并残留的渲染线程片段，恢复上游的空指针守卫实现 |
| lime `7e1044665` | 修复 `draw_buffers`：去掉重复的填充循环与多余的闭合括号 |
| lime `7b9a55bed` | 修复 `get_buffer_sub_data` 的渲染线程分支改走 GLES 映射兜底；发布 job 的 `ls-remote` 在 source 仓库内查询 |
| lime `62d825d6d` / `7be2fbb2a` | 精简 CI 的 mac / android / iOS job 统一用 `macos-15-intel` |
| openfl `75dbb4aea` | 移植上游 9.6.0 的 13 个独立运行时修复 |
| openfl `7afa88865` | 修复 `nf-haxelib` 发布：`ls-remote` 在 source 仓库内查询 |
| openfl `7fb14b6c4` | 并入 NF 9.5.0 渲染更新，补 4 个缺失文件 |
| openfl `829a30bf9` | 接入 NF 精简 CI 类型检查 |
| openfl `a130d9865` | 精简 CI 成功后发布 nf-haxelib 库分支（本地，待推） |
| engine `59f85726` | 拆分渲染依赖安装为可复用 action |
| engine `2638ccd3` | hmm 改用 nf-haxelib 库分支成品（本地，待推） |

### 3.2 合并时的具体取舍（有据可查）

- **SDLWindow.cpp**：保留上游 8.4.0 的 Vulkan / 软件 GL / X11 / 模态钩子，NF 新版渲染线程方法替换旧版，删除重复的 `windows` / `SetGLContext` / `PauseRendering` / `ResumeRendering` / `OnRenderDeviceReset`。
- **RenderThread.cpp**：取 NF 新版 `WaitForFrame` + `ContextState` 架构；补回被误删的 `RecordViewport`。
- **CairoBindings.cpp**：`CairoHandleRegistry` 加 `RememberIfAbsent`，旧包装函数（`GetCairoObject` 等）改为走 registry，冲突全取上游侧。
- **OpenGLBindings.cpp**：153 个冲突块全取 NF 新版，全文把 `(T*)(uintptr_t)x` 改成 `(T*)DataPointerToAddress(x)`（112 处）。
- **VertexBuffer3D.hx**：融合 byteLength 快路径 + `__memoryUsage` 复用。

---

## 4. 验证工具链（复用这些，别重造）

### 4.1 类型检查

```bash
# lime 自身
python -I D:/NF-forks/_tools/tc.py D:/NF-forks/lime/tests/unit limeunit

# openfl
python -I D:/NF-forks/_tools/tc.py D:/NF-forks/openfl/tests/xml openflxml

# NF 引擎 + 两个合并库
cd F:/FNF-NovaFlare-Engine
mapfile -t ARGS < D:/NF-forks/_tools/tc_nfengine_merged.args
HAXELIB_PATH=D:/NF-forks/_tools/hxrepo haxe "${ARGS[@]}" --no-output
```

当前 Git Bash 下 `haxe < args` 只会打印帮助，须逐行读成参数数组再传。

虚拟 haxelib 库 `D:/NF-forks/_tools/hxrepo`：junction 目录，只有 `lime` / `openfl` 指向合并树，其余指向 D 盘安装库。

### 4.2 原生编译（绕过沙盒 `reg.exe` 黑名单）

```bash
# lime ndll → _build/lime-merge-ndll/Windows64/lime.ndll
F:/FNF-NovaFlare-Engine/_build/build-lime-merge-ndll.sh

# NF 引擎（用合并库）→ export/release/windows/bin/NovaFlare Engine.exe
F:/FNF-NovaFlare-Engine/_build/build-nf-merged.sh
```

两个脚本都手动注入 `INCLUDE` / `LIB` / `PATH`（MSVC 14.44.35207 + SDK 10.0.19041.0），再直接调 `hxcpp Build.xml` 或 `lime build`，不经过 MSVC 探测。

### 4.3 合并辅助脚本（`D:/NF-forks/_tools/`）

| 脚本 | 用途 |
|---|---|
| `blocks.py` / `skeleton.py` | 把 C/C++ 源切成顶层文本 + 块，用于块级三方合并 |
| `merge3.py` | 块级三方统计（可自动 / 需人工） |
| `resolve.py` | 按块号取 ours / theirs / both |
| `bracewalk.py` | 括号平衡检查 |
| `ifdef_check.py` | 按平台宏配置（windows / linux / android / ios / mac）模拟预处理后检查括号平衡，并报告「函数定义落在函数体内」——专抓只在 GLES3 / Android / iOS 分支出现的结构损坏 |
| `tc.py` | 类型检查封装 |

### 4.4 NF 精简 CI：开发形态与库形态

- `*-sync` 分支是**开发形态**：保留 `.github/`、`project/` 与子模块，跑 CI 验证。lime fork 的 `NF-Lime-8.4.0-sync` → `.github/workflows/nf-hybrid.yml` 只 rebuild Windows / Linux / macOS ARM64 / Android / iOS 的 ndll，不做 samples / docs；全量 `main.yml` 对该分支的 push 与 PR 已忽略。openfl fork 的 `NF-OpenFL-9.6.0-sync` → 只跑 XML 类型检查。
- `nf-haxelib` 分支是**库形态**：CI 成功后由 `publish-library` job 从开发分支打包推送；lime 包只留 haxelib 根文件 + `ndll/` + `templates/`，去掉 `.github/` 与 `project/`；openfl 包去掉 `.github/` 与 `tests/`。库分支无 workflow，push 不会回触发 CI。
- 引擎 `hmm.json` 的 lime / openfl 必须钉在两边仓库的 `nf-haxelib` 分支，不能直接钉开发分支；引擎只消费库分支成品。
- 引擎把补丁步骤抽成 `.github/actions/setup-nf-render-deps/action.yml`；`setup-novaflare-render-dependencies.ps1 -HybridLibs` 跳过 lime/openfl 侧补丁，保留 hxcpp / iris / flixel；`hybrid-libs-ci.yml` 手动触发 Windows 杂交库构建。
- 首轮精简 CI：openfl success；lime 的 Linux / Android / iOS rebuild 失败，已按全量 `main.yml` 对齐参数修复（Linux 补 g++-12/CXX，Android 补 `-release` 与 `lime config -eval`，iOS 去掉 `-nocffi` 并加 `-clean`）。
- 收敛后的状态（run `48066673752`）：lime 五个平台 rebuild 全 success 并发布 `nf-haxelib`；openfl 类型检查与发布全 success。引擎已推送。
- 发布 job 的远程分支判断原写在非仓库目录（`git ls-remote` 缺 `-C source`），远程已有 `nf-haxelib` 时会误走 orphan 分支、推送被拒；两边已修。
- `hybrid-libs-ci.yml` 无法在重搬分支上手动触发：`workflow_dispatch` 要求 workflow 文件已存在于默认分支（`main`），合并前只能用本地 `tc.py` 验证引擎侧。

### 4.5 引擎侧的渲染补丁收敛

杂交库分支自带 `ndll/`（`Android` / `Linux` / `Linux64` / `Mac` / `Mac64` / `MacArm64` / `Windows` / `Windows64` / `iPhone` 九个目录），原生库由库分支的 CI 构建并随库发布。所以引擎侧：

- `setup-nf-render-deps` action 只跑 `tools/setup-novaflare-render-dependencies.ps1`，不再 `haxelib run lime rebuild`；`rebuild-args` 改成可选，留空就不编。
- 脚本在 `-HybridLibs` 下对 `lime` / `openfl` **零接触**：`Find-DependencyRoot` 直接返回空串，`Test-DependencyPatch` 返回 false，`Install-DependencyPatch` / `Install-HybridAwareDependencyPatch` 直接返回。以前是靠 `Install-HybridAwareDependencyPatch` 内部短路，但前面仍会调用 `Find-DependencyRoot 'lime'`，白跑 `haxelib path`。
- `Find-DependencyRoot` 加了健壮性：`haxelib path` 出错时会把错误文本写进输出，以前 `Split-Path -Parent "Error: ..."` 得到 `Error`，再 `Join-Path` 就报 `Cannot find drive. A drive with the name 'Error' does not exist.`。现在只接受 `[System.IO.Directory]::Exists` 为真的目录。
- 引擎侧只保留 hxcpp（Immix 系列 / Timeline / GcBreakdown / Android16K）、iris（qualified type paths）、flixel（ImageCoordinates / FocusCadence / RenderCadence / CompactQuad / ColorMatrixCache）三侧补丁。

### 4.6 macOS runner 分流（与 FE 一致）

| 目标 | runner | 理由 |
|---|---|---|
| macOS x86_64 | `macos-15-intel` | 原生 Intel 编译，不再用 arm64 runner 交叉编 x86_64，也不与 ARM64 job 抢 M1 槽位 |
| macOS ARM64 | `macos-15` | 显式标签，避开 `macos-latest` 的拥挤 |
| Android / iOS | `macos-15-intel` | 交叉编到 arm64 设备与 runner 架构无关；arm64 runner 经常拿不到机器 |

`build-all.yml`、`release.yml`、`MobileBuild.yml` 三处矩阵同步。

---

## 5. 剩余工作（按优先级）

### 5.1 已解决：`stableUpdatePacing` 改成三档

窗口的 `stableUpdatePacing` 从 `Bool` 改成 `Int`，三档：

| 值 | 行为 |
|---|---|
| `0` | 不干预，等待策略完全由主循环 profile / `busyWaitMode` 决定（默认值，行为与上游一致） |
| `1` | 强制自旋：`allowBusyWait` 打开、`SleepsOutTheRemainder()` 返回 false，自旋量用上游的固定 `SPIN_MARGIN`（1 ms） |
| `2` | 强制自旋，自旋量用 NF 的自适应预留 |

自适应预留的规则（从 8.3.0 移植，单位改成毫秒）：

- 初始值 `InitialUpdateSpinReserve(period)` = `min(period, max(0.1, min(period/4, 1.0)))`，即 0.1 ms 到 1 ms。
- `ObserveStableUpdateWait(now)` 在每次自旋结束后比较 `now` 与 `nextUpdate`：迟到超过 `max(0.1, period/64)` 就按 `max(reserve/2, lateness)` 增大预留（上限是 period）；没迟到则累计等待时间，每满 1 秒把超出初始值的部分减半。
- 无键盘焦点或进入后台时预留为 0（Android 不检查焦点）。

接入点：

- `SDLApplication::ApplyMainLoopSettings()`：非 0 档强制 `allowBusyWait = true`，仍在 `backgroundLimited` 之前，后台不覆盖。
- `SDLApplication::SleepsOutTheRemainder()`：非 0 档返回 false。
- Windows 等待循环：`spin` 在 2 档取 `StableUpdateSpinReserve()`，其它档保持原值；自旋结束后调 `ObserveStableUpdateWait`。
- 非 Windows 等待循环：`remainder` 的进入阈值在 2 档取预留，其余用 `sleepGuard + 1 ms`；`remainder` 自旋结束后同样 observe。
- `SDL_APP_DIDENTERFOREGROUND` 回到前台时 `ResetStableUpdatePacing()`。

限制：Android 走 `SDL_WaitEventTimeout` 的整毫秒等待，没有 `remainder` 自旋段，2 档在那里与 1 档差别很小。

引擎侧：`ClientPrefs.stableUpdatePacing` 从 `Bool` 改成 `String`（`'off'` / `'lime'` / `'nf'`），旧存档的 `Bool` 由 `loadStableUpdatePacingPreference` 迁移（`true` → `'nf'`，`false` → `'off'`）；设置项从 `BOOL` 改成 `STRING` 三选。

### 5.2 P2：openfl upstream 44 提交（暂缓，评估已完成）

`nf-port..upstream/develop` 共 44 个提交。当前 HEAD 通过 `6d4a40f90` 的 ancestry-only 合并已包含这些提交，但内容未应用；`git cherry -v upstream/develop HEAD` 无 `-`，即没有 patch-id 等价项。按内容分成三类：

**可跳过（16，docs / tests / CI）**：`9a4c65bf8`、`7d21e95ee`（StageWebView 文档）、`cddca29ff`、`53055f863`、`332c788c4`、`7b771ad94`、`7176ee01f`、`bb83822d7`、`54de799d3`、`4b9da4d53`、`346421d7d`、`19089fdbf`、`5a2fce141`（测试）、`3c2266d8c`、`dcbc61138`、`498185ce4`（CI）。

**优先移植（17，独立运行时修复）**：`50da62551` / `94484b9e0`（Application invoke）、`0cb5b2711` / `d79e9f618`（Dictionary 弱键）、`cf1adaeca`（Error 栈信息）、`2341fb46b` / `0e2ead81e`（Keyboard keyCode）、`54962e469`（TextEngine 缺失字体名）、`6457c9677`（文本偏移缓存）、`f94aba91f`（TextField scroll）、`7351f64f7`（GlowFilter alpha）、`fd7075460`（LoaderInfo）、`d0d37d8cc`（Context3D clone 空采样器）、`ac92702e0`（ByteArray 增长补零）、`dbe280f21`（File 尾部分隔符）、`cdfe2721e` / `031226555`（Capabilities 版本）。

**高风险，需单独评估（11，与 NF 渲染/图形改动交叉）**：`10583cd24`、`cd563522e`、`87cde82a6`、`889c5b0ab`、`17e621e86`（CairoGraphics 渐变/表面），`71a893370`、`e1eaa0690`（Graphics 边界/命中），`97997080d`、`5e04ab185`（BitmapData 绘制语义），`973af9350`（Context3D totalGPUMemory，与 NF 的 `__memoryUsage` 交叉），`2879e276d`（AGALConverter 矩阵）。

结论：本地 openfl 稳定时不急于动渲染核心；若后续移植，先做 17 个独立修复并跑 `tc.py`，11 个高风险项逐条对照 NF 实现后再决定。

**移植进度（2026-12-08）**：17 个独立修复中 13 个已进 `75dbb4aea`（Application invoke 两项、Error、ByteArray、Capabilities 两项、GlowFilter / DropShadowFilter、Context3D、LoaderInfo、TextField scroll、TextEngine 字体名、DisplayObjectRenderer 文本偏移、File 尾部分隔符），`tc.py` exit=0，远程 CI 通过。

剩余 4 个暂缓，原因是本地文件是上一代实现，上游修复建立在重写后的结构上，需整体对齐文件而非逐行移植：

| 提交 | 本地现状 |
|---|---|
| `0cb5b2711` / `d79e9f618` Dictionary 弱键 | 本地 `Dictionary.hx` 是 `@:multiType(K)` 版本，没有 `weakMap` / `WeakMap`；上游 9.6.0 已重写为 `#if cpp` 双 map 结构。`weakKeys` 在本地 cpp 上实际不生效。 |
| `2341fb46b` / `0e2ead81e` Keyboard keyCode | 本地只有 `__convertKeyCode`，default 直接 `cast key` 透传；上游重写成了大 switch 映射表。非 ASCII 键与 `0x40000000` 位标记的 SDL keycode 在本地仍会原样透出。 |

### 5.3 P2：运行期验证

本次改的就是渲染路径，回归面包括：
- 拆分渲染线程（`lockRender`）：已实机通过
- 无限 FPS / 固定步长两种帧模型
- 分辨率缩放、窗口 resize、全屏切换
- GL 批处理（quad / tile / triangle）与纹理上传
- Android 的 surface 重建、`PauseRendering` / `ResumeRendering`

---

## 6. 决策原则（后续合并必须遵守）

### 6.1 冲突处理顺序

1. **先判断收益大小**，不要机械二选一。
   - 正确性 / 安全性修复 > 性能特性 > 实现简洁 > 保持旧行为。
   - 上游的新修复（越界检查、资源释放、ABI 对齐）优先保留。
   - NF 的渲染特性（批处理、渲染线程、帧时间线）优先保留，因为这是 NF 的差异化价值。
2. **能合并就合并**，把两边的改动叠在一起，而不是选一边丢一边。
   - 典型：上游给函数加锁、NF 给同一函数加线程包装 → 两层都留。
   - 典型：上游重构了数据结构、NF 重构了调用方式 → 用上游的结构 + NF 的调用。
3. **完全无法合并才列清单询问用户**。
   - "无法合并"的定义：两边语义互斥（同一变量两种含义）、或架构互斥（两套主循环、两套 GC 队列）且融合成本明显超过收益。
   - 清单要给出：冲突点、两边方案、各自代价、推荐选项。不要只抛问题。

### 6.2 代码规范

- 注释只写功能描述和"为什么必须这么写"（非显然的坑），不写修改历史。
- 修 bug 做通用修复，禁止按具体资源/文件名写特判。
- 移植类问题的判据是"对齐参考实现的代码语义"，不是"让这个用例看起来对"。

### 6.3 验证纪律

- 改完 Haxe 代码至少跑一次 `tc.py`；改完原生代码必须跑 `build-lime-merge-ndll.sh`。
- 改完 `OpenGLBindings.cpp` 等带平台 `#ifdef` 的 C/C++ 文件，还要跑 `ifdef_check.py <file> --all`：本地 Windows 构建只覆盖桌面 GL 分支，GLES3 分支的损坏要靠它发现。
- 编译错误优先怀疑依赖版本（子模块 pin），其次才是合并代码。
- 不要用 `lime test windows` 验证合并结果——它会用安装库的 ndll，看不到合并树的改动。必须用 `build-nf-merged.sh`。

---

## 7. 环境陷阱

| 陷阱 | 说明 |
|---|---|
| `reg.exe` 被黑名单 | 沙盒拦 MSVC 探测，必须手动注入 INCLUDE/LIB/PATH（脚本已做） |
| `shutil.rmtree` 删 junction | 会递归删目标内容。删链接用 `os.rmdir` |
| submodule gitdir 路径 | worktree 里 `.git/modules/...` 路径可能指向 `git-old-20261126`，`submodule update` 会失败，需手动 clone |
| `git apply --3way` 跨仓库 | 两条线无共同祖先，index 行无效，用 `--reject` + 手工补 |
| 引擎 obj 目录 Permission denied | 有别的 `haxe.exe` 在跑；手动 `mkdir -p` 后增量重跑即可，不要杀进程 |
| 沙盒不能跑完整构建 | 只能靠 `_build/*.sh` 注入环境的方式；普通 `lime build` 会卡在 MSVC 探测 |
| Windows 编不到 GLES3 分支 | `OpenGL.h` 按平台定义 `LIME_GLES3_API`，Windows 桌面构建不定义，`#ifdef LIME_GLES3_API` 内的代码本地永远编不到，损坏只在 Linux / Android / iOS 暴露。改完 `OpenGLBindings.cpp` 必须跑 `ifdef_check.py`，不能只看本地 ndll 是否通过 |
| arm64 macOS runner 抢不到 | `macos-latest`（arm64）经常连续多次返回 `The job was not acquired by Runner of type hosted`，重跑也没用。三个 macOS job（mac / android / ios）统一用 `macos-15-intel`：Intel 4 核 / 14 GB，容量宽松，交叉编译 arm64 产物与 arm64 runner 相同，与全量 `main.yml` 的做法一致 |

---

## 8. 关键文件索引

| 路径 | 作用 |
|---|---|
| `D:/NF-forks/lime/project/src/backend/sdl/SDLWindow.cpp` | 窗口 + GL 上下文 + 渲染线程握手（合并时改动最大） |
| `D:/NF-forks/lime/project/src/graphics/RenderThread.cpp` | 渲染线程核心（`WaitForFrame` / `ContextState`） |
| `D:/NF-forks/lime/project/src/graphics/opengl/OpenGLBindings.cpp` | GL 绑定 + 批处理 + 对象注册表 |
| `D:/NF-forks/lime/project/src/backend/sdl/SDLApplication.cpp` | 主循环（帧相位 / GPU / ADPF 采样已接入） |
| `D:/NF-forks/lime/project/lib/openal-files.xml` | openal 编译配置（C++20） |
| `D:/NF-forks/lime/project/lib/spng-files.xml` | spng + zlib-ng 路径 |
| `D:/NF-forks/lime/project/lib/pixman-files.xml` | pixman 源文件列表（8.4.0 已恢复 region64f / riscv） |
| `D:/NF-forks/openfl/src/openfl/display/_internal/Context3DGraphics.hx` | 批处理收集（9.5.0 重写） |
| `D:/NF-forks/openfl/src/openfl/display/Stage.hx` | 舞台缩放 / render target |
| `F:/FNF-NovaFlare-Engine/_build/build-lime-merge-ndll.sh` | lime 原生构建 |
| `F:/FNF-NovaFlare-Engine/_build/build-nf-merged.sh` | 引擎 + 合并库构建 |
| `D:/NF-forks/_tools/hxrepo` | 虚拟 haxelib 库（只替换 lime/openfl） |

---

## 9. 新会话恢复步骤

1. 读本文 + `.workbuddy-ai/memory/2026-12-07.md`、`.workbuddy-ai/memory/2026-12-08.md`。
2. `git -C D:/NF-forks/lime log --oneline -5`、`git -C D:/NF-forks/openfl log --oneline -5` 确认没有新提交。
3. 跑一次 `tc.py` 确认基线仍绿。
4. 按第 5 节优先级挑一项开始；每完成一项，先跑编译再提交。
5. 提交信息写"做了什么"，不写"怎么折腾出来的"。
