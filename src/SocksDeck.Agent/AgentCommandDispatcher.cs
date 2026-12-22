using System.Net;
using System.Net.Http.Json;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using SocksDeck.Agent.Runtime;
using SocksDeck.Agent.Security;

namespace SocksDeck.Agent;

public static class AgentCommandDispatcher
{
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web);

    public static async Task<int> RunAsync(string[] args)
    {
        if (args.Length == 0 || args[0] is "help" or "--help" or "-h")
        {
            PrintHelp();
            return 0;
        }

        var keyStore = new AgentKeyStore();
        var stateStore = new AgentStateStore(keyStore);

        try
        {
            return args[0] switch
            {
                "enroll" => await EnrollAsync(args, keyStore, stateStore),
                "recover" => Recover(args, keyStore, stateStore),
                "status" => ShowStatus(keyStore, stateStore),
                "run" => await RunAgentAsync(keyStore, stateStore),
                _ => UnknownCommand()
            };
        }
        catch (TaskCanceledException)
        {
            Console.Error.WriteLine("The control-plane request timed out.");
            return 1;
        }
        catch (OperationCanceledException)
        {
            Console.WriteLine("Operation cancelled.");
            return 130;
        }
        catch (Exception exception) when (
            exception is ArgumentException or IOException or UnauthorizedAccessException or
            CryptographicException or HttpRequestException or InvalidDataException or
            InvalidOperationException or JsonException or PlatformNotSupportedException or
            System.ComponentModel.Win32Exception or System.Security.SecurityException)
        {
            Console.Error.WriteLine(exception.Message);
            return 1;
        }
    }

    private static async Task<int> EnrollAsync(
        string[] args, AgentKeyStore keyStore, AgentStateStore stateStore)
    {
        if (args.Length != 3)
        {
            PrintHelp();
            return 64;
        }

        var serverUri = ValidateServerUri(args[1]);
        var nodeName = args[2];
        if (!IsValidNodeName(nodeName))
            throw new ArgumentException("Node name must start with a letter or digit and contain only letters, digits, dot, dash or underscore (max 128 characters).");

        if (stateStore.Exists)
            throw new InvalidOperationException("This agent is already enrolled. Use status or run.");

        var token = await ReadEnrollmentTokenAsync();
        if (token.Length != 43 || token.Any(character =>
            !char.IsAsciiLetterOrDigit(character) && character is not '-' and not '_'))
            throw new ArgumentException("Enrollment token format is invalid.");

        using var key = File.Exists(keyStore.PrivateKeyPath)
            ? keyStore.LoadPrivateKey()
            : ECDsa.Create(ECCurve.NamedCurves.nistP256);
        if (!File.Exists(keyStore.PrivateKeyPath))
        {
            var privateKeyBytes = key.ExportPkcs8PrivateKey();
            try
            {
                keyStore.SavePrivateKey(privateKeyBytes);
            }
            finally
            {
                CryptographicOperations.ZeroMemory(privateKeyBytes);
            }
        }

        var requestPayload = new
        {
            token,
            nodeName,
            platform = GetPlatform(),
            architecture = GetArchitecture(),
            agentVersion = GetAgentVersion(),
            publicKeySpki = Convert.ToBase64String(key.ExportSubjectPublicKeyInfo())
        };

        using var client = CreateHttpClient(serverUri);
        using var request = new HttpRequestMessage(HttpMethod.Post, "/api/v1/agent/enroll")
        {
            Content = JsonContent.Create(requestPayload, options: JsonOptions)
        };
        using var response = await client.SendAsync(request, HttpCompletionOption.ResponseHeadersRead);

        if (response.StatusCode == HttpStatusCode.Unauthorized)
            throw new InvalidOperationException("Enrollment token is invalid, expired or already consumed. If the control plane created the node but the response was lost, use recover with the node ID from the panel.");
        if (response.StatusCode == HttpStatusCode.Conflict)
            throw new InvalidOperationException("Node name or agent key is already registered. If this was a retry after a lost enrollment response, use recover with the node ID from the panel.");
        if (response.StatusCode != HttpStatusCode.OK)
            throw new HttpRequestException("Enrollment failed with HTTP " + (int)response.StatusCode + ". The private key remains stored securely.");

        var result = await response.Content.ReadFromJsonAsync<EnrollmentResponse>(JsonOptions)
            ?? throw new InvalidDataException("Control plane returned an invalid enrollment response.");
        if (result.NodeId == Guid.Empty)
            throw new InvalidDataException("Control plane returned an empty node identity.");

        stateStore.Save(new AgentState(
            serverUri.GetLeftPart(UriPartial.Authority) + "/",
            result.NodeId,
            nodeName,
            GetPlatform(),
            GetArchitecture(),
            GetAgentVersion()));

        Console.WriteLine("Enrollment accepted.");
        Console.WriteLine("Node ID: " + result.NodeId.ToString("D"));
        Console.WriteLine("Private key saved using platform-protected storage.");
        Console.WriteLine("Next: run the agent as a service account using the 'run' command.");
        return 0;
    }

    private static int Recover(string[] args, AgentKeyStore keyStore, AgentStateStore stateStore)
    {
        if (args.Length is not (3 or 4))
        {
            PrintHelp();
            return 64;
        }

        if (stateStore.Exists)
            throw new InvalidOperationException("This agent already has an enrollment configuration.");

        var serverUri = ValidateServerUri(args[1]);
        if (!Guid.TryParseExact(args[2], "D", out var nodeId) || nodeId == Guid.Empty)
            throw new ArgumentException("Node ID must be a valid UUID in D format.");
        var nodeName = args.Length == 4 ? args[3] : "recovered-node";
        if (!IsValidNodeName(nodeName))
            throw new ArgumentException("Recovered node name is invalid.");

        using var key = keyStore.LoadPrivateKey();
        if (key.KeySize != 256)
            throw new CryptographicException("The existing agent private key is invalid.");
        stateStore.Save(new AgentState(
            serverUri.GetLeftPart(UriPartial.Authority) + "/",
            nodeId,
            nodeName,
            GetPlatform(),
            GetArchitecture(),
            GetAgentVersion()));

        Console.WriteLine("Local agent configuration recovered.");
        Console.WriteLine("Node ID: " + nodeId.ToString("D"));
        Console.WriteLine("The first heartbeat will confirm whether this key belongs to that node.");
        return 0;
    }

    private static int ShowStatus(AgentKeyStore keyStore, AgentStateStore stateStore)
    {
        if (!stateStore.Exists)
        {
            Console.WriteLine(File.Exists(keyStore.PrivateKeyPath)
                ? "Private key exists; enrollment configuration is incomplete. Use recover with the node ID from the control panel."
                : "Agent is not enrolled.");
            return 0;
        }

        var state = stateStore.Load();
        Console.WriteLine("Agent: enrolled");
        Console.WriteLine("Node ID: " + state.NodeId.ToString("D"));
        Console.WriteLine("Node name: " + state.NodeName);
        Console.WriteLine("Control plane: " + state.ServerUrl);
        Console.WriteLine("Platform: " + state.Platform + " / " + state.Architecture);
        Console.WriteLine("Agent version: " + state.AgentVersion);
        Console.WriteLine("Private key: " + (File.Exists(keyStore.PrivateKeyPath) ? "present" : "missing"));
        return 0;
    }

    private static async Task<int> RunAgentAsync(AgentKeyStore keyStore, AgentStateStore stateStore)
    {
        using var client = CreateHttpClient(
            ValidateServerUri(stateStore.Load().ServerUrl));
        using var cancellation = new CancellationTokenSource();
        ConsoleCancelEventHandler handler = (_, eventArgs) =>
        {
            eventArgs.Cancel = true;
            cancellation.Cancel();
        };
        Console.CancelKeyPress += handler;
        try
        {
            var runner = new AgentRunner(client, keyStore, stateStore);
            return await runner.RunAsync(cancellation.Token);
        }
        finally
        {
            Console.CancelKeyPress -= handler;
        }
    }

    private static HttpClient CreateHttpClient(Uri serverUri)
    {
        var handler = new HttpClientHandler
        {
            AllowAutoRedirect = false,
            UseCookies = false
        };
        return new HttpClient(handler)
        {
            BaseAddress = serverUri,
            Timeout = TimeSpan.FromSeconds(15)
        };
    }

    private static Uri ValidateServerUri(string value)
    {
        if (!Uri.TryCreate(value, UriKind.Absolute, out var uri) ||
            uri.Scheme != Uri.UriSchemeHttps ||
            !string.IsNullOrEmpty(uri.UserInfo) ||
            !string.IsNullOrEmpty(uri.Query) ||
            !string.IsNullOrEmpty(uri.Fragment) ||
            uri.AbsolutePath != "/")
            throw new ArgumentException("Control-plane URL must be an HTTPS origin with no path, query or fragment.");
        return uri;
    }

    private static async Task<string> ReadEnrollmentTokenAsync()
    {
        Console.Write("One-time enrollment token: ");
        if (Console.IsInputRedirected)
            return (await Console.In.ReadLineAsync())?.Trim() ?? string.Empty;

        var builder = new StringBuilder(64);
        while (true)
        {
            var key = Console.ReadKey(intercept: true);
            if (key.Key == ConsoleKey.Enter)
                break;
            if (key.Key == ConsoleKey.Backspace)
            {
                if (builder.Length > 0) builder.Length--;
                continue;
            }
            if (!char.IsControl(key.KeyChar) && builder.Length < 128)
                builder.Append(key.KeyChar);
        }
        Console.WriteLine();
        return builder.ToString().Trim();
    }

    private static bool IsValidNodeName(string value) =>
        !string.IsNullOrWhiteSpace(value) &&
        value.Length <= 128 &&
        char.IsAsciiLetterOrDigit(value[0]) &&
        value.All(character =>
            char.IsAsciiLetterOrDigit(character) || character is '-' or '_' or '.');

    private static string GetPlatform() =>
        OperatingSystem.IsWindows() ? "windows" :
        OperatingSystem.IsLinux() ? "linux" :
        throw new PlatformNotSupportedException("SocksDeck Agent currently supports Windows and Linux.");

    private static string GetArchitecture() => RuntimeInformation.ProcessArchitecture switch
    {
        Architecture.X64 => "x64",
        Architecture.Arm64 => "arm64",
        _ => "unknown"
    };

    private static string GetAgentVersion() =>
        typeof(AgentCommandDispatcher).Assembly.GetName().Version?.ToString() ?? "1.0.0";

    private static int UnknownCommand()
    {
        PrintHelp();
        return 64;
    }

    private static void PrintHelp()
    {
        Console.WriteLine("SocksDeck Agent");
        Console.WriteLine("  SocksDeck.Agent enroll <https-control-plane-url> <node-name>");
        Console.WriteLine("      Reads the one-time enrollment token from hidden terminal input or stdin.");
        Console.WriteLine("  SocksDeck.Agent recover <https-control-plane-url> <node-id> [node-name]");
        Console.WriteLine("      Rebuilds local state after an enrollment response was lost; existing private key required.");
        Console.WriteLine("  SocksDeck.Agent status");
        Console.WriteLine("  SocksDeck.Agent run");
        Console.WriteLine();
        Console.WriteLine("The agent currently performs signed heartbeats only. It does not execute remote commands.");
    }

    private sealed record EnrollmentResponse(Guid NodeId, string Status, string Message);
}
