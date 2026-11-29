# NF Mobile 宽屏模式 + 安全区适配（参考 FE 移动版）

## Context

NF 手机端目前是固定 1280×720 画布 + flixel 默认 RatioScaleMode：宽屏手机（19.5:9 / 20:9 / 21:9）左右黑边，且刘海/挖孔/Home 条可能遮挡贴边 UI（FPS、暂停按钮、虚拟按键等）。FE 移动版已有一套成熟方案，用户要求参考 FE 移植。

**可行性已验证**：
- NF 的 lime fork（IceTheAxe/lime NF-Lime-8.4.0）已内置 `System.getDisplay(0).safeArea` 全链路：`Display.hx:80` 字段、`System.hx` Android 分支走 JNI `GameActivity.getDisplaySafeAreaInsets`、Java 模板含 DisplayCutout 代码 —— 与 FE 用的是同一 API，直接可用。
- NF flixel fork（5.9.0）的 `BaseScaleMode` 与 FE 的 6.2.1 同构（`onMeasure` 重置 `FlxG.width` 到 initialWidth → `updateGameSize`/`updateGamePosition` 可覆写）。
- NF `Main.hx:192-199` 的 gameConfig 已把 width/height 算成窗口比例画布，只是 `Main.hx:256` 硬编码 1280×720 没用上。
- openfl fork 的 `setLogicalSize`（分辨率设置）保持窗口比例，与宽屏 fill 模式不冲突，无需特殊处理。
- Origin 兼容层的 FullScreenScaleMode/ScreenUtil **不动**（只服务 Origin 模式）。

## 实现步骤

### 1. 新文件 `source/mobile/backend/MobileScaleMode.hx`
从 FE 移动版 `source/mobile/backend/MobileScaleMode.hx` 原样移植（含版权头，包名同为 `mobile.backend`）：`wideScreen && allowWideScreen` 时 `super.updateGameSize()`（铺满）+ `updateGamePosition` 归零；否则按画布比例信箱居中。

### 2. 新文件 `source/mobile/backend/SafeArea.hx`
从 FE 移动版 `SafeArea.hx` 移植，两处 NF 适配：
- `get()`（画布域）：同 FE —— 仅 wideScreen 非零，叠加 `edgeSafeOffset`，异常读数兜底。
- `getStage()`（stage 域）：**NF 差异** —— FE 直接返回物理 px，NF 需乘 `stage.stageWidth / win.width` 折算成 stage 逻辑坐标（NF 有 setLogicalSize 分辨率体系）；且**不 gate wideScreen**：stage 域对象（FPSViewer/Watermark/虚拟鼠标辅助条）在 16:9 信箱模式下也贴窗口边缘，同样会被刘海挡住。

### 3. `source/general/backend/ClientPrefs.hx`
`#if mobile` 块（L48-52，autoOrientation 旁）加两个字段：
```haxe
public var wideScreen:Bool = false;
public var edgeSafeOffset:Int = 0; // 安全区额外内缩（画布 px），仅 wideScreen 下叠加生效
```

### 4. `source/Main.hx`（启动画布 + scaleMode 接线）
- `setupGame()` 创建 FlxGame 前预读存档（FE 模式，`FlxG.save` 是静态初始化的可直接用）：
  ```haxe
  #if mobile
  FlxG.save.bind('controls_v4', CoolUtil.getSavePath());
  var wideScreen:Bool = FlxG.save.data != null
      && Reflect.hasField(FlxG.save.data, 'wideScreen')
      && cast FlxG.save.data.wideScreen;
  #end
  ```
- `Main.hx:256` 的 FlxGame 创建：mobile 下宽屏时传 `gameConfig.width/height`（已算好的窗口比例画布），否则与桌面一致 1280×720；桌面/旧 openfl 分支行为不变。
- 主模式 `addChild(flxGame)` 后加 `#if mobile FlxG.signals.postGameStart.addOnce(() -> FlxG.scaleMode = new MobileScaleMode()); #end`（Origin/Codename 早退分支不接）。

