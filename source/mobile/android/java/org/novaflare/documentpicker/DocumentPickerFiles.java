package org.novaflare.documentpicker;

import android.content.Context;
import android.database.Cursor;
import android.net.Uri;
import android.provider.OpenableColumns;
import android.text.TextUtils;
import android.webkit.MimeTypeMap;

import java.io.Closeable;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;

/**
 * 把 SAF / content:// URI 拷成 App 缓存里的普通文件。
 *
 * 相比 FE Mobile 用的原版 FileUtils，这里修了三处会直接毁掉导入流程的问题：
 *
 * 1. 不再用 InputStream.available() 当缓冲区大小。ContentProvider 流（云盘、压缩流、
 *    部分第三方文件管理器）常返回 0，会得到 0 字节 buffer，read() 永远返回 0 而不是 -1，
 *    结果是死循环把主线程卡死。
 * 2. 不再用 uri.getPath() 当文件名。Downloads / MediaStore 返回的是
 *    "content://.../document/msf:1000000234" 这类 URI，取出来是 "msf:1000000234"，
 *    没有扩展名 —— 下游所有按后缀判格式的流程（谱面导入、JSON 识别）都会失败。
 * 3. 同名文件不再覆盖，避免上一次选择的结果被下一次悄悄替换。
 */
final class DocumentPickerFiles {

	private static final int BUFFER_SIZE = 64 * 1024;

	private DocumentPickerFiles() {}

	static String copyToCache(Context context, Uri uri) {
		InputStream input = null;
		OutputStream output = null;
		try {
			File target = uniqueFile(context.getCacheDir(), displayName(context, uri));

			input = context.getContentResolver().openInputStream(uri);
			if (input == null) return null;
			output = new FileOutputStream(target);

			byte[] buffer = new byte[BUFFER_SIZE];
			int read;
			while ((read = input.read(buffer)) != -1) {
				output.write(buffer, 0, read);
			}
			output.flush();

			// 零字节 = provider 给了空流（云盘占位文件、被撤权的文档）。
			// 直接返回会让下游拿到空内容后解析失败，不如在这里判失败。
			if (target.length() == 0) {
				target.delete();
				return null;
			}
			return target.getAbsolutePath();
		} catch (Exception error) {
			return null;
		} finally {
			closeQuietly(input);
			closeQuietly(output);
		}
	}

	/**
	 * 取名顺序：OpenableColumns.DISPLAY_NAME → uri.getLastPathSegment()（去掉 provider 前缀）
	 * → "picked"；仍无扩展名时按 MIME 补一个。
	 */
	private static String displayName(Context context, Uri uri) {
		String name = null;
		Cursor cursor = null;
		try {
			cursor = context.getContentResolver().query(uri, null, null, null, null);
			if (cursor != null && cursor.moveToFirst()) {
				int index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME);
				if (index >= 0) name = cursor.getString(index);
			}
		} catch (Exception ignored) {
			// 有些 provider 不支持 query，退回 lastPathSegment。
		} finally {
			if (cursor != null) cursor.close();
		}

		if (TextUtils.isEmpty(name)) name = uri.getLastPathSegment();
		if (name == null) name = "picked";

		// provider 可能给 "primary:Download/song.sm" 或 "msf:1000000234"。
		int slash = name.lastIndexOf('/');
		if (slash >= 0 && slash + 1 < name.length()) name = name.substring(slash + 1);
		int colon = name.lastIndexOf(':');
		if (colon >= 0 && colon + 1 < name.length()) name = name.substring(colon + 1);

		name = name.replaceAll("[\\\\/:*?\"<>|]", "_").trim();
		if (name.isEmpty()) name = "picked";

		// 没有后缀就按 MIME 补，让下游的后缀判断还能工作（.sm/.osz 这类私有后缀 MIME 拿不到，
		// 属于 provider 不给真名的兜底，无解）。
		if (name.lastIndexOf('.') < 0) {
			try {
				String extension = MimeTypeMap.getSingleton()
						.getExtensionFromMimeType(context.getContentResolver().getType(uri));
				if (extension != null && !extension.isEmpty()) name = name + "." + extension;
			} catch (Exception ignored) {
			}
		}
		return name;
	}

	/** 同名冲突加 _1/_2 后缀，超过 1000 次才退到时间戳。 */
	private static File uniqueFile(File directory, String name) {
		File candidate = new File(directory, name);
		if (!candidate.exists()) return candidate;

		String stem = name;
		String extension = "";
		int dot = name.lastIndexOf('.');
		if (dot > 0) {
			stem = name.substring(0, dot);
			extension = name.substring(dot);
		}
		for (int index = 1; index < 1000; index++) {
			candidate = new File(directory, stem + "_" + index + extension);
			if (!candidate.exists()) return candidate;
		}
		return new File(directory, stem + "_" + System.currentTimeMillis() + extension);
	}

	private static void closeQuietly(Closeable stream) {
		if (stream == null) return;
		try {
			stream.close();
		} catch (Exception ignored) {
		}
	}
}
