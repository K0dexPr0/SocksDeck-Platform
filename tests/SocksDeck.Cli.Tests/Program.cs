using SocksDeck.Cli;

var failures = new List<string>();

void Check(string name, bool condition)
{
    if (!condition) failures.Add(name);
}

(int Code, string Out, string Error) Run(params string[] args)
{
    using var stdout = new StringWriter();
    using var stderr = new StringWriter();
    var code = CommandApp.Execute(args, stdout, stderr);
    return (code, stdout.ToString(), stderr.ToString());
}

var help = Run("help");
Check("help exits successfully", help.Code == 0);
Check("help lists doctor", help.Out.Contains("socksdeck doctor", StringComparison.Ordinal));

var version = Run("version");
Check("version exits successfully", version.Code == 0);
Check("version identifies SocksDeck", version.Out.StartsWith("SocksDeck ", StringComparison.Ordinal));

var doctor = Run("doctor");
Check("doctor exits successfully", doctor.Code == 0);
Check("doctor is explicitly read-only", doctor.Out.Contains("no commands executed and no files changed", StringComparison.Ordinal));

var unknown = Run("run-this");
Check("unknown command returns exit code 2", unknown.Code == 2);
Check("unknown command is reported", unknown.Error.Contains("Unknown command:", StringComparison.Ordinal));

var extra = Run("doctor", "unexpected");
Check("extra arguments return exit code 2", extra.Code == 2);

var noArgs = Run();
Check("no arguments show help", noArgs.Code == 0 && noArgs.Out.Contains("Usage:", StringComparison.Ordinal));

if (failures.Count > 0)
{
    foreach (var failure in failures) Console.Error.WriteLine($"FAIL: {failure}");
    return 1;
}

Console.WriteLine("All SocksDeck CLI contract tests passed.");
return 0;
