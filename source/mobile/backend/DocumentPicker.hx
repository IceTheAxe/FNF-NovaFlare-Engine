package mobile.backend;

#if android
import android.jni.JNICache;
#end

/**
 * 系统文档选择器（Android ACTION_GET_CONTENT）的 Haxe 桥。
 *
 * 与 {@link mobile.ui.MobileFileDialog} 的分工：后者是 HaxeUI 自绘的目录浏览器，
 * 能保存、能选目录、能看 App 数据根；这个负责「从系统任意位置挑一个文件」，
 * 不需要 MANAGE_EXTERNAL_STORAGE，也能碰到云盘和别的应用通过 SAF 提供的目录。
 *
 * 线程：Java 回调跑在 Android UI 线程，这里只入队；真正的回调派发在 GL 线程的
 * {@link flush}（挂在 FlxG.signals.postUpdate）里做，避免跨线程碰 File 和 Flx 对象。
 */
class DocumentPicker
{
	/** 回调里的「读取失败」哨兵：区别于 null（用户取消）。跨平台都定义，方便调用方判断。 */
	public static inline var FAILED:String = '';

	#if android
	/**
	 * 惰性创建方法引用：静态初始化阶段 JVM 可能还没就绪，
	 * 所以不要写成 `static var _pick = JNICache.createStaticMethod(...)`。
	 */
	static var _pickMethod:Dynamic;

	/** 一次选择最多等这么久（秒）。超时视为丢失，允许下一次 pick 覆盖。 */
	static inline var TIMEOUT:Float = 180;

	static var _pending:Array<Null<String>> = [];
	static var _hasPending:Bool = false;
	static var _callback:String->Void;
	static var _startedAt:Float = 0;

	/** 是否有一次选择正在进行（用于互斥）。 */
	public static var active(get, never):Bool;

	static function get_active():Bool
	{
		return _callback != null;
	}

	/**
	 * 弹系统选择器选一个文件。
	 *
	 * @param extensions 预留参数。Android 侧固定 `*\/*`，后缀由调用方校验；
	 *                   保留它是为了将来 iOS 走 UTI 时复用同一处调用。
	 * @param callback   在 GL 线程回调，三种结果：
	 *                   **非空路径** = 选中并已拷进 App 缓存；**null** = 用户取消；
	 *                   **空串 {@link FAILED}** = 有 URI 但读不出来（云盘未缓存、权限被撤、零字节）。
	 */
	public static function pick(?extensions:Array<String>, callback:String->Void):Void
	{
		if (_callback != null)
		{
			// 上一次的结果迟迟不回来（provider 崩了 / Activity 被系统回收），
			// 超时后允许重来，否则选择器会永久失效。
			if (haxe.Timer.stamp() - _startedAt < TIMEOUT)
			{
				// 已有一次选择在飞行中：直接按取消回，别把旧回调挤掉。
				callback(null);
				return;
			}
			_callback = null;
		}

		_callback = callback;
		_startedAt = haxe.Timer.stamp();

		try
		{
			if (_pickMethod == null)
			{
				_pickMethod = JNICache.createStaticMethod('org/novaflare/documentpicker/DocumentPickerExtension', 'pick',
					'([Ljava/lang/String;Lorg/haxe/lime/HaxeObject;)V');
			}
			_pickMethod(extensions == null ? [] : extensions, {callback: enqueue});
		}
		catch (error:haxe.Exception)
		{
			// JNI 没就绪或扩展类没注册：别把 _callback 留成悬空状态。
			_callback = null;
			trace('DocumentPicker.pick failed: ${error.message}');
			callback(FAILED);
		}
	}

	/** Android UI 线程：只入队，不碰任何 Haxe 运行时状态。 */
	static function enqueue(path:String):Void
	{
		_pending.push(path);
		_hasPending = true;
	}

	/** GL 线程调用（FlxG.signals.postUpdate）。 */
	public static function flush():Void
	{
		if (!_hasPending) return;
		_hasPending = false;

		var batch = _pending;
		_pending = [];

		var callback = _callback;
		_callback = null;
		if (callback == null) return;

		// 正常只会有一次结果；万一 provider 回了多次，只认最后一个，
		// 免得同一个回调把对话框 accept 两遍。
		callback(batch[batch.length - 1]);
	}
	#else
	public static var active(get, never):Bool;

	static function get_active():Bool
	{
		return false;
	}

	public static function pick(?extensions:Array<String>, callback:String->Void):Void
	{
		callback(null);
	}

	public static function flush():Void {}
	#end
}
