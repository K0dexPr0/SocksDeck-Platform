using System.Text.Json;
using SocksDeck.Api.Configuration;

namespace SocksDeck.Api.Tests;

public static class LocalConfigurationStoreTests
{
    public static async Task RunAsync()
    {
        var root = Path.Combine(Path.GetTempPath(), "socksdeck-config-tests", Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(root);

        try
        {
            await SavesAndLoadsVersionedConfiguration(root);
            await CreatesBackupAndUsesAtomicReplacement(root);
            await MigratesLegacyVersionZero(root);
            await RejectsUnknownSchemaVersion(root);
            await RejectsRelativeDataDirectory(root);
            ChecksLinuxPermissions(root);
        }
        finally
        {
            Directory.Delete(root, recursive: true);
        }
    }

    private static async Task SavesAndLoadsVersionedConfiguration(string root)
    {
        var path = Path.Combine(root, "roundtrip", "config.json");
        var store = new LocalConfigurationStore(path);
        var expected = NewConfiguration(Path.Combine(root, "data"));

        await store.SaveAsync(expected);
        var actual = await store.LoadAsync();

        Assert(actual.Configuration == expected, "Saved configuration must round-trip.");
        Assert(!actual.RequiresMigration, "Current schema must not request migration.");
    }

    private static async Task CreatesBackupAndUsesAtomicReplacement(string root)
    {
        var path = Path.Combine(root, "backup", "config.json");
        var store = new LocalConfigurationStore(path);
        var original = NewConfiguration(Path.Combine(root, "data-original"));
        var replacement = NewConfiguration(Path.Combine(root, "data-replacement"));

        await store.SaveAsync(original);
        await store.SaveAsync(replacement);

        var backup = await File.ReadAllTextAsync(path + ".bak");
        using var backupJson = JsonDocument.Parse(backup);
        Assert(backupJson.RootElement.GetProperty("instanceId").GetGuid() == original.InstanceId,
            "Backup must preserve the previous configuration.");
        Assert((await store.LoadAsync()).Configuration == replacement,
            "Atomic replacement must publish the new configuration.");
        Assert(!Directory.EnumerateFiles(Path.GetDirectoryName(path)!, "*.tmp").Any(),
            "Temporary files must be cleaned after a successful write.");
    }

    private static async Task MigratesLegacyVersionZero(string root)
    {
        var path = Path.Combine(root, "migration", "config.json");
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        var dataDirectory = Path.Combine(root, "legacy-data");
        await File.WriteAllTextAsync(path, JsonSerializer.Serialize(new
        {
            schemaVersion = 0,
            dataDirectory
        }));

        var result = await new LocalConfigurationStore(path).LoadAsync();
        Assert(result.RequiresMigration, "Schema zero must be marked for migration.");
        Assert(result.Configuration.SchemaVersion == 1, "Legacy schema must migrate in memory to schema one.");
        Assert(result.Configuration.InstanceId != Guid.Empty, "Migration must assign an instance identifier.");
        Assert(result.Configuration.DataDirectory == dataDirectory, "Migration must preserve the data directory.");
    }

    private static async Task RejectsUnknownSchemaVersion(string root)
    {
        var path = Path.Combine(root, "future", "config.json");
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        await File.WriteAllTextAsync(path, JsonSerializer.Serialize(new
        {
            schemaVersion = 99,
            instanceId = Guid.NewGuid(),
            dataDirectory = Path.GetFullPath(root)
        }));

        await AssertThrows<InvalidDataException>(() => new LocalConfigurationStore(path).LoadAsync(),
            "Unknown future schema versions must be rejected.");
    }

    private static async Task RejectsRelativeDataDirectory(string root)
    {
        var store = new LocalConfigurationStore(Path.Combine(root, "invalid", "config.json"));
        var invalid = new SocksDeckLocalConfiguration(1, Guid.NewGuid(), "relative-data");
        await AssertThrows<InvalidDataException>(() => store.SaveAsync(invalid),
            "Relative data directories must be rejected.");
    }

    private static void ChecksLinuxPermissions(string root)
    {
        if (!OperatingSystem.IsLinux()) return;

        var directory = Path.Combine(root, "roundtrip");
        var file = Path.Combine(directory, "config.json");
        var directoryMode = File.GetUnixFileMode(directory);
        var fileMode = File.GetUnixFileMode(file);

        Assert((directoryMode & (UnixFileMode.GroupWrite | UnixFileMode.OtherRead | UnixFileMode.OtherWrite | UnixFileMode.OtherExecute)) == 0,
            "Configuration directory must not be group-writable or accessible to other users.");
        Assert((fileMode & (UnixFileMode.GroupWrite | UnixFileMode.OtherRead | UnixFileMode.OtherWrite | UnixFileMode.OtherExecute)) == 0,
            "Configuration file must not be group-writable or accessible to other users.");
    }

    private static SocksDeckLocalConfiguration NewConfiguration(string dataDirectory) =>
        new(1, Guid.NewGuid(), Path.GetFullPath(dataDirectory));

    private static void Assert(bool condition, string message)
    {
        if (!condition) throw new InvalidOperationException(message);
    }

    private static async Task AssertThrows<TException>(Func<Task> action, string message)
        where TException : Exception
    {
        try
        {
            await action();
        }
        catch (TException)
        {
            return;
        }

        throw new InvalidOperationException(message);
    }
}
