using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Runtime.Versioning;

namespace SocksDeck.Agent.Security;

/// <summary>
/// Stores the agent P-256 private key with platform-specific at-rest protection:
/// DPAPI machine protection plus a restrictive DACL on Windows; owner-only
/// directory/file permissions on Linux.
/// </summary>
public sealed class AgentKeyStore
{
    private const uint CryptProtectUiForbidden = 0x1;
    private const uint CryptProtectLocalMachine = 0x4;
    private const uint DaclSecurityInformation = 0x4;
    private const uint ProtectedDaclSecurityInformation = 0x80000000;
    private const uint SeFileObject = 1;
    private const uint SddlRevision1 = 1;
    private const long MaximumSecureFileBytes = 4 * 1024 * 1024;

    private const string DirectorySddl =
        "D:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)(A;OICI;0x1201ab;;;LS)";
    private const string FileSddl =
        "D:P(A;;FA;;;SY)(A;;FA;;;BA)(A;;FR;;;LS)";
    private const string ServiceWritableFileSddl =
        "D:P(A;;FA;;;SY)(A;;FA;;;BA)(A;;0x13019f;;;LS)";

    public AgentKeyStore(string? rootPath = null)
    {
        RootPath = Path.GetFullPath(rootPath ?? GetDefaultRootPath());
    }

    public string RootPath { get; }
    public string PrivateKeyPath => Path.Combine(RootPath, "agent-key.p8");
    public string StatePath => Path.Combine(RootPath, "agent.json");

    public void SavePrivateKey(byte[] pkcs8PrivateKey)
    {
        ArgumentNullException.ThrowIfNull(pkcs8PrivateKey);
        if (pkcs8PrivateKey.Length is < 64 or > 1024)
            throw new ArgumentException("Private key material length is invalid.", nameof(pkcs8PrivateKey));

        using var key = ECDsa.Create();
        key.ImportPkcs8PrivateKey(pkcs8PrivateKey, out var bytesRead);
        if (bytesRead != pkcs8PrivateKey.Length || key.KeySize != 256 ||
            key.ExportParameters(false).Curve.Oid.Value != "1.2.840.10045.3.1.7")
            throw new CryptographicException("Only a valid ECDSA P-256 PKCS#8 private key can be stored.");

        var storedBytes = OperatingSystem.IsWindows()
            ? ProtectWithDpapi(pkcs8PrivateKey)
            : OperatingSystem.IsLinux()
                ? pkcs8PrivateKey.ToArray()
                : throw new PlatformNotSupportedException("SocksDeck Agent currently supports Windows and Linux.");

        try
        {
            WriteSecureFile(PrivateKeyPath, storedBytes);
        }
        finally
        {
            CryptographicOperations.ZeroMemory(storedBytes);
        }
    }

    public ECDsa LoadPrivateKey()
    {
        var storedBytes = ReadSecureFile(PrivateKeyPath);
        byte[] privateKeyBytes = [];
        try
        {
            privateKeyBytes = OperatingSystem.IsWindows()
                ? UnprotectWithDpapi(storedBytes)
                : OperatingSystem.IsLinux()
                    ? storedBytes.ToArray()
                    : throw new PlatformNotSupportedException("SocksDeck Agent currently supports Windows and Linux.");

            var key = ECDsa.Create();
            try
            {
                key.ImportPkcs8PrivateKey(privateKeyBytes, out var bytesRead);
                if (bytesRead != privateKeyBytes.Length || key.KeySize != 256 ||
                    key.ExportParameters(false).Curve.Oid.Value != "1.2.840.10045.3.1.7")
                    throw new CryptographicException("Stored agent key is not a valid P-256 private key.");
                return key;
            }
            catch
            {
                key.Dispose();
                throw;
            }
        }
        finally
        {
            CryptographicOperations.ZeroMemory(storedBytes);
            if (privateKeyBytes.Length > 0)
                CryptographicOperations.ZeroMemory(privateKeyBytes);
        }
    }

    public void WriteSecureFile(string path, byte[] bytes, bool serviceWritable = false)
    {
        ArgumentNullException.ThrowIfNull(bytes);
        if (!OperatingSystem.IsWindows() && !OperatingSystem.IsLinux())
            throw new PlatformNotSupportedException("SocksDeck Agent currently supports Windows and Linux.");

        EnsureSecureDirectory();
        var fullPath = Path.GetFullPath(path);
        var rootPrefix = RootPath.EndsWith(Path.DirectorySeparatorChar)
            ? RootPath
            : RootPath + Path.DirectorySeparatorChar;
        if (!fullPath.StartsWith(rootPrefix, OperatingSystem.IsWindows()
            ? StringComparison.OrdinalIgnoreCase : StringComparison.Ordinal))
            throw new ArgumentException("Secure state files must remain inside the agent data directory.", nameof(path));
        if (File.Exists(fullPath) &&
            (File.GetAttributes(fullPath) & FileAttributes.ReparsePoint) != 0)
            throw new IOException("SocksDeck Agent refuses to replace a reparse-point file.");

        var temporaryPath = Path.Combine(RootPath, ".socksdeck-" + Guid.NewGuid().ToString("N") + ".tmp");
        try
        {
            using (var stream = new FileStream(
                temporaryPath, FileMode.CreateNew, FileAccess.Write, FileShare.None,
                4096, FileOptions.WriteThrough))
            {
                stream.Write(bytes);
                stream.Flush(flushToDisk: true);
            }

            ApplyFileProtection(temporaryPath, serviceWritable);
            File.Move(temporaryPath, fullPath, overwrite: true);
            ApplyFileProtection(fullPath, serviceWritable);
        }
        finally
        {
            if (File.Exists(temporaryPath))
                File.Delete(temporaryPath);
        }
    }

    public byte[] ReadSecureFile(string path)
    {
        var fullPath = Path.GetFullPath(path);
        var rootPrefix = RootPath.EndsWith(Path.DirectorySeparatorChar)
            ? RootPath
            : RootPath + Path.DirectorySeparatorChar;
        if (!fullPath.StartsWith(rootPrefix, OperatingSystem.IsWindows()
            ? StringComparison.OrdinalIgnoreCase : StringComparison.Ordinal))
            throw new ArgumentException("Secure state files must remain inside the agent data directory.", nameof(path));
        if (!File.Exists(fullPath))
            throw new FileNotFoundException("SocksDeck Agent state file is missing.", fullPath);

        if (!Directory.Exists(RootPath) ||
            (File.GetAttributes(RootPath) & FileAttributes.ReparsePoint) != 0 ||
            (File.GetAttributes(fullPath) & FileAttributes.ReparsePoint) != 0)
            throw new IOException("SocksDeck Agent refuses reparse-point or missing data paths.");

        if (OperatingSystem.IsLinux())
        {
            var directoryMode = File.GetUnixFileMode(RootPath);
            var fileMode = File.GetUnixFileMode(fullPath);
            var sharedPermissions = UnixFileMode.GroupRead | UnixFileMode.GroupWrite | UnixFileMode.GroupExecute |
                                    UnixFileMode.OtherRead | UnixFileMode.OtherWrite | UnixFileMode.OtherExecute;
            if ((directoryMode & sharedPermissions) != 0)
                throw new UnauthorizedAccessException("Agent data directory permissions must be owner-only (0700).");
            if ((fileMode & sharedPermissions) != 0 || (fileMode & UnixFileMode.UserExecute) != 0)
                throw new UnauthorizedAccessException("Agent key/state file permissions must be owner-only (0600).");
        }

        var fileLength = new FileInfo(fullPath).Length;
        if (fileLength < 0 || fileLength > MaximumSecureFileBytes)
            throw new InvalidDataException("SocksDeck Agent secure state file exceeds the maximum supported size.");

        return File.ReadAllBytes(fullPath);
    }

    private void EnsureSecureDirectory()
    {
        Directory.CreateDirectory(RootPath);
        if ((File.GetAttributes(RootPath) & FileAttributes.ReparsePoint) != 0)
            throw new IOException("SocksDeck Agent data directory cannot be a reparse point.");

        if (OperatingSystem.IsWindows())
            ApplyWindowsDacl(RootPath, DirectorySddl);
        else
            File.SetUnixFileMode(RootPath,
                UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute);
    }

    private static void ApplyFileProtection(string path, bool serviceWritable)
    {
        if (OperatingSystem.IsWindows())
            ApplyWindowsDacl(path, serviceWritable ? ServiceWritableFileSddl : FileSddl);
        else
            File.SetUnixFileMode(path, UnixFileMode.UserRead | UnixFileMode.UserWrite);
    }

    private static string GetDefaultRootPath()
    {
        if (OperatingSystem.IsWindows())
        {
            var commonData = Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData);
            if (string.IsNullOrWhiteSpace(commonData))
                commonData = @"C:\ProgramData";
            return Path.Combine(commonData, "SocksDeck", "Agent");
        }

        if (OperatingSystem.IsLinux())
            return "/var/lib/socksdeck-agent";

        throw new PlatformNotSupportedException("SocksDeck Agent currently supports Windows and Linux.");
    }

    [SupportedOSPlatform("windows")]
    private static byte[] ProtectWithDpapi(byte[] input)
    {
        var inputBlob = CreateBlob(input);
        try
        {
            if (!CryptProtectData(ref inputBlob, "SocksDeck Agent private key",
                IntPtr.Zero, IntPtr.Zero, IntPtr.Zero,
                CryptProtectUiForbidden | CryptProtectLocalMachine, out var outputBlob))
                throw new Win32Exception(Marshal.GetLastWin32Error(), "DPAPI could not protect the agent key.");

            try { return CopyBlob(outputBlob); }
            finally { ZeroAndLocalFree(outputBlob); }
        }
        finally
        {
            ZeroAndFreeHGlobal(inputBlob.Data, inputBlob.Length);
        }
    }

    [SupportedOSPlatform("windows")]
    private static byte[] UnprotectWithDpapi(byte[] input)
    {
        var inputBlob = CreateBlob(input);
        try
        {
            if (!CryptUnprotectData(ref inputBlob, IntPtr.Zero,
                IntPtr.Zero, IntPtr.Zero, IntPtr.Zero,
                CryptProtectUiForbidden, out var outputBlob))
                throw new Win32Exception(Marshal.GetLastWin32Error(), "DPAPI could not unprotect the agent key.");

            try { return CopyBlob(outputBlob); }
            finally { ZeroAndLocalFree(outputBlob); }
        }
        finally
        {
            ZeroAndFreeHGlobal(inputBlob.Data, inputBlob.Length);
        }
    }

    [SupportedOSPlatform("windows")]
    private static void ApplyWindowsDacl(string path, string sddl)
    {
        if (!ConvertStringSecurityDescriptorToSecurityDescriptor(
            sddl, SddlRevision1, out var descriptor, out _))
            throw new Win32Exception(Marshal.GetLastWin32Error(), "Could not create the agent data ACL.");

        try
        {
            if (!GetSecurityDescriptorDacl(descriptor, out var present, out var dacl, out _) || !present)
                throw new Win32Exception(Marshal.GetLastWin32Error(), "Could not read the agent data ACL.");

            var result = SetNamedSecurityInfo(
                path, SeFileObject,
                DaclSecurityInformation | ProtectedDaclSecurityInformation,
                IntPtr.Zero, IntPtr.Zero, dacl, IntPtr.Zero);
            if (result != 0)
                throw new Win32Exception((int)result, "Could not apply the agent data ACL.");
        }
        finally
        {
            LocalFree(descriptor);
        }
    }

    private static DataBlob CreateBlob(byte[] bytes)
    {
        var pointer = Marshal.AllocHGlobal(bytes.Length);
        Marshal.Copy(bytes, 0, pointer, bytes.Length);
        return new DataBlob { Length = bytes.Length, Data = pointer };
    }

    private static void ZeroAndFreeHGlobal(IntPtr pointer, int length)
    {
        if (pointer == IntPtr.Zero) return;
        if (length > 0) Marshal.Copy(new byte[length], 0, pointer, length);
        Marshal.FreeHGlobal(pointer);
    }

    private static void ZeroAndLocalFree(DataBlob blob)
    {
        if (blob.Data == IntPtr.Zero) return;
        if (blob.Length > 0) Marshal.Copy(new byte[blob.Length], 0, blob.Data, blob.Length);
        LocalFree(blob.Data);
    }

    private static byte[] CopyBlob(DataBlob blob)
    {
        if (blob.Length <= 0 || blob.Data == IntPtr.Zero)
            throw new CryptographicException("DPAPI returned an empty data blob.");
        var result = new byte[blob.Length];
        Marshal.Copy(blob.Data, result, 0, blob.Length);
        return result;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct DataBlob
    {
        public int Length;
        public IntPtr Data;
    }

    [DllImport("crypt32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool CryptProtectData(
        ref DataBlob input, string description, IntPtr optionalEntropy,
        IntPtr reserved, IntPtr prompt, uint flags, out DataBlob output);

    [DllImport("crypt32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool CryptUnprotectData(
        ref DataBlob input, IntPtr description, IntPtr optionalEntropy,
        IntPtr reserved, IntPtr prompt, uint flags, out DataBlob output);

    [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool ConvertStringSecurityDescriptorToSecurityDescriptor(
        string stringSecurityDescriptor, uint revision, out IntPtr securityDescriptor, out uint securityDescriptorSize);

    [DllImport("advapi32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool GetSecurityDescriptorDacl(
        IntPtr securityDescriptor, out bool daclPresent, out IntPtr dacl, out bool daclDefaulted);

    [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    private static extern uint SetNamedSecurityInfo(
        string objectName, uint objectType, uint securityInfo,
        IntPtr owner, IntPtr group, IntPtr dacl, IntPtr sacl);

    [DllImport("kernel32.dll")]
    private static extern IntPtr LocalFree(IntPtr memory);
}
