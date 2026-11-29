import sys.io.Process;
import sys.FileSystem;
import haxe.io.BytesOutput;
import haxe.io.Eof;

/**
 * 逐行复刻 hxp.System._runProcess 的调用方式，用于对比与直接 new Process 的差异。
 */
class Diag2
{
	static function main()
	{
		var args0 = Sys.args();
		var target = args0.length > 0 ? args0[0] : "modcharts";
		var path = Sys.getCwd();

		Sys.println("cwd = " + path);
		Sys.println("=== mimic hxp _runProcess: haxelib path " + target + " ===");

		var oldPath = "";

		if (path != null && path != "")
		{
			oldPath = Sys.getCwd();
			Sys.setCwd(path);
		}

		var output = "";
		var result = 0;

		try
		{
			var process = new Process("haxelib", ["path", target]);
			var buffer = new BytesOutput();
			var waiting = true;

			while (waiting)
			{
				try
				{
					var current = process.stdout.readAll(1024);
					buffer.write(current);

					if (current.length == 0)
					{
						waiting = false;
					}
				}
				catch (e:Eof)
				{
					waiting = false;
				}
			}

			result = process.exitCode();
			output = buffer.getBytes().toString();

			Sys.println("exitCode = " + result + ", stdout bytes = " + output.length);

			if (output == "")
			{
				var error = process.stderr.readAll().toString();
				process.close();
				Sys.println("STDERR = [" + error + "]");
			}
			else
			{
				process.close();
			}
		}
		catch (e:Dynamic)
		{
			Sys.println("THREW: " + Std.string(e));
		}

		if (oldPath != "")
		{
			Sys.setCwd(oldPath);
		}

		Sys.println("--- output ---");
		Sys.println(output);
		Sys.println("--- end (len=" + output.length + ") ---");
	}
}