### 5. `Project.xml`
android config 区（L257-265 附近）加 `<config:android layoutInDisplayCutoutMode="shortEdges" />` —— 允许画面延伸进刘海区，否则 safeArea 恒 0（FE Project.xml:291 同款）。

### 6. `source/options/groupData/GraphicsGroup.hx`
照 `autoShaderConversion`（L66-70）的 `#if mobile` 模式加两项：
- `wideScreen` BOOL，`option.onChange = () -> FlxG.scaleMode = new MobileScaleMode();`（即时切换信箱/铺满；画布真正变宽需重启，tip 说明）
- `edgeSafeOffset` INT `[0, 80]`，无 onChange（下个界面生效）

### 7. 语言文件（4 语言 × 2 文件）
`assets/shared/language/{Chinese,English,Spanish,Portuguese (Brazil)}/options/Graphics.lang` 和 `optionTips/Graphics.lang` 追加 `wideScreen` / `edgeSafeOffset` 的名称与说明。⚠️ NF lang 文件末行缺换行，追加前先补 `\n`（memory 已知坑）。

### 8. `source/games/objects/StrumNote.hx` — centerStrum 宽屏适配
硬编码 `320 / 960 / 640` → `FlxG.width / 4`、`FlxG.width * 3 / 4`、`FlxG.width / 2`（1280 下数值完全一致，16:9 零变化）；middleScroll 的两个对手分支同步。轨道组保持在对称的屏幕四分点。

### 9. 安全区消费点（全部 `#if mobile` 内联偏移）

| 位置 | 现状 | 域 |
|---|---|---|
| `games/PlayState.hx` 触摸暂停按钮 `TouchSpriteButton(2,2)` | 左上角 | canvas `get()` top/left |
| `games/objects/JudgementCounter.hx`（x=10 左缘） | 左侧中部 | canvas `get()` left |
| `states/mainMenuState/MainMenuState.hx:318,324` 两个版本行（12, height-44/-24） | 左下角 | canvas `get()` left/bottom |
| `developer/display/FPSViewer.hx:92-93`（每帧定位） | 窗口左上 | stage `getStage()` |
| `Main.hx` Watermark（stageHeight-5 底部） | 左下角 | stage `getStage()` |
| `mobile/input/VirtualPointerOverlay.hx:447-480` layout() 四角按钮 | 窗口四角 | stage `getStage()`（NF 特有，16:9 下也生效） |
| `mobile/flixel/FlxVirtualPad.hx` 默认锚位（`FlxG.width-132` 等贴边偏移） | 屏幕边缘 | canvas `get()` 叠加 right/left/bottom（自定义拖拽存档坐标不改） |
| `mobile/flixel/FlxHitbox.hx` 分区矩形 | 全屏比例 | canvas `get()` 叠加（轻内缩） |
| `options/OptionsState.hx` 左侧 navi 栏 | 左缘 | canvas `get()` left |

### 已知取舍（与 FE 一致，tip 中说明）
- wideScreen 运行时切换：scaleMode 立即切换（铺满↔信箱），画布尺寸变化需重启游戏。
- 自定义 Pad 布局存的是绝对坐标，宽屏开关切换后需重新摆一次。
- 16:9 模式画布域安全区恒 0（画布够不到刘海）；stage 域仍生效。
- 与 FE 的差异仅两处：`getStage()` 折算逻辑坐标且不 gate（NF 有 setLogicalSize），虚拟 Pad/Hitbox 做了 FE 没做的安全区内缩。

## 验证
1. haxelib-switch 确认指向 D 盘仓库（NF）。
2. 类型检查而非全量编译（多会话并行安全）：按 memory `nf-typecheck-lime-display` 的方法（lime display windows + `haxe --no-output`）验证编译通过。
3. 桌面回归风险：所有改动都在 `#if mobile` 分支或 16:9 下数值不变的路径，桌面不受影响。
4. 真机验收由用户进行：横屏手机开宽屏确认铺满、轨道四分点分布、刘海不挡 FPS/版本行/暂停按钮/虚拟键、分辨率预设与宽屏共存正常。