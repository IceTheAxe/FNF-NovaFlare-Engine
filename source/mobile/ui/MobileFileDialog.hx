package mobile.ui;

#if android
import flixel.FlxG;
import flixel.FlxState;
import flixel.FlxSubState;
import haxe.io.Path;
import haxe.ui.backend.flixel.StateHelper;
import haxe.ui.components.Button;
import haxe.ui.components.Label;
import haxe.ui.components.TextField;
import haxe.ui.containers.HBox;
import haxe.ui.containers.ListView;
import haxe.ui.containers.dialogs.Dialog;
import haxe.ui.containers.dialogs.Dialog.DialogButton;
import haxe.ui.core.Screen;
import haxe.ui.events.UIEvent;
import sys.FileSystem;

using StringTools;

enum abstract MobileFileDialogMode(String) {
	var OPEN;
	var OPEN_MULTIPLE;
	var DIRECTORY;
	var SAVE;
}

typedef MobileFileDialogRequest = {
	final title:String;
	final mode:MobileFileDialogMode;
	final defaultPath:Null<String>;
	final extensions:Array<String>;
	final onComplete:Array<String>->Void;
}

private typedef FileRow = {
	final text:String;
	final path:String;
	final directory:Bool;
}

class MobileFileDialog extends Dialog {
	static var currentDialog:Null<MobileFileDialogModal>;

	final request:MobileFileDialogRequest;
	final extensions:Array<String>;
	final fileList = new ListView();
	final location = new Label();
	final status = new Label();
	final filename = new TextField();
	final parentButton = new Button();
	final marked:Array<String> = [];
	var directory:String;
	var confirmed:Array<String> = [];
	var pendingOverwrite:Null<String>;
	/** 对话框已销毁：系统选择器的回调可能在关闭之后才到，别再碰 UI 和结果。 */
	var disposed:Bool = false;
	/** 系统选择器正开着。这期间 Flixel 的 BACK 不能用来关本对话框。 */
	public var systemPickerOpen(default, null):Bool = false;

	public static function choose(request:MobileFileDialogRequest):Void {
		if (currentDialog != null) {
			haxe.Timer.delay(() -> request.onComplete([]), 0);
			return;
		}
		MobileHaxeUI.initialize();
		final owner = StateHelper.currentState;
		currentDialog = new MobileFileDialogModal(owner, request, (paths) -> {
			currentDialog = null;
			// Continue after Flixel has detached the substate and HaxeUI has removed the overlay.
			haxe.Timer.delay(() -> request.onComplete(paths), 0);
		});
		currentDialog.open();
	}

	private function new(request:MobileFileDialogRequest, onSelected:Array<String>->Void, onDestroyed:Void->Void) {
		super();
		this.request = request;
		extensions = normalizeExtensions(request.extensions);
		title = request.title;
		buttons = DialogButton.CANCEL;
		width = Math.min(680, Screen.instance.width * 0.94);
		addInputs();

		final home = FileSystem.absolutePath(Sys.getCwd());
		final suggested = request.defaultPath;
		if (suggested == null || suggested.length == 0) {
			showDirectory(home);
		} else {
			final absolute = Path.normalize(Path.isAbsolute(suggested) ? suggested : Path.join([home, suggested]));
			if (FileSystem.isDirectory(absolute)) {
				if (!showDirectory(absolute)) showDirectory(home);
			} else {
				if (!showDirectory(Path.directory(absolute))) showDirectory(home);
				if (request.mode == SAVE) filename.text = Path.withoutDirectory(absolute);
			}
		}

		onDialogClosed = event -> onSelected(event.button == DialogButton.OK ? confirmed : []);
		registerEvent(UIEvent.DESTROY, _ -> {
			disposed = true;
			onDestroyed();
		});
	}

