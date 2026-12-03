# NovaFlare 移动端文件选择器集成方案（基于 FE Mobile 考察）

> 2026-12-01。考察对象：`D:/FNF-FrozenEngine-Moblie` 分支 `feature/mobile-file-picker`
> （提交 552c78e3，2026-10-28）。目标：让 NF 的 Android 端能调系统文档选择器，
> 补齐「从系统任意位置导入一个文件」的能力。

## 0. 结论

1. **FE Mobile 的底层选型可用，但不能直接照搬**：`extension-document-picker` 的 Java 实现
   有 3 个会直接毁掉导入流程的缺陷（见 §2），其中 `available()` 当缓冲区大小那条会让
   App 在选择云盘文件时**死循环卡死**。
2. **NF 不需要引入 haxelib 依赖**。NF 已有 `<java path="source/mobile/android/java" />` +
   `<config:android extension="...">` 的内联扩展先例（crash / input 两个），把库的 2 个
   Java 文件收编进来 + 改包名，比装 haxelib 更省事，也不影响 `hmm install` 对齐。
3. **NF 不是「没有文件选择器」，而是缺「系统选择器」这一路**。`mobile.ui.MobileFileDialog`
   已经是一套可用的 HaxeUI 自绘浏览器（Android），`EditorFileReference` 已经把 openfl
   `FileReference` 劫持到它上面，所有编辑器调用方零感知。集成的正确姿势是**给它加一个
   出口**，而不是替换它。
4. iOS 暂不做：`origin_editors` 定义为 `if="desktop || android"`，编辑器在 iOS 根本不编译。

---

## 1. FE Mobile 做了什么

### 1.1 架构

| 层 | FE 实现 | 说明 |
|---|---|---|
| 扩展库 | `extension-document-picker`（fork `TieGao/...` 分支 `fe-patches`，v1.0.1） | MIT，Android JNI + iOS CFFI |
| 选择器 | Android `Intent.ACTION_GET_CONTENT` + `CATEGORY_OPENABLE`，`type="*/*"` | 不按扩展名过滤，后缀由 FE 侧校验 |
| 落盘 | `FileUtils.saveUriToCacheFile` → `context.getCacheDir()` | 回调的是**普通文件路径**，可直接 `File.getContent` |
| Haxe 入口 | `FileReferenceCustom.browseEx()` 的 `#elseif mobile` 分支 | 替换原来的一行 `return false` |
| 线程 | JNI 回调只写 `_pendingKind/_pendingPath`，GL 线程 `flushAll()` 才 `dispatchEvent` | 关键设计，见 1.3 |
| 取消 | 库侧回调 `null` → `_pendingKind = 2` → 派发 `Event.CANCEL` | 原版不回调取消，FE 补的 |

### 1.2 FE 打的库补丁（`fe-patches`）

- **Android 取消回调**：原版 `RESULT_CANCELED` 完全不回调，Haxe 侧会永远挂在
  `completed == false`，后续所有 open 都被互斥挡掉。补成 `callback.call1("callback", null)`。
- **Android `CATEGORY_OPENABLE`**：避免返回不可打开的 URI。
- **iOS keyWindow**：`[UIApplication sharedApplication].keyWindow` 在 iOS 13+ scene 时代可能
  为 nil，改遍历 `connectedScenes` 取 foreground-active 的 keyWindow。
- **iOS delegate 保活**：`UIDocumentPickerViewController.delegate` 是 weak，改成静态强引用。

### 1.3 线程模型（最值得抄的一处）

`DocumentPicker.pick()` 的 Java 回调跑在 **Android UI 线程**，不是 hxcpp 的 GL 线程。
直接在回调里碰 `File.getContent` / Flx 对象 = 未定义行为。FE 的做法：

```
JNI 线程: onPicked(path) → 只写 _pendingPath / _pendingKind
GL 线程:  宿主 update() 里 FileDialogHandler.flushAll() → 读标记 → dispatchEvent(COMPLETE)
```

