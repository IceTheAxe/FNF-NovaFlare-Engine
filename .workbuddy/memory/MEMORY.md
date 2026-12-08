# NovaFlare Engine 项目长期记忆

## 工具链与构建
- NF 的 Haxe 工具链在 `D:/HaxeToolkit`（haxe 4.3.7，haxelib 仓库 `D:/HaxeToolkit/haxe/lib` 含全部 NF 依赖，flixel 为 NovaFlare-Engine-haxelib fork）。系统 PATH 上的 C 盘 HaxeToolkit 缺 NF 依赖，不可用
- 项目目录下的 `.haxelib` 是炸的（结构损坏、modcharts 报错），**勿依赖、也不要再纠结修复**——用户明确：不知道为什么就是用不了，以后有空再探索即可
- **约定：编译/语法检测优先用环境变量 `export HAXELIB_PATH=D:/HaxeToolkit/haxe/lib` 指定 haxe 库，别用 `haxelib setup` 直接切换全局库**（命令级生效、无全局副作用）。
- 纯语法/类型检查命令（不触发 MSVC）：`cd F:/FNF-NovaFlare-Engine && export HAXELIB_PATH=D:/HaxeToolkit/haxe/lib && "/d/HaxeToolkit/haxe/haxe.exe" "export/release/windows/haxe/release.hxml"`（hxml 为 lime 构建产物，含全部 classpath/define）
- 从 `Project.xml` 直接生成 hxml：`haxelib run lime display Project.xml windows`（`display` 只收 1–2 个参数，别加 `haxe`），末尾追加 `--no-output`；必须保留 `-cpp`。上游新代码需先跑 `tools/setup-novaflare-render-dependencies.ps1 -Component ImageCoordinates` 给 flixel/lime 打补丁，否则 ImageCompression 宏报错；补丁文件是 CRLF，需在相关 haxelib 仓库设 `apply.ignoreWhitespace=change`。
- 上游仓库不含 `tools/origin-editor-layouts/`（外部 assets pack），类型检查需临时从本地分支取；完整构建/运行仍需该资源包。
- **C++ 构建前必须给 hxcpp 打 NovaFlare 补丁**（haxelib 对齐后是纯净上游 pin，缺 `__hxcpp_novaflare_configure_generational_gc`）：`HAXELIB_PATH=D:/HaxeToolkit/haxe/lib` 下跑 `tools/setup-novaflare-render-dependencies.ps1 -Component GenerationalGC`。直接跑会命中 E: 的 libhxcpp 6.0.0 而报 revision 不符。补丁会改 `toolchain/common-defines.xml` → 触发全量重编（冷构建约 50 min，之后增量约 4 min）。
- 一键 release 构建：`export HAXELIB_PATH=D:/HaxeToolkit/haxe/lib && bash _build/build-nf-release.sh`（脚本内注入 MSVC/SDK 的 INCLUDE/LIB/PATH）；产物 `export/release/windows/bin/NovaFlare Engine.exe`。
- 完整构建（历史完整流程，日常语法检查不必改全局配置）：`haxelib setup D:/HaxeToolkit/haxe/lib` → `haxelib run hmm install` → `lime setup` → `lime test windows`

## CI（.github/workflows，2026-12-01 从 main 补回）
- 架构：`build.yml` 是唯一 worker（workflow_call，按 `inputs.name` 在 `Resolve platform extras` 里给平台差异），`build-all.yml`（PR/手动全矩阵）、`MobileBuild.yml`（push→Android+iOS）、`release.yml`（发布链，`release_commit` 钉版本提交）都 `uses: ./build.yml`；`hxcpp-cache.yml` 只做缓存查看/prune。
- 矩阵目标名固定为 `Windows / Linux / Linux ARM64 / macOS ARM64 / macOS x86_64 / Android / iOS` —— 改名必须同步改 `Resolve platform extras` 的 case。
- 编译前必跑 `setup-novaflare-render-dependencies.ps1 -Component ...` + `haxelib run lime rebuild <target>`；desktop/android 还要 `setup-origin-editor-layouts.ps1` + `-DORIGIN_ASSETS_PATH`（`origin_editors` 定义是 `desktop || android`，仓库里没有布局，**不存在 `no-origin-editors` define**）。
- 仓库判断用 `NovaFlare-Engine-Concentration/FNF-NovaFlare-Engine`（origin 是 `IceTheAxe/...` fork）；hxcpp 缓存 10GB 配额靠 rolling key + `hxcpp-cache.yml` prune 收敛。
- **artifact 体积别和 release zip 直接比**：upload-artifact 的 zip 是 Stored（0% 压缩），650MB artifact ≈ 解压后大小；release.yml 用 `zip -9` 后才是 459MB。内容一致，不是多打包了东西。
- **Linux ARM64 目标必须跑 ARM runner**：lime 的 linux 平台不认 `-arm64`（只支持 mac/ios/android），x86_64 上 `lime rebuild linux -arm64` 会落到 hxcpp 的 `-m32` 兜底，缺 32 位 libc 头直接失败。要么换 `ubuntu-24.04-arm`（public repo 免费），要么交叉编译。
- macOS 目标的 `Resolve macOS SDK version` 必须排在 `lime rebuild` **之前**，否则 hxcpp 把 SDK 猜成 `macosx26`（缺次版本），`xcrun` 报 `SDK "macosx26" cannot be located`。
- Android 的 rebuild 参数用两段式 `lime rebuild lime android`；单独 `android` 在 CI 上会被当成项目目录吃掉，报 `Incorrect number of arguments for command 'rebuild'`。

