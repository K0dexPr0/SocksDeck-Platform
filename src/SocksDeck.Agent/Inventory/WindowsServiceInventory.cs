using System.ComponentModel;
using System.Runtime.InteropServices;

namespace SocksDeck.Agent.Inventory;

/// <summary>Read-only Windows Service Control Manager inventory; never starts or changes services.</summary>
public static class WindowsServiceInventory
{
    private const uint ScManagerEnumerateService = 0x0004;
    private const uint ServiceWin32 = 0x0030;
    private const uint ServiceStateAll = 0x0003;
    private const int ErrorMoreData = 234;
    private const int MaximumBufferBytes = 4 * 1024 * 1024;
    private const int MaximumServices = 40;

    public static (string Status, IReadOnlyList<string> Services) ListRunningServices()
    {
        if (!OperatingSystem.IsWindows()) return ("not-applicable", []);
        var manager = OpenSCManager(null, null, ScManagerEnumerateService);
        if (manager == IntPtr.Zero) return ("unavailable", []);
        try
        {
            var buffer = Marshal.AllocHGlobal(MaximumBufferBytes);
            try
            {
                uint bytesNeeded = 0;
                uint returned = 0;
                uint resume = 0;
                var success = EnumServicesStatusEx(
                    manager, 0, ServiceWin32, ServiceStateAll, buffer,
                    MaximumBufferBytes, out bytesNeeded, out returned, ref resume, null);
                var error = success ? 0 : Marshal.GetLastWin32Error();
                if (!success && error != ErrorMoreData) return ("unavailable", []);
                var stride = Marshal.SizeOf<EnumServiceStatusProcess>();
                var services = new List<string>(Math.Min((int)returned, MaximumServices));
                for (var index = 0; index < returned && services.Count < MaximumServices; index++)
                {
                    var itemPointer = IntPtr.Add(buffer, checked((int)index * stride));
                    var item = Marshal.PtrToStructure<EnumServiceStatusProcess>(itemPointer);
                    if (item.Status.CurrentState != 4 || item.ServiceName == IntPtr.Zero) continue;
                    var name = Marshal.PtrToStringUni(item.ServiceName);
                    if (!string.IsNullOrWhiteSpace(name) && name.Length <= 128 && !name.Any(char.IsControl))
                        services.Add(name);
                }
                return (success ? "available" : "partial", services.Distinct(StringComparer.OrdinalIgnoreCase).ToArray());
            }
            finally
            {
                Marshal.FreeHGlobal(buffer);
            }
        }
        catch (Exception exception) when (exception is Win32Exception or OverflowException or ArgumentException)
        {
            return ("unavailable", []);
        }
        finally
        {
            _ = CloseServiceHandle(manager);
        }
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct EnumServiceStatusProcess
    {
        public IntPtr ServiceName;
        public IntPtr DisplayName;
        public ServiceStatusProcess Status;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct ServiceStatusProcess
    {
        public uint ServiceType;
        public uint CurrentState;
        public uint ControlsAccepted;
        public uint Win32ExitCode;
        public uint ServiceSpecificExitCode;
        public uint CheckPoint;
        public uint WaitHint;
        public uint ProcessId;
        public uint ServiceFlags;
    }

    [DllImport("advapi32.dll", EntryPoint = "OpenSCManagerW", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr OpenSCManager(string? machineName, string? databaseName, uint desiredAccess);

    [DllImport("advapi32.dll", EntryPoint = "EnumServicesStatusExW", CharSet = CharSet.Unicode, SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool EnumServicesStatusEx(
        IntPtr serviceManager, int infoLevel, uint serviceType, uint serviceState,
        IntPtr services, int bufferSize, out uint bytesNeeded, out uint servicesReturned,
        ref uint resumeHandle, string? groupName);

    [DllImport("advapi32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool CloseServiceHandle(IntPtr serviceHandle);
}