FE 是在**每个使用点的 update() 里手调** `flushAll()`（ChartingState:883、NewChartDialog:172、
PreloadListSubState:211、BootDataState）。NF 有更干净的挂点（见 §4.3 Step 3）。

---

## 2. FE 方案的三个硬伤（集成前必须修）

### 2.1 `available()` 当缓冲区大小 → 0 字节 buffer → 死循环 🔴

`FileUtils.saveUriToCacheFile`：

```java
int bytesAvailable = inputStream.available();
int bufferSize = Math.min(bytesAvailable, maxBufferSize);
final byte[] buffers = new byte[bufferSize];      // 可能是 0
while ((read = inputStream.read(buffers)) != -1) { ... }
```

`ContentResolver.openInputStream()` 对 **ContentProvider 流**（云盘、网盘、压缩流、
部分第三方文件管理器）常返回 `available() == 0`。此时 `bufferSize = 0`，
`read(new byte[0])` 永远返回 `0`（不是 `-1`）→ **while 死循环，主线程卡死，App 假死**。

本地 `Download` 目录常返回真实大小，所以本地文件没事——这正是它没被发现的原因。
修法：固定 64 KiB buffer，忽略 `available()`。

### 2.2 `uri.getPath()` 当文件名 → 丢扩展名 🔴

```java
String path = uri.getPath();
String name = path.substring(path.lastIndexOf("/") + 1);
```

`ACTION_GET_CONTENT` 返回的是 `content://` URI：

| Provider | `uri.getPath()` | 得到的文件名 |
|---|---|---|
| Downloads（系统文件管理器选 Download 里的文件） | `/document/msf:1000000234` | `msf:1000000234` ❌ |
| MediaStore | `/file/1234` | `1234` ❌ |
| 部分第三方管理器 | `/document/primary:Download/song.sm` | `song.sm` ✅ |

**丢扩展名会直接毁掉 FE 自己的导入流程**：`ChartConvertCore.detectFormat(path)` 完全靠
`path.substr(lastIndexOf('.')+1)` 判格式，拿到 `msf:1000000234` 会抛
`Unsupported chart file`。NF 侧同理（Open Chart / V-Slice 转换都靠后缀）。

修法：用 `ContentResolver.query()` 读 `OpenableColumns.DISPLAY_NAME`，拿不到再退回
`uri.getLastPathSegment()`（去掉 `xxx:` 前缀），最后按 MIME 补扩展名。

### 2.3 缓存文件名同名覆盖 🟡

`new File(context.getCacheDir(), name)` —— 同名文件直接覆盖。如果上一次选的文件还被
后续流程引用（比如 `.osz` 导入后延迟读音频），会被下一次选择悄悄换掉。
修法：冲突时加 `_1`/`_2` 后缀，或每次用独立子目录。

> 另外：iOS 那条线（CFFI ndll + `<ndll if="ios">`）NF 用不上，见 §0.4。

---

## 3. NF 现状

### 3.1 已有的链路（Android）

```
编辑器调用方（CharacterEditorState / DialogueEditorState / psych104 ChartingState ...）
        │  统一用 openfl FileReference 的 API：browse(filters) / save(data, name)
        ▼
developer.editors.EditorFileReference            ← #if android 才有实现
        ├── browse()  → MobileFileDialog.choose({mode: OPEN})
        └── save()    → MobileFileDialog.choose({mode: SAVE}) → File.saveBytes
        ▼
mobile.ui.MobileFileDialog（HaxeUI 自绘全屏浏览器）
        · OPEN / OPEN_MULTIPLE / DIRECTORY / SAVE 四种模式
        · 纯 sys.FileSystem.readDirectory 逐层浏览
        · 宿主是 FlxSubState（MobileFileDialogModal），处理 BACK 键 / persistentUpdate
        ▼
sys.FileSystem / sys.io.File（直接读写普通路径）
```

`developer.editors.psych104.FileDialogHandler` 是 Psych 1.0.4 移植的那套壳，
底层用的也是 `EditorFileReference`（`FileReferenceCustom extends EditorFileReference`），
所以两条编辑器线共用同一个选择器。

### 3.2 能力边界