## 重搬与版本策略（2026-11-26 用户决策）
- 一律「以上游为主」：先本地提交存档，再从纯净 `upstream/main` 起新分支，本地特色后面补，不直接 merge 分叉历史。
- 当前重搬分支 `remigrate/upstream-3da8af7c`（基于上游 `3da8af7c`），版本号 `1.2.5`（第二行 4.0）；本地全部历史与存档提交在 `main`（存档提交 `24db34dc`），重搬前 HEAD 备份在 `backup/pre-upstream-remigrate-20261126`。
- `D:/HaxeToolkit/haxe/lib` 已按上游 `hmm.json` 全量对齐 43 个 git 依赖（lime 8.3.0 / openfl 9.5.0 / flixel 5.9.0 / hxcpp 4.3.2-new / polymod 5afc55d）。**本地 lime 8.4.0、openfl 9.6.0、hxcpp 改版已废弃**；等 lime 8.4.0 / openfl 9.6.0 正式版发布后，再把本地改动并到正式版上。
- 更新依赖不要用 `haxelib git` 直连 GitHub（会卡死）；用 gh-proxy + `git clone`/`checkout` + 写 `.current=git`。lime 子模块清理会卡死，整目录改名后重新克隆更稳。

## 协作约定
- 引擎运行/画面测试由用户负责，agent 只做语法检查（Haxe 阶段）
- Haxe 条件编译结束符是 `#end`，不是 `#endif`
- `source/options/groupData/GamePlayGroup.hx` 有用户自己的改动（fixLNL），勿覆盖

## 架构要点
- 源码包结构：`games.backend.*`（Song/WeekData/PlayState）、`general.backend.*`（ClientPrefs/Mods/Language 在 general/backend/language/）、`options.*`（选项系统，Option ctor 为 `new(follow, variable, type, ?data)`）、`substates.*`、`win8.*`（Panel 浮出层体系，GameplayChangersSubstate 与 PauseDebugCharm 在用）
- 根 `source/import.hx` 做全局隐式导入（MusicBeatSubstate/Paths/ClientPrefs/Language/PlayState 等无需显式 import）
- 暂停菜单三形态：`pauseType` = "NF" → NewPauseSubState；"Psych" → LegacyPauseSubState；"FE" → PauseSubState（NF 默认风格）
- 歌曲署名取数统一走 `games.backend.SongCredits`（forPlayState/getArtist/getCharter）
- FE（Frozen Engine）源在 `J:/FNF-FrozenEngine`，是 NF 的上游参考之一
- 移动端文件选择是**双通道**：`mobile.ui.MobileFileDialog`（HaxeUI 自绘，管 SAVE/DIRECTORY/App 目录浏览）+ `mobile.backend.DocumentPicker`（系统 ACTION_GET_CONTENT，管从任意位置导入）。对外的统一出口是 `developer.editors.EditorFileReference`（Android 上劫持 openfl `FileReference.browse/save`），编辑器调用方不直接碰这两者
- Android 原生扩展一律内联：`<java path="source/mobile/android/java">` + `<config:android extension="...">`（crash/input/documentpicker 三处）。lime 的扩展 `onActivityResult` 必须 `return true`，返回 false 会中断后续扩展的转发

## 待办（2026-12-07）
- **1.2.5 正式版 bug 修复需要喂给 fix 分支**（用户明确要求，先记着）。提交 `3b8a782b`（分支 `remigrate/upstream-3da8af7c`），涉及 11 个文件：`OriginFunkinConfig.hx`（默认 novaflare / auto 兼容）、`Project.xml`（FLX_NO_DEBUG unless=debug）、`FreeplayState.hx`（Accept 守卫 + 搜索框回车防误触）、`ModsMenuState.hx`（ESC 按 isFreePlay 分流）、中英文 `Gameplay/Skin` 文案、`NovaSetup/FunkinMods-{ZH,EN}.md`。挑到 fix 分支时按文件清单整体搬，别只挑一部分。
