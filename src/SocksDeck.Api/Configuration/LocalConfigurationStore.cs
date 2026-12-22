using System.Security.Cryptography;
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

    /// <summary>
    /// Creates a protected, fixed-location recovery snapshot of the current validated
    /// configuration. The caller cannot choose a backup path.
    /// </summary>
    public async Task<LocalConfigurationBackupResult> CreateRecoveryBackupAsync(
        CancellationToken cancellationToken = default)
    {
        if (!File.Exists(_configurationPath))
            throw new FileNotFoundException("SocksDeck configuration was not found.", _configurationPath);

        var content = await File.ReadAllBytesAsync(_configurationPath, cancellationToken);
        ValidateConfigurationBytes(content);

        var contentSha256 = Convert.ToHexString(SHA256.HashData(content));
        var envelope = new LocalConfigurationBackupDocument
        {
            BackupSchemaVersion = 1,
            CreatedAtUtc = DateTimeOffset.UtcNow,
            ContentSha256 = contentSha256,
            ContentBase64 = Convert.ToBase64String(content)
        };

        var backupBytes = JsonSerializer.SerializeToUtf8Bytes(envelope, JsonOptions);
        await WriteAtomicallyAsync(_configurationPath + ".recovery", backupBytes, cancellationToken);

        return new LocalConfigurationBackupResult(
            envelope.CreatedAtUtc,
            contentSha256,
            content.Length,
            _configurationPath + ".recovery");
    }

    /// <summary>
    /// Restores only the fixed recovery snapshot, after checking its expected SHA-256,
    /// envelope integrity and configuration schema. The current file is preserved
    /// at a fixed pre-restore path before the atomic replacement.
    /// </summary>
    public async Task<LocalConfigurationRestoreResult> RestoreRecoveryBackupAsync(
        string expectedContentSha256,
        CancellationToken cancellationToken = default)
    {
        if (string.IsNullOrWhiteSpace(expectedContentSha256) ||
            expectedContentSha256.Length != 64 ||
            !expectedContentSha256.All(Uri.IsHexDigit))
            throw new ArgumentException("A 64-character SHA-256 fingerprint is required.", nameof(expectedContentSha256));

        var backupPath = _configurationPath + ".recovery";
        if (!File.Exists(backupPath))
            throw new FileNotFoundException("SocksDeck recovery backup was not found.", backupPath);

        var backupBytes = await File.ReadAllBytesAsync(backupPath, cancellationToken);
        LocalConfigurationBackupDocument envelope;
        try
        {
            envelope = JsonSerializer.Deserialize<LocalConfigurationBackupDocument>(backupBytes, JsonOptions)
                ?? throw new InvalidDataException("SocksDeck recovery backup is empty.");
        }
        catch (JsonException exception)
        {
            throw new InvalidDataException("SocksDeck recovery backup is not valid JSON.", exception);
        }

        if (envelope.BackupSchemaVersion != 1 ||
            string.IsNullOrWhiteSpace(envelope.ContentSha256) ||
            envelope.ContentSha256.Length != 64 ||
            !envelope.ContentSha256.All(Uri.IsHexDigit) ||
            string.IsNullOrWhiteSpace(envelope.ContentBase64))
            throw new InvalidDataException("SocksDeck recovery backup metadata is invalid.");

        byte[] content;
        try
        {
            content = Convert.FromBase64String(envelope.ContentBase64);
        }
        catch (FormatException exception)
        {
            throw new InvalidDataException("SocksDeck recovery backup payload is invalid.", exception);
        }

        var actualSha256 = Convert.ToHexString(SHA256.HashData(content));
        var expectedBytes = Convert.FromHexString(expectedContentSha256);
        var envelopeHashBytes = Convert.FromHexString(envelope.ContentSha256);
        var actualHashBytes = Convert.FromHexString(actualSha256);

        if (!CryptographicOperations.FixedTimeEquals(actualHashBytes, expectedBytes) ||
            !CryptographicOperations.FixedTimeEquals(actualHashBytes, envelopeHashBytes))
            throw new InvalidDataException("SocksDeck recovery backup SHA-256 verification failed.");

        ValidateConfigurationBytes(content);

        string? preRestoreSha256 = null;
        if (File.Exists(_configurationPath))
        {
            var currentBytes = await File.ReadAllBytesAsync(_configurationPath, cancellationToken);
            preRestoreSha256 = Convert.ToHexString(SHA256.HashData(currentBytes));
            await WriteAtomicallyAsync(_configurationPath + ".pre-restore", currentBytes, cancellationToken);
        }

        await WriteAtomicallyAsync(_configurationPath, content, cancellationToken);

        return new LocalConfigurationRestoreResult(
            actualSha256,
            preRestoreSha256,
            _configurationPath);
    }

    private static void ValidateConfigurationBytes(byte[] bytes)
    {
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

        SocksDeckLocalConfiguration configuration;
        if (document.SchemaVersion == 0)
        {
            configuration = new SocksDeckLocalConfiguration(
                CurrentSchemaVersion,
                document.InstanceId is { } id && id != Guid.Empty ? id : Guid.NewGuid(),
                document.DataDirectory ?? throw new InvalidDataException("The legacy configuration has no dataDirectory."));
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

    private sealed class LocalConfigurationBackupDocument
    {
        public int BackupSchemaVersion { get; init; }
        public DateTimeOffset CreatedAtUtc { get; init; }
        public string ContentSha256 { get; init; } = string.Empty;
        public string ContentBase64 { get; init; } = string.Empty;
    }
}

public sealed record SocksDeckLocalConfiguration(int SchemaVersion, Guid InstanceId, string DataDirectory);
public sealed record LocalConfigurationLoadResult(SocksDeckLocalConfiguration Configuration, bool RequiresMigration);
public sealed record LocalConfigurationBackupResult(DateTimeOffset CreatedAtUtc, string ContentSha256, int ContentLength, string BackupPath);
public sealed record LocalConfigurationRestoreResult(string RestoredContentSha256, string? PreRestoreContentSha256, string ConfigurationPath);
