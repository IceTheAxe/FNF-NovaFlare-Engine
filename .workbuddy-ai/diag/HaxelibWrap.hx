import sys.io.File;
import sys.io.Process;
import haxe.io.BytesOutput;
import haxe.io.Eof;

/**
 * haxelib 包装器：记录每次调用的 cwd / 关键环境变量 / 真实输出。
 * 仅对 `haxelib path ...` 捕获输出，其余命令直接透传以避免管道阻塞。
 */
class HaxelibWrap
{
	static inline var LOG = "F:\\FNF-NovaFlare-Engine\\.workbuddy-ai\\diag\\haxelib-calls.log";
	static inline var REAL = "C:\\HaxeToolkit\\haxe\\haxelib.exe";

	static function main()
	{
		var args = Sys.args();
		var log = File.append(LOG, false);
		log.writeString("=== haxelib " + args.join(" ") + "\n");
		log.writeString("    cwd = " + Sys.getCwd() + "\n");

		var env = Sys.environment();
		for (k in ["HAXELIB_RUN", "HAXELIB_RUN_NAME", "HAXELIB_PATH", "HAXEPATH", "NEKO_INSTPATH"])
		{
			log.writeString("    " + k + " = " + (env.exists(k) ? env.get(k) : "<unset>") + "\n");
		}

		if (args.length == 0 || args[0] != "path")
		{
			log.writeString("    -> passthrough\n");
			log.close();
			Sys.exit(Sys.command(REAL, args));
		}

		var code = 0;

		try
		{
			var p = new Process(REAL, args);
			var buf = new BytesOutput();
			var waiting = true;

			while (waiting)
			{
				try
				{
					var cur = p.stdout.readAll(1024);
					buf.write(cur);

					if (cur.length == 0) waiting = false;
				}
				catch (e:Eof) waiting = false;
			}

			var out = buf.getBytes().toString();
			var err = "";

			try
			{
				err = p.stderr.readAll().toString();
			}
			catch (e:Eof) {}

			code = p.exitCode();
			p.close();

			log.writeString("    exit = " + code + ", stdoutLen = " + out.length + ", stderrLen = " + err.length + "\n");
			log.writeString("    STDOUT >>>\n" + out + "\n    <<< STDOUT\n");

			if (err.length > 0)
			{
				log.writeString("    STDERR >>>\n" + err + "\n    <<< STDERR\n");
			}

			Sys.stdout().writeString(out);
			Sys.stderr().writeString(err);
		}
		catch (e:Dynamic)
		{
			log.writeString("    THREW: " + Std.string(e) + "\n");
			code = 1;
		}

		log.close();
		Sys.exit(code);
	}
}