| 能力 | 现状 |
|---|---|
| 浏览 App 数据根（`/storage/emulated/0/.NovaFlare Engine/`，cwd 由 `Main.setupMobileStorage` 设定） | ✅ |
| 逐层上翻到 `/sdcard` 全盘 | 🟡 能，但要手点 4+ 层；依赖 `MANAGE_EXTERNAL_STORAGE` 已被用户授权 |
| 保存 / 选目录 | ✅（系统选择器做不到这两件事，这是 MobileFileDialog 不可替代的部分） |
| 系统「最近文件」/ 搜索 / 缩略图 | ❌ |
| 云盘（Drive / OneDrive / 坚果云） | ❌ MANAGE 权限对虚拟文件无效 |
| USB OTG / 其他 App 的 SAF 授权目录 | ❌ |
| 用户拒绝「所有文件访问」时 | ❌ 整个 `/sdcard` 不可读，选择器基本废掉 |
| iOS | ❌ 无实现（但编辑器也不编译） |

> 权限核对：NF 的 `Project.xml` **没有**写任何 `<config:android permission>`，
> 走的是 lime 8.3 默认 16 条，其中已含 `MANAGE_EXTERNAL_STORAGE` /
> `READ_EXTERNAL_STORAGE` / `WRITE_EXTERNAL_STORAGE`。`export/release/android` 里
> 2026-10-13 的旧 APK 清单可佐证。**不要**照抄 FE 那 12 条显式声明——
> lime 的 `getArrayString("android.permission", [...])` 是替换语义，抄漏会把默认项挤掉。

### 3.3 编辑器入口现状（psych104 ChartingState）

- ✅ mobile 已开放：`Psych to V-Slice...`、`V-Slice to Psych...`、`Update (Legacy)...`、
  `Open Autosave...`、`Reload Chart`、`Save`（走 `StorageUtil.saveContent` → `saves/`）、
  `Save Events...`（同）
- ❌ 被 `#if !mobile` 关掉：`New`、`Open Chart...`、`Open Events...`、`Save as...`、
  `Save (Legacy)`、`Save as (Legacy)...`、`Save (V-Slice)...`
- 说明：关闭原因是沿用 Psych Mobile 的取舍，**不是**技术限制——`fileDialog.open()` 在
  Android 上已经能工作（`V-Slice to Psych` 就在用）。

NF 没有 Import Chart（外部格式转换）功能，`ChartConvertCore` 那套只在 FE 里存在。

---

## 4. 集成方案

### 4.1 两条路线

| | A. haxelib 依赖（FE 同款） | B. 内联 Java（推荐） |
|---|---|---|
| 接入 | `haxelib git extension-document-picker <fork> fe-patches` + `<haxelib ... if="mobile"/>` | 2 个 java 文件放进 `source/mobile/android/java/` + 1 行 `<config:android extension>` |
| 环境 | 要动 `D:/HaxeToolkit/haxe/lib`（NF 的 pin 仓库），CI/新机要跑 setup | 零外部依赖，跟着仓库走 |
| 补丁 | 要维护 fork 分支 | 直接改本仓库文件 |
| 风险 | `hmm install` / 重搬上游时容易掉 | 与 crash/input 扩展同构，已被验证 |

**选 B**。包名改成 `org.novaflare.documentpicker`，避免和 lime 的
`org.haxe.extension` 命名空间搅在一起（lime 升级时不会撞）。

lime 的 `GameActivity` 用 `<config:android extension>` 声明列表初始化 `extensions`，
`onActivityResult` 是 `if (!ext.onActivityResult(...)) return;` —— **返回 false 会中断转发**。
`Extension` 基类默认返回 `true`，NF 现有 `CallbackUtil` 也返回 `true`，所以追加
DocumentPicker 不会和它们互相吞事件（这一点 FE 的方案文档里没提，值得记一笔）。

### 4.2 目标架构

