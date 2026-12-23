using System.Text.Json;

namespace SocksDeck.Api.Nodes;

public static class AgentCommandRequestValidator
{
    private static readonly HashSet<string> AllowedOperations = new(StringComparer.Ordinal)
    {
        "host.services.list",
        "host.health.get",
        "agent.version.get"
    };

    public static bool TryValidate(EnqueueAgentCommandRequest? request, out string error)
    {
        error = string.Empty;
        if (request is null || request.IdempotencyKey == Guid.Empty)
            error = "idempotency_key_required";
        else if (!AllowedOperations.Contains(request.Operation))
            error = "operation_not_allowed";
        else if (request.Arguments.ValueKind != JsonValueKind.Object ||
                 request.Arguments.EnumerateObject().Any())
            error = "arguments_must_be_empty_object";
        return error.Length == 0;
    }
}
