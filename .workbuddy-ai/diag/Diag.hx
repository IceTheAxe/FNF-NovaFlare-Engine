import sys.io.Process;
import sys.FileSystem;

/**
 * 复刻 hxp.Haxelib.getPath 的解析逻辑，用于定位 modcharts 解析失败的原因。
 */
class Diag
{
	static function main()
	{
		var name = Sys.args().length > 0 ? Sys.args()[0] : "modcharts";

		Sys.println("cwd = " + Sys.getCwd());
		Sys.println("=== run: haxelib path " + name + " ===");

		var process = new Process("haxelib", ["path", name]);
		var out = process.stdout.readAll().toString();
		var err = process.stderr.readAll().toString();
		var code = process.exitCode();
		process.close();

		Sys.println("exit code = " + code);
		Sys.println("stdout length = " + out.length);
		Sys.println("stderr length = " + err.length);

		Sys.println("--- stdout (raw) ---");
		Sys.println(out);
		Sys.println("--- stderr (raw) ---");
		Sys.println(err);

		var lines = ~/\r?\n/g.split(out);
		Sys.println("--- lines.length = " + lines.length + " ---");

		var result = "";
		for (i in 1...lines.length)
		{
			var trim = StringTools.trim(lines[i]);
			Sys.println("  line[" + i + "] = [" + trim + "]  primaryMatch="
				+ (trim == "-D " + name || StringTools.startsWith(trim, "-D " + name + "=")));
			if (trim == "-D " + name || StringTools.startsWith(trim, "-D " + name + "="))
			{
				result = StringTools.trim(lines[i - 1]);
			}
		}

		Sys.println("after primary pass, result = [" + result + "]");

		if (result == "")
		{
			Sys.println("--- fallback pass ---");
			for (line in lines)
			{
				if (line != "" && line.substr(0, 1) != "-")
				{
					var exists = false;
					try
					{
						exists = FileSystem.exists(line);
					}
					catch (e:Dynamic)
					{
						Sys.println("  [" + line + "] THREW " + e);
					}
					Sys.println("  [" + line + "] exists=" + exists);
					if (exists)
					{
						result = line;
						break;
					}
				}
			}
		}

		Sys.println("FINAL result = [" + result + "]");
		Sys.println("stdout.indexOf(\"does not have\") = " + out.indexOf("does not have"));
		Sys.println("stdout.indexOf(\"haxelib install \") = " + out.indexOf("haxelib install "));
	}
}
