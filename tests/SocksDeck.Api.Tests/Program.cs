using SocksDeck.Api.Inventory;
using SocksDeck.Agent.Inventory;
using SocksDeck.Api.Tests;
using SocksDeck.Api.Operations;
using SocksDeck.Api.Security;
using SocksDeck.Api.Tenancy;
using SocksDeck.Api.Nodes;

var inventory = await new HostInventoryService().CollectAsync();
var failures = new List<string>();
void Check(string name, bool condition) { if (!condition) failures.Add(name); }

Check("hostname is present", !string.IsNullOrWhiteSpace(inventory.Hostname));
Check("operating system is present", !string.IsNullOrWhiteSpace(inventory.OperatingSystem));
Check("architecture is present", !string.IsNullOrWhiteSpace(inventory.Architecture));
Check("logical processor count is positive", inventory.LogicalProcessorCount > 0);
Check("collection timestamp is UTC", inventory.CollectedAt.Offset == TimeSpan.Zero);
Check("systemd status is explicit", new[] { "available", "not-applicable", "not-detected", "unavailable", "timeout" }.Contains(inventory.Systemd.Status));
Check("memory values are non-negative", (!inventory.Memory.TotalBytes.HasValue || inventory.Memory.TotalBytes >= 0) && (!inventory.Memory.AvailableBytes.HasValue || inventory.Memory.AvailableBytes >= 0));
Check("available memory does not exceed total memory", !inventory.Memory.TotalBytes.HasValue || !inventory.Memory.AvailableBytes.HasValue || inventory.Memory.AvailableBytes.GetValueOrDefault() <= inventory.Memory.TotalBytes.GetValueOrDefault());
Check("disk capacities are non-negative", inventory.Disks.All(disk => disk.TotalBytes >= 0 && disk.AvailableBytes >= 0));
Check("disk records have valid filesystem names", inventory.Disks.All(disk => !string.IsNullOrWhiteSpace(disk.FileSystem)));
Check("network interfaces have names and statuses", inventory.NetworkInterfaces.All(item => !string.IsNullOrWhiteSpace(item.Name) && !string.IsNullOrWhiteSpace(item.Status)));
Check("running services have unit names", inventory.Systemd.RunningServices.All(service => service.Unit.EndsWith(".service", StringComparison.Ordinal)));

try
{
    await LocalConfigurationStoreTests.RunAsync();
    ServiceOperationPlannerTests.Run();
    ServiceOperationPreflightTests.Run();
    ServiceOperationApprovalPolicyTests.Run();
    PostgresPersistenceRegistrationTests.Run();
    AuthenticationRegistrationTests.Run();
    LocalAuthenticationInputValidatorTests.Run();
    ProtocolEngineServiceTests.Run();
    await HostServiceManagerTests.RunAsync();
    TenantRoleAuthorizationTests.Run();
    AgentEnrollmentRequestValidatorTests.Run();
    AgentHeartbeatServiceTests.Run();
    AgentCommandServiceTests.Run();
    AgentCommandRequestValidatorTests.Run();
    AgentRuntimeTests.Run();
    await AgentTelemetryCollectorTests.RunAsync();
    await PostgresServiceOperationStoreTests.RunIfConfiguredAsync();
    Console.WriteLine("API, agent runtime, telemetry, authentication, tenant isolation and security tests passed.");
}
catch (Exception exception)
{
    failures.Add($"Test suite exception: {exception.Message}");
}

if (failures.Count > 0)
{
    foreach (var failure in failures) Console.Error.WriteLine($"FAIL: {failure}");
    return 1;
}

Console.WriteLine($"Host inventory tests passed ({inventory.OperatingSystem}; {inventory.LogicalProcessorCount} logical CPUs).");
return 0;
