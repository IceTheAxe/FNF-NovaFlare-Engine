package org.novaflare.documentpicker;

import android.app.Activity;
import android.content.Intent;
import android.net.Uri;

import org.haxe.extension.Extension;
import org.haxe.lime.HaxeObject;

/**
 * 系统文档选择器（ACTION_GET_CONTENT）的 Android 端。
 *
 * 选完由 {@link DocumentPickerFiles} 把内容拷进 App 缓存，回调一个普通文件路径，
 * 下游可以直接 sys.io.File 读；用户取消或失败时回调 null。
 *
 * 回调跑在 Android UI 线程（不是 hxcpp 的 GL 线程），Haxe 侧只能入队，
 * 必须回到 GL 线程再派发事件。
 *
 * 关于返回值：lime 的 GameActivity.onActivityResult 是「扩展返回 false 就停止转发」，
 * 所以这里无条件返回 true —— 语义是「继续传给下一个扩展」，不是 Android 惯例的
 * 「这个结果我消费了」。NF 已有的 funkin.extensions.CallbackUtil 也是 return true。
 */
public class DocumentPickerExtension extends Extension {

	private static final int PICKER_REQUEST = 50000;

	private static HaxeObject callback;

	public static void pick(String[] types, HaxeObject listener) {
		callback = listener;

		Intent intent = new Intent(Intent.ACTION_GET_CONTENT);
		intent.setType("*/*");
		intent.addCategory(Intent.CATEGORY_OPENABLE);

		try {
			Extension.mainActivity.startActivityForResult(intent, PICKER_REQUEST);
		} catch (Exception error) {
			// 没 Activity / 没找到能处理 GET_CONTENT 的应用：算失败，不算取消。
			callback = null;
			if (listener != null) listener.call1("callback", "");
		}
	}

	@Override public boolean onActivityResult(int requestCode, int resultCode, Intent data) {
		// 别人（CallbackUtil 等）的请求：不要打断转发链。
		if (requestCode != PICKER_REQUEST) return true;

		HaxeObject listener = callback;
		callback = null;
		if (listener == null) return true;

		Uri uri = (resultCode == Activity.RESULT_OK && data != null) ? data.getData() : null;
		if (uri == null) {
			// 用户取消，或系统没回 URI：与「读不出来」区分开，回调 null。
			listener.call1("callback", null);
			return true;
		}

		String path = DocumentPickerFiles.copyToCache(mainContext, uri);
		// 有 URI 却拷不出来（云盘未本地缓存、权限被撤、零字节）：回调空串，
		// Haxe 侧据此提示失败，而不是静默当成用户取消。
		listener.call1("callback", path == null ? "" : path);
		return true;
	}
}