	function addInputs():Void {
		location.percentWidth = status.percentWidth = fileList.percentWidth = 100;
		location.wordWrap = status.wordWrap = true;
		location.text = '';
		status.text = '';
		fileList.height = Math.min(400, Screen.instance.height * 0.50);
		fileList.itemHeight = 40;
		fileList.onChange = _ -> {
			final item:Null<FileRow> = fileList.selectedItem;
			if (request.mode == SAVE && item != null && !item.directory) filename.text = Path.withoutDirectory(item.path);
		};
		addComponent(location);
		addComponent(fileList);

		if (request.mode == SAVE) {
			filename.percentWidth = 100;
			filename.placeholder = 'File name';
			filename.height = 40;
			filename.onChange = _ -> pendingOverwrite = null;
			addComponent(filename);
		}

		final actions = new HBox();
		parentButton.text = 'Parent';
		parentButton.height = 40;
		parentButton.onClick = _ -> showDirectory(Path.directory(directory));
		actions.addComponent(parentButton);
		// 系统选择器：绕开目录树，直接从 Download / 云盘 / 其他应用的授权目录挑文件。
		// SAVE 和 DIRECTORY 系统侧做不到，所以只在 OPEN 系出现。
		if (request.mode == OPEN || request.mode == OPEN_MULTIPLE) addAction(actions, 'System…', openSystemPicker);
		if (request.mode == DIRECTORY || request.mode == SAVE) addAction(actions, 'Open Folder', openSelectedFolder);
		if (request.mode == OPEN_MULTIPLE) addAction(actions, 'Add / Remove', toggleSelectedFile);
		final action = switch (request.mode) {
			case SAVE: 'Save';
			case DIRECTORY: 'Select';
			case OPEN, OPEN_MULTIPLE: 'Open';
		};
		addAction(actions, action, confirm);
		addComponent(actions);
		addComponent(status);
	}

	function addAction(actions:HBox, label:String, callback:Void->Void):Void {
		final button = new Button();
		button.text = label;
		button.height = 40;
		button.onClick = _ -> callback();
		actions.addComponent(button);
	}

	/**
	 * 转到系统文档选择器。回调发生在 GL 线程的 postUpdate 里（见 mobile.backend.DocumentPicker），
	 * 三种结果分别处理：取消留在原地、读取失败给提示、类型不符不接收。
	 */
	function openSystemPicker():Void {
		if (disposed || systemPickerOpen) return;
		if (mobile.backend.DocumentPicker.active) {
			status.text = 'A system picker is already open.';
			return;
		}
		systemPickerOpen = true;
		status.text = 'Opening system picker…';
		mobile.backend.DocumentPicker.pick(extensions, path -> {
			systemPickerOpen = false;
			if (disposed) return;
			if (path == null) {
				// 用户取消：回到目录树，不动已选状态。
				status.text = '';
				return;
			}
			if (path.length == 0) {
				// 有 URI 但读不出来：云盘未缓存、权限被撤、零字节。
				status.text = 'Could not read that file. Try a local copy.';
				return;
			}
			// Android 侧不过滤扩展名，回来自己校验一次，别把选错的文件交给下游解析。
			if (extensions.length > 0 && !extensions.contains(Path.extension(path).toLowerCase())) {
				status.text = 'Unsupported file type: ' + Path.withoutDirectory(path);
				return;
			}
			accept([path]);
		});
	}

	function showDirectory(path:String):Bool {
		// Path.directory("/sdcard") is empty. Preserve the filesystem root.
		if (path.length == 0) path = '/';
		var names:Array<String>;
		try {
			names = FileSystem.readDirectory(path);
		} catch (_:haxe.Exception) {
			status.text = 'Cannot open folder.';
			return false;
		}
		names.sort((left, right) -> Reflect.compare(left.toLowerCase(), right.toLowerCase()));
		final folders:Array<FileRow> = [];
		final files:Array<FileRow> = [];
		for (name in names) {
			final fullPath = Path.join([path, name]);
			if (FileSystem.isDirectory(fullPath)) {
				folders.push({text: name + '/', path: fullPath, directory: true});
			} else if (request.mode != DIRECTORY && (extensions.length == 0 || extensions.contains(Path.extension(name).toLowerCase()))) {
				files.push({text: (marked.contains(fullPath) ? '[+] ' : '') + name, path: fullPath, directory: false});
			}
		}
		directory = path;
		pendingOverwrite = null;
		location.text = path;
		status.text = marked.length == 0 ? '' : '${marked.length} selected';
		parentButton.disabled = path == '/';
		fileList.selectedIndex = -1;
		fileList.dataSource.clear();
		for (entry in folders) fileList.dataSource.add(entry);
		for (entry in files) fileList.dataSource.add(entry);
		return true;
	}

	function openSelectedFolder():Void {
		final item:Null<FileRow> = fileList.selectedItem;
		if (item != null && item.directory) showDirectory(item.path);
	}

