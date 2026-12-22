using System.Text.Json;

namespace SocksDeck.Api.Configuration;

public sealed class LocalConfigurationStore
{
    private const int CurrentSchemaVersion = 1;
    private const UnixFileMode DirectoryMode =
        UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute |
        UnixFileMode.GroupRead | UnixFileMode.GroupExecute;
    private const UnixFileMode UnixConfigFileMode =
        UnixFileMode.UserRead | UnixFileMode.UserWrite |
        UnixFileMode.GroupRead;

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        WriteIndented = true
    };

    private readonly string _configurationPath;

    public LocalConfigurationStore(string configurationPath)
    {
        if (string.IsNullOrWhiteSpace(configurationPath))
            throw new ArgumentException("A configuration path is required.", nameof(configurationPath));
        if (!Path.IsPathFullyQualified(configurationPath))
            throw new ArgumentException("The configuration path must be absolute.", nameof(configurationPath));

        _configurationPath = Path.GetFullPath(configurationPath);
    }

    public static string GetDefaultConfigurationPath()
    {
        if (OperatingSystem.IsLinux())
            return "/etc/socksdeck/config.json";

        if (OperatingSystem.IsWindows())
        {
            var commonData = Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData);
            if (string.IsNullOrWhiteSpace(commonData))
                throw new InvalidOperationException("The common application data directory is unavailable.");
            return Path.Combine(commonData, "SocksDeck", "config.json");
        }

        throw new PlatformNotSupportedException("SocksDeck local configuration supports Linux and Windows.");
    }

    public async Task<LocalConfigurationLoadResult> LoadAsync(CancellationToken cancellationToken = default)
    {
        if (!File.Exists(_configurationPath))
            throw new FileNotFoundException("SocksDeck configuration was not found.", _configurationPath);

        byte[] bytes;
        try
        {
            bytes = await File.ReadAllBytesAsync(_configurationPath, cancellationToken);
        }
        catch (IOException)
        {
            throw;
        }

        LocalConfigurationDocument document;
        try
        {
            document = JsonSerializer.Deserialize<LocalConfigurationDocument>(bytes, JsonOptions)
                ?? throw new InvalidDataException("SocksDeck configuration is empty.");
        }
        catch (JsonException exception)
        {
            throw new InvalidDataException("SocksDeck configuration is not valid JSON.", exception);
        }

        var migrated = false;
        SocksDeckLocalConfiguration configuration;

        if (document.SchemaVersion == 0)
        {
            configuration = new SocksDeckLocalConfiguration(
                CurrentSchemaVersion,
                document.InstanceId is { } id && id != Guid.Empty ? id : Guid.NewGuid(),
                document.DataDirectory ?? throw new InvalidDataException("The legacy configuration has no dataDirectory."));
            migrated = true;
        }
        else if (document.SchemaVersion == CurrentSchemaVersion)
        {
            configuration = new SocksDeckLocalConfiguration(
                document.SchemaVersion,
                document.InstanceId ?? Guid.Empty,
                document.DataDirectory ?? string.Empty);
        }
        else
        {
            throw new InvalidDataException($"Unsupported SocksDeck configuration schema version: {document.SchemaVersion}.");
        }

        Validate(configuration);
        return new LocalConfigurationLoadResult(configuration, migrated);
    }

    public async Task SaveAsync(
        SocksDeckLocalConfiguration configuration,
        CancellationToken cancellationToken = default)
    {
        Validate(configuration);

        var directory = Path.GetDirectoryName(_configurationPath)
            ?? throw new InvalidOperationException("The configuration path has no parent directory.");

        Directory.CreateDirectory(directory);
        ApplyDirectoryPermissions(directory);

        if (File.Exists(_configurationPath))
        {
            var previousBytes = await File.ReadAllBytesAsync(_configurationPath, cancellationToken);
            await WriteAtomicallyAsync(_configurationPath + ".bak", previousBytes, cancellationToken);
        }

        var document = new LocalConfigurationDocument
        {
            SchemaVersion = CurrentSchemaVersion,
            InstanceId = configuration.InstanceId,
            DataDirectory = configuration.DataDirectory
        };

        var bytes = JsonSerializer.SerializeToUtf8Bytes(document, JsonOptions);
        await WriteAtomicallyAsync(_configurationPath, bytes, cancellationToken);
    }

    private static void Validate(SocksDeckLocalConfiguration configuration)
    {
        if (configuration.SchemaVersion != CurrentSchemaVersion)
            throw new InvalidDataException($"Configuration schema version must be {CurrentSchemaVersion}.");
        if (configuration.InstanceId == Guid.Empty)
            throw new InvalidDataException("Configuration instanceId must be a non-empty GUID.");
        if (string.IsNullOrWhiteSpace(configuration.DataDirectory) ||
            !Path.IsPathFullyQualified(configuration.DataDirectory) ||
            configuration.DataDirectory.Any(char.IsControl))
            throw new InvalidDataException("Configuration dataDirectory must be a valid absolute path.");

        try
        {
            _ = Path.GetFullPath(configuration.DataDirectory);
        }
        catch (Exception exception) when (exception is ArgumentException or NotSupportedException or PathTooLongException)
        {
            throw new InvalidDataException("Configuration dataDirectory is invalid.", exception);
        }
    }

    private static async Task WriteAtomicallyAsync(
        string destinationPath,
        byte[] content,
        CancellationToken cancellationToken)
    {
        var directory = Path.GetDirectoryName(destinationPath)
            ?? throw new InvalidOperationException("The destination path has no parent directory.");
        var temporaryPath = Path.Combine(directory, $".{Path.GetFileName(destinationPath)}.{Guid.NewGuid():N}.tmp");

        try
        {
            await using (var stream = new FileStream(
                temporaryPath,
                System.IO.FileMode.CreateNew,
                FileAccess.Write,
                FileShare.None,
                bufferSize: 4096,
                options: FileOptions.Asynchronous | FileOptions.WriteThrough))
            {
                if (OperatingSystem.IsLinux())
                    File.SetUnixFileMode(temporaryPath, UnixConfigFileMode);

                await stream.WriteAsync(content, cancellationToken);
                await stream.FlushAsync(cancellationToken);
                stream.Flush(flushToDisk: true);
            }

            File.Move(temporaryPath, destinationPath, overwrite: true);
            if (OperatingSystem.IsLinux())
                File.SetUnixFileMode(destinationPath, UnixConfigFileMode);
        }
        finally
        {
            if (File.Exists(temporaryPath))
                File.Delete(temporaryPath);
        }
    }

    private static void ApplyDirectoryPermissions(string directory)
    {
        if (OperatingSystem.IsLinux())
            File.SetUnixFileMode(directory, DirectoryMode);
    }

    private sealed class LocalConfigurationDocument
    {
        public int SchemaVersion { get; init; }
        public Guid? InstanceId { get; init; }
        public string? DataDirectory { get; init; }
    }
}

public sealed record SocksDeckLocalConfiguration(int SchemaVersion, Guid InstanceId, string DataDirectory);
public sealed record LocalConfigurationLoadResult(SocksDeckLocalConfiguration Configuration, bool RequiresMigration);
