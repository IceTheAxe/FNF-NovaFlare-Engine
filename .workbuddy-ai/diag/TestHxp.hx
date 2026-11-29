import hxp.Haxelib;

class TestHxp
{
	static function main()
	{
		var target = Sys.args().length > 0 ? Sys.args()[0] : "modcharts";

		Haxelib.debug = true;
		Haxelib.workingDirectory = Sys.getCwd();

		Sys.println("cwd = " + Sys.getCwd());

		var path = Haxelib.getPath(new Haxelib(target), true);

		Sys.println("RESULT[" + target + "] = [" + path + "]");
	}
}