```
EditorFileReference.browse()/save()
        ▼
MobileFileDialog（HaxeUI）
    ┌───────────────┴───────────────┐
    │ 「系统文件…」按钮              │ 原有目录树 / SAVE / DIRECTORY
    ▼                               ▼
mobile.backend.DocumentPicker    sys.FileSystem（保持原样）
  · pick(extensions, cb)
  · JNI → 写 pending
        ▼
mobile.backend.MobileCallbackQueue.flush()
  · FlxG.signals.postUpdate 全局挂一次
  · GL 线程派发 → cb(path | null)
```

设计原则：**系统选择器只加一个出口，不改任何调用方**。`EditorFileReference` 的
browse/save、psych104 的 `FileDialogHandler`、8 个 origin 编辑器全部零改动获益。

### 4.3 实施步骤

#### Step 1 — 收编 Java（`source/mobile/android/java/org/novaflare/documentpicker/`）

- `DocumentPickerExtension.java`：静态 `pick(String[] types, HaxeObject cb)`，
  `ACTION_GET_CONTENT` + `CATEGORY_OPENABLE`，`PICKER_REQUEST = 50000`；
  `onActivityResult` 保持 `return true`（见 §4.1 的语义说明），取消时 `call1("callback", null)`。
- `DocumentPickerFiles.java`（替代 `FileUtils`）：
  - **`queryDisplayName()`**：`ContentResolver.query` 读 `OpenableColumns.DISPLAY_NAME`，
    兜底 `getLastPathSegment()` 去 `xxx:` 前缀，仍无扩展名则按
    `MimeTypeMap.getExtensionFromMimeType(getType(uri))` 补。
  - **固定 64 KiB buffer**，不用 `available()`。
  - 同名冲突加 `_1`/`_2` 后缀。
- `Project.xml` 追加：
  ```xml
  <config:android extension="org.novaflare.documentpicker.DocumentPickerExtension" if="android" />
  ```
  （`<java path="source/mobile/android/java" />` 已在，无需动。）

#### Step 2 — Haxe 桥（`source/mobile/backend/DocumentPicker.hx`）

```haxe
package mobile.backend;

#if android
import android.jni.JNICache;
#end

/** 系统文档选择器。回调落在 Java UI 线程，只入队；GL 线程由 flush() 取出派发。 */
class DocumentPicker
{
	#if android
	static var _pick:Dynamic = JNICache.createStaticMethod(
		'org/novaflare/documentpicker/DocumentPickerExtension', 'pick',
		'([Ljava/lang/String;Lorg/haxe/lime/HaxeObject;)V');

	static var _pending:Array<Null<String>> = [];   // null = 用户取消
	static var _callback:String->Void;

	public static function pick(?types:Array<String>, cb:String->Void):Void
	{
		if (_callback != null) return;              // 同时只允许一个
		_callback = cb;
		_pick(types == null ? [] : types, {callback: onPicked});
	}

	// Java UI 线程：只入队
	static function onPicked(path:String):Void
	{
		_pending.push(path);
	}

	public static function flush():Void
	{
		if (_pending.length == 0) return;
		var batch = _pending;
		_pending = [];
		var cb = _callback;
		_callback = null;
		for (path in batch) if (cb != null) cb(path);
	}
	#else
	public static function pick(?types:Array<String>, cb:String->Void):Void cb(null);
	public static function flush():Void {}
	#end
}
```

> `types` 参数在 Android 侧被忽略（Java 固定 `*/*`），传扩展名列表只为将来 iOS 复用。

#### Step 3 — 全局 flush 挂点（`source/Main.hx`）

在 `init()` 里 `setupGame()` 之后：

```haxe
#if android
FlxG.signals.postUpdate.add(mobile.backend.DocumentPicker.flush);
#end
```

比 FE 的散点式（四个 state 各自手调 `flushAll()`）稳：新加使用点不会漏挂。
若 `FlxG.signals` 在此时尚未就绪（`setupGame()` 里才 `new FlxGame`），改为在第一次
`preStateSwitch` 时 `addOnce` 挂载。

#### Step 4 — `MobileFileDialog` 加出口（`source/mobile/ui/MobileFileDialog.hx`）

`addInputs()` 的 `actions` 行里加按钮（`#if android`）：