	function toggleSelectedFile():Void {
		final item:Null<FileRow> = fileList.selectedItem;
		if (item == null || item.directory) return;
		if (!marked.remove(item.path)) marked.push(item.path);
		showDirectory(directory);
	}

	function confirm():Void {
		if (directory == null) return;
		final item:Null<FileRow> = fileList.selectedItem;
		switch (request.mode) {
			case SAVE:
				confirmSave();
			case DIRECTORY:
				accept([item != null ? item.path : directory]);
			case OPEN, OPEN_MULTIPLE:
				if (item != null && item.directory) showDirectory(item.path);
				else if (marked.length > 0) accept(marked);
				else if (item != null) accept([item.path]);
		}
	}

	function confirmSave():Void {
		var name = filename.text.trim();
		if (name.length == 0 || name == '.' || name == '..' || name.contains('/') || name.contains('\\')) {
			status.text = 'Enter a valid file name.';
			return;
		}
		if (Path.extension(name).length == 0 && extensions.length > 0) name += '.' + extensions[0];
		final path = Path.join([directory, name]);
		if (FileSystem.isDirectory(path)) {
			status.text = 'A folder has this name.';
			return;
		}
		if (FileSystem.exists(path) && pendingOverwrite != path) {
			pendingOverwrite = path;
			status.text = 'File exists. Tap Save again to overwrite.';
			return;
		}
		accept([path]);
	}

	function accept(paths:Array<String>):Void {
		if (disposed) return;
		confirmed = paths;
		hideDialog(DialogButton.OK);
	}

	static function normalizeExtensions(patterns:Array<String>):Array<String> {
		final result:Array<String> = [];
		for (pattern in patterns) {
			for (token in ~/[;,\s]+/g.split(pattern)) {
				if (token == '*' || token == '*.*') return [];
				final extension = ~/^[*.]+/.replace(token.toLowerCase(), '');
				if (extension.length > 0 && !result.contains(extension)) result.push(extension);
			}
		}
		return result;
	}
}

private class MobileFileDialogModal extends FlxSubState {
	final owner:FlxState;
	final request:MobileFileDialogRequest;
	final onComplete:Array<String>->Void;
	final suspendedStates:Array<FlxState> = [];
	var dialog:Null<MobileFileDialog>;
	var previousDraw:Bool;
	var mounted = false;
	var closing = false;
	var finished = false;
	var selection:Array<String> = [];

	public function new(owner:FlxState, request:MobileFileDialogRequest, onComplete:Array<String>->Void) {
		super();
		this.owner = owner;
		this.request = request;
		this.onComplete = onComplete;
		closeCallback = finish;
	}

	public function open():Void {
		FlxG.signals.preStateSwitch.add(abort);
		owner.openSubState(this);
	}

	override public function create():Void {
		super.create();
		mounted = true;
		previousDraw = owner.persistentDraw;
		owner.persistentDraw = true;
		var state = FlxG.state;
		while (state != this && state != null) {
			if (state.persistentUpdate) {
				suspendedStates.push(state);
				state.persistentUpdate = false;
			}
			state = state.subState;
		}
		dialog = @:privateAccess new MobileFileDialog(request, closeWith, onDialogDestroyed);
		dialog.showDialog(true);
	}

	override public function update(elapsed:Float):Void {
		// 系统选择器在前台时，BACK 属于它，不能顺手把本对话框一起关掉
		// （否则结果回来时 disposed 已置位，选中的文件被丢掉）。
		if (FlxG.android.justPressed.BACK && !closing && dialog != null && !dialog.systemPickerOpen) {
			dialog.hideDialog(DialogButton.CANCEL);
			return;
		}
		super.update(elapsed);
	}

	function closeWith(paths:Array<String>):Void {
		if (closing) return;
		closing = true;
		selection = paths;
		close();
	}

	function onDialogDestroyed():Void {
		dialog = null;
		closeWith([]);
	}

	function finish():Void {
		if (finished) return;
		finished = true;
		FlxG.signals.preStateSwitch.remove(abort);
		if (!closing && dialog != null) {
			closing = true;
			dialog.hideDialog(DialogButton.CANCEL);
		}
		if (mounted) {
			owner.persistentDraw = previousDraw;
			for (state in suspendedStates) state.persistentUpdate = true;
		}
		onComplete(selection);
	}

	function abort():Void {
		if (finished) return;
		selection = [];
		finish();
	}

	override public function destroy():Void {
		abort();
		super.destroy();
	}
}
#end
