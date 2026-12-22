using System.Text.Json;
using SocksDeck.Api.Nodes;

namespace SocksDeck.Api.Tests;

internal static class AgentCommandRequestValidatorTests
{
    public static void Run()
    {
        using var empty = JsonDocument.Parse("{}");
        using var populated = JsonDocument.Parse("{\"path\":\"/etc/passwd\"}");
        var valid = new EnqueueAgentCommandRequest(Guid.NewGuid(), "host.health.get", empty.RootElement);
        Check(AgentCommandRequestValidator.TryValidate(valid, out _),
            "allowlisted read-only operation accepts an empty argument object");

        var unknown = valid with { Operation = "host.shell.exec" };
        Check(!AgentCommandRequestValidator.TryValidate(unknown, out var unknownError) &&
            unknownError == "operation_not_allowed",
            "unknown and arbitrary execution operations are rejected");

        var arbitraryArguments = valid with { Arguments = populated.RootElement };
        Check(!AgentCommandRequestValidator.TryValidate(arbitraryArguments, out var argumentsError) &&
            argumentsError == "arguments_must_be_empty_object",
            "caller-selected paths and arbitrary arguments are rejected");

        var missingIdempotency = valid with { IdempotencyKey = Guid.Empty };
        Check(!AgentCommandRequestValidator.TryValidate(missingIdempotency, out var idempotencyError) &&
            idempotencyError == "idempotency_key_required",
            "idempotency key is mandatory");

        Check(!AgentCommandRequestValidator.TryValidate(null, out _),
            "null command request is rejected");
        Console.WriteLine("Agent command request validation tests passed.");
    }

    private static void Check(bool condition, string description)
    {
        if (!condition)
            throw new InvalidOperationException($"Agent command request validator test failed: {description}.");
    }
}