```haxe
final systemButton = new Button();
systemButton.text = 'System…';
systemButton.height = 40;
systemButton.onClick = _ -> openSystemPicker();
actions.addComponent(systemButton);

function openSystemPicker():Void
{
	status.text = 'Opening system picker…';
	mobile.backend.DocumentPicker.pick(extensions, path -> {
		if (path == null) { status.text = ''; return; }   // 取消 → 留在当前对话框
		accept([path]);
	});
}
```

时序：`accept()` → `hideDialog(OK)` → 关闭 FlxSubState，发生在 `postUpdate` 里。
FlxSubState 的 `close()` 只置标志，安全；若实测有闪退，用 `haxe.Timer.delay(..., 0)` 包一层。

#### Step 5 — 顺手修的两处现存问题

1. **`MobileFileDialog` 初始目录**：现在用 `FileSystem.absolutePath(Sys.getCwd())`，
   Android 上是 App 数据根，用户看不到 `/sdcard`。建议在 `actions` 加「Downloads」
   「存储根」两个快捷跳转（`AndroidEnvironment.getExternalStorageDirectory()` +
   `/Download`），成本极低、收益最大。
2. **选中结果的出口必须统一走基类方法**（这条是接系统选择器时最容易写错的地方）：
   openfl `FileReference.openFileDialog_onSelect(path)` 除了派发 `Event.SELECT`，还会
   `FileSystem.stat()` 填好 `name / type / size / creationDate / modificationDate`。
   而 FE 那边的写法是手填这几个字段 + 派发 `Event.COMPLETE`——因为 FE 的 handler 在
   mobile 监听 `COMPLETE`。NF 的 `psych104/FileDialogHandler` 在
   `#if (desktop || android)` 监听的是 **`Event.SELECT`**，所以 NF 集成时
   **必须调 `openFileDialog_onSelect(path)`**，不能照抄 FE 的
   `dispatchEvent(new Event(Event.COMPLETE))`，否则 psych104 那条线收不到事件。
   （`EditorFileReference.browsePath` 现有实现已经是对的，别改。）
   `save` 方向的 `saveFileDialog_onSelect` 派发 `COMPLETE`，与 mobile 侧监听一致，无需动。

> 若后续要放开 `Open Chart...` / `Open Events...`（去掉 `#if !mobile`），
> 只需确认 `fileDialog.data` 有值——psych104 的 `onLoadComplete` 自己用
> `File.getContent(selectedPath)` 读，与选择器无关，可以直接放开。

### 4.4 放开入口（可选，Step 6）

| 按钮 | 动作 | 风险 |
|---|---|---|
| `Open Chart...` | 去掉 `#if !mobile` | 低，V-Slice to Psych 已证明链路可用 |
| `Open Events...` | 同上 | 低 |
| `Save as...` / `Export` | **保持 desktop-only** | 系统选择器不能保存；且 mobile 已有 `StorageUtil.saveContent` |
| `New` | 保持 desktop-only | 与文件无关，是 UI 取舍 |

---

## 5. 验证矩阵

| 项 | 方法 | 关注点 |
|---|---|---|
| 编译（Haxe） | `HAXELIB_PATH=D:/HaxeToolkit/haxe/lib haxe export/release/windows/haxe/release.hxml` | 桌面路径零影响（`#if android` 隔离） |
| 编译（Android） | `haxelib run lime build android -release` | 新增 java 是否被 gradle 收进去 |
| 选本地文件 | 从 Download 选 `.json` | **文件名必须带扩展名**（验 §2.2） |
| 选云盘文件 | Google Drive / 坚果云 | **不能卡死**（验 §2.1） |
| 取消 | 返回键 | 对话框留在原地，不报错 |
| 选 `.osz` 类大文件 | 50MB+ | 缓存拷贝耗时；主线程阻塞可接受但要观测 |
| 重复打开 | 连续点两次 | 互斥生效 |
| `CallbackUtil` 共存 | 触发一次 Android intent 回调 | 不互相吞（`return true` 语义） |

---

## 6. 不做的事

