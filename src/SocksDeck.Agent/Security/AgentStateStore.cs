using System.Text.Json;

namespace SocksDeck.Agent.Security;

public sealed record AgentState(
    string ServerUrl,
    Guid NodeId,
    string NodeName,
    string Platform,
    string Architecture,
    string AgentVersion);

public sealed class AgentStateStore(AgentKeyStore keyStore)
{
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web)
    {
        WriteIndented = true
    };

    public bool Exists => File.Exists(keyStore.StatePath);

    public void Save(AgentState state)
    {
        ArgumentNullException.ThrowIfNull(state);
        if (state.NodeId == Guid.Empty ||
            !Uri.TryCreate(state.ServerUrl, UriKind.Absolute, out var serverUri) ||
            serverUri.Scheme != Uri.UriSchemeHttps ||
            !string.IsNullOrEmpty(serverUri.UserInfo) ||
            !string.IsNullOrEmpty(serverUri.Query) ||
            !string.IsNullOrEmpty(serverUri.Fragment) ||
            serverUri.AbsolutePath != "/" ||
            string.IsNullOrWhiteSpace(state.NodeName) ||
            string.IsNullOrWhiteSpace(state.Platform) ||
            string.IsNullOrWhiteSpace(state.Architecture) ||
            string.IsNullOrWhiteSpace(state.AgentVersion))
            throw new ArgumentException("Agent state is incomplete or contains an invalid control-plane URL.", nameof(state));

        var bytes = JsonSerializer.SerializeToUtf8Bytes(state, JsonOptions);
        keyStore.WriteSecureFile(keyStore.StatePath, bytes);
    }

    public AgentState Load()
    {
        var bytes = keyStore.ReadSecureFile(keyStore.StatePath);
        try
        {
            var state = JsonSerializer.Deserialize<AgentState>(bytes, JsonOptions)
                ?? throw new InvalidDataException("Agent state file is empty or invalid.");
            if (state.NodeId == Guid.Empty ||
                !Uri.TryCreate(state.ServerUrl, UriKind.Absolute, out var serverUri) ||
                serverUri.Scheme != Uri.UriSchemeHttps ||
                !string.IsNullOrEmpty(serverUri.UserInfo) ||
                !string.IsNullOrEmpty(serverUri.Query) ||
                !string.IsNullOrEmpty(serverUri.Fragment) ||
                serverUri.AbsolutePath != "/" ||
                string.IsNullOrWhiteSpace(state.NodeName) ||
                string.IsNullOrWhiteSpace(state.Platform) ||
                string.IsNullOrWhiteSpace(state.Architecture) ||
                string.IsNullOrWhiteSpace(state.AgentVersion))
                throw new InvalidDataException("Agent state failed integrity validation.");
            return state;
        }
        catch (JsonException exception)
        {
            throw new InvalidDataException("Agent state JSON is invalid.", exception);
        }
        finally
        {
            System.Security.Cryptography.CryptographicOperations.ZeroMemory(bytes);
        }
    }
}
