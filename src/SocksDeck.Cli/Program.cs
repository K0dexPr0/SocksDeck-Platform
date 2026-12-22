using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;

namespace SocksDeck.Cli;

public static class Program
{
    public static int Main(string[] args) => CommandApp.Execute(args, Console.Out, Console.Error);
}

public static class CommandApp
{
    public static int Execute(string[] args, TextWriter output, TextWriter error)
    {
        if (args.Length == 0 || args.Length == 1 && IsHelp(args[0]))
        {
            WriteHelp(output);
            return 0;
        }

        if (args.Length != 1)
        {
            error.WriteLine("Invalid arguments. Use 'socksdeck help'.");
            return 2;
        }

        switch (args[0].ToLowerInvariant())
        {
            case "help":
            case "--help":
            case "-h":
                WriteHelp(output);
                return 0;
            case "version":
            case "--version":
            case "-v":
                var version = Assembly.GetExecutingAssembly()
                    .GetCustomAttribute<AssemblyInformationalVersionAttribute>()?
                    .InformationalVersion ?? "0.1.0";
                output.WriteLine($"SocksDeck {version}");
                return 0;
            case "doctor":
                WriteDoctor(output);
                return 0;
            default:
                error.WriteLine($"Unknown command: {Sanitize(args[0])}");
                error.WriteLine("Use 'socksdeck help' to list supported commands.");
                return 2;
        }
    }

    private static bool IsHelp(string value) =>
        value.Equals("help", StringComparison.OrdinalIgnoreCase) || value is "--help" or "-h";

    private static void WriteHelp(TextWriter output)
    {
        output.WriteLine("SocksDeck — VPS administration core");
        output.WriteLine();
        output.WriteLine("Usage:");
        output.WriteLine("  socksdeck help");
        output.WriteLine("  socksdeck version");
        output.WriteLine("  socksdeck doctor");
        output.WriteLine();
        output.WriteLine("Stage 1 commands are read-only. No host configuration is changed.");
    }

    private static void WriteDoctor(TextWriter output)
    {
        output.WriteLine("SocksDeck diagnostics (read-only)");
        output.WriteLine($"OS: {RuntimeInformation.OSDescription}");
        output.WriteLine($"OS platform: {GetPlatform()}");
        output.WriteLine($"Architecture: {RuntimeInformation.ProcessArchitecture}");
        output.WriteLine($"Framework: {RuntimeInformation.FrameworkDescription}");
        output.WriteLine($"systemd: {CheckPaths("/run/systemd/system", "/usr/bin/systemctl", "/bin/systemctl")}");
        output.WriteLine($"curl: {CheckPaths("/usr/bin/curl", "/bin/curl")}");
        output.WriteLine($"PowerShell: {CheckPaths("/usr/bin/pwsh", "/usr/local/bin/pwsh")}");
        output.WriteLine("Result: diagnostics completed; no commands executed and no files changed.");
    }

    private static string GetPlatform()
    {
        if (OperatingSystem.IsWindows()) return "Windows";
        if (OperatingSystem.IsLinux()) return "Linux";
        if (OperatingSystem.IsMacOS()) return "macOS";
        return "Other";
    }

    private static string CheckPaths(params string[] paths) =>
        paths.Any(Directory.Exists) || paths.Any(File.Exists) ? "available" : "not detected";

    private static string Sanitize(string value)
    {
        var safe = new StringBuilder(Math.Min(value.Length, 80));
        foreach (var c in value.Take(80))
            if (!char.IsControl(c)) safe.Append(c);
        return safe.ToString();
    }
}