- **不替换 `MobileFileDialog`**：SAVE / DIRECTORY 系统选择器做不到，这是主路径。
- **不做 iOS**：`origin_editors` 不含 ios，编辑器不编译；将来要做得另起 CFFI ndll 线。
- **不改 `Project.xml` 权限声明**：lime 8.3 默认 16 条已覆盖需求，显式声明是替换语义，
  写漏会把默认项挤掉（FE 踩过：APK 实测缺 INTERNET/WAKE_LOCK）。

## 7. 工作量

- Step 1 Java 收编 + 3 个 bug 修复：1.5h
- Step 2–3 Haxe 桥 + flush 挂点：1h
- Step 4 对话框出口：0.5h
- Step 5 快捷跳转 + 语义修正：0.5h
- 编译与真机验证：Android 1h（iOS 不做）

---

## 8. 实施记录（2026-12-01，已落地 Step 1–4）

### 改动清单

| 文件 | 类型 | 说明 |
|---|---|---|
| `source/mobile/android/java/org/novaflare/documentpicker/DocumentPickerExtension.java` | 新增 | `ACTION_GET_CONTENT` + `CATEGORY_OPENABLE`，`PICKER_REQUEST=50000`；取消/异常回调 null；`onActivityResult` 无条件 `return true`（不打断 lime 的转发链） |
| `source/mobile/android/java/org/novaflare/documentpicker/DocumentPickerFiles.java` | 新增 | 64 KiB 固定缓冲；`OpenableColumns.DISPLAY_NAME` 取名 + 前缀剥离 + MIME 补后缀；同名 `_1`/`_2` |
| `source/mobile/backend/DocumentPicker.hx` | 新增 | JNI 桥，惰性 `JNICache.createStaticMethod`；UI 线程只入队，`flush()` 在 GL 线程派发 |
| `Project.xml` | +4 行 | `<config:android extension="org.novaflare.documentpicker.DocumentPickerExtension" />` |
| `source/Main.hx` | +5 行 | `setupGame()` 后 `FlxG.signals.postUpdate.add(DocumentPicker.flush)` |
| `source/mobile/ui/MobileFileDialog.hx` | +25 行 | OPEN/OPEN_MULTIPLE 模式多一个 `System…` 按钮；`disposed` 防止回调晚到后碰已销毁的 UI |

**调用方零改动**：`EditorFileReference` / `psych104/FileDialogHandler` / 8 个 origin 编辑器都没动，
系统选择器的结果通过 `MobileFileDialog.choose()` 的 `onComplete(paths)` 回到原有链路，
最终由 `EditorFileReference.selectPath → openFileDialog_onSelect(path)` 派发 `Event.SELECT`
（顺带把 `name/type/size/dates` 一起填好）。

### 验证结果

| 项 | 命令 | 结果 |
|---|---|---|
| Android 类型检查 | `lime display Project.xml android` → `haxe <hxml> --no-output` | ✅ 通过（2m） |
| 桌面类型检查 | `lime display Project.xml windows` → `haxe <hxml> --no-output` | ✅ 通过（2m，零回归） |
| Java 编译 | `javac --release 8 -classpath android-36/android.jar -sourcepath <lime extension-api>` | ✅ 通过，产物含 `DocumentPickerExtension.class` |
| java 目录拷贝 | 核对 lime `AndroidPlatform.hx:644` | ✅ `recursiveCopy` 保留子目录结构，`org/novaflare/documentpicker/` 会被收进 gradle 产物 |
| APK 构建 + 真机 | 待做 | 需 `lime build android -release` + Redmi 14C 实测 |

### 尚未处理（明确留白）

1. **选中文件落在 App 缓存**（`getCacheDir()`）。如果下游把路径持久化（如
   `Song.chartPath = fileDialog.path`），重启或系统清缓存后失效。NF 的 mobile 保存走
   `StorageUtil.saveContent`，影响有限；若要彻底解决，在 `MobileFileDialog` 拿到路径后
   搬一份到 `SUtil.getStorageDirectory()` 下的 `imports/`。
2. **系统选择器不按扩展名过滤**（Android 侧固定 `*/*`）。选错类型由下游解析报错兜底。
3. **`MobileFileDialog` 仍从 `Sys.getCwd()` 起**。`Downloads` / `存储根` 快捷跳转未做
   （§4.3 Step 5.1）。

---

## 9. 第二轮复查与修复（2026-12-01 早）

### 9.1 FE main 复查结论

`D:/FNF-FrozenEngine-Moblie` 的 **main 分支已经合入**这套选择器（`Project.xml:192`
的 haxelib 行、`setup/windows.bat:21` 钉 `fe-patches`）。代码内容与 §1 记录的 feature
分支一致，额外有两处改进值得记：

- `FileDialogHandler.readData`：音频等二进制文件不整文件 `File.getContent`，避免白占内存
  和 UTF-8 解码抛异常打断回调链。
- `FileReferenceCustom` 的 pending 机制 + `flushAll()`，把 JNI 线程结果转投 GL 线程。

**库本身仍是未修版本**（E 盘 haxelib 的 `FileUtils.java:16/22` 还是
`uri.getPath()` + `available()`），所以 §2 的三个缺陷在 FE main 上依旧存在。

**新发现一个 FE main 的真缺陷**：`ChartAudioImportWizard.hx` 自己 `new FileDialogHandler()`
（第 145 行）并在第 198 行 `_dlg.open(...)`，但**整个文件没有 `flushAll()` 调用**
（全仓只有 ChartingState:883 / NewChartDialog:172 / PreloadListSubState:211 三处）。
在 Android 上走到音频选择步骤时，JNI 结果只会写进 `_pendingKind`，没有任何人在 GL 线程
派发 → 界面停在向导上，表现为「选了没反应」。这是散点式 flush 的必然漏洞，也反证了
NF 用 `FlxG.signals.postUpdate` 全局挂一次的做法更稳。

另外 `FileUtils.saveUriToCacheFile` 在 IO 失败时仍返回 `File` 对象（0 字节），
不是 null，下游会拿到空内容而不是明确的失败信号。

### 9.2 本轮在 NF 侧修掉的缺陷

| # | 缺陷 | 修法 |
|---|---|---|
| 1 | 失败与取消不可区分：云盘未缓存、权限被撤、零字节都表现为「选了没反应」 | Java 侧有 URI 却拷不出来 → 回调**空串**；用户取消 → 回调 `null`。Haxe 侧 `DocumentPicker.FAILED` 作哨兵，对话框给出 `Could not read that file. Try a local copy.` |
| 2 | provider 给空流时返回 0 字节文件，下游解析拿到空串 | `target.length() == 0` → 删文件 + 返回 null（走上面的失败通道） |
| 3 | `pick` 的 JNI 调用没有异常保护：`createStaticMethod` 抛异常会让 `_callback` 永远非 null，选择器**永久失效** | try/catch，失败清 `_callback` 并回 `FAILED` |
| 4 | 结果迟迟不回来（Activity 被系统回收）时 `active` 永久为 true，后续所有 pick 都直接被判取消 | 180s 超时后允许重新 pick（`TIMEOUT`） |
| 5 | Android 侧不按扩展名过滤，选错文件直接交给下游解析报错 | 回调里用 `extensions.contains(Path.extension(path).toLowerCase())` 校验一次，不匹配就提示、不 accept |
| 6 | 系统选择器在前台时按 BACK，Flixel 会把 `MobileFileDialog` 一起关掉；结果回来时 `disposed` 已置位，选中的文件被丢弃 | `systemPickerOpen` 标志，`MobileFileDialogModal.update` 里跳过 BACK 处理 |
| 7 | 同一回调可能被 `accept()` 两次（provider 回多次结果） | `flush()` 只认 batch 最后一个 |

已知限制（不修）：超时重置后若有**迟到的旧结果**回来，理论上可能派发给新的回调
（需要 Activity 被回收 + 等满 180s + 再点一次，概率极低）。

### 9.3 复验

- `javac --release 8`：✅
- Android 类型检查：✅（1m53s）
- 桌面类型检查：✅（1m53s，零回归）
