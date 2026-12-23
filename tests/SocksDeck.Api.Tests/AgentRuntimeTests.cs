using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using SocksDeck.Agent;
using SocksDeck.Agent.Protocol;
using SocksDeck.Agent.Security;
using SocksDeck.Api.Nodes;

namespace SocksDeck.Api.Tests;

internal static class AgentRuntimeTests
{
    public static void Run()
    {
        Check(AgentHost.WindowsServiceName == "SocksDeckAgent",
            "Windows service host identity matches the installer and service inventory name");
        var root = Path.Combine(Path.GetTempPath(), "socksdeck-agent-tests", Guid.NewGuid().ToString("N"));
        var outsidePath = Path.Combine(Path.GetTempPath(), "socksdeck-agent-outside-" + Guid.NewGuid().ToString("N"));
        try
        {
            var keyStore = new AgentKeyStore(root);
            using var originalKey = ECDsa.Create(ECCurve.NamedCurves.nistP256);
            var privateKeyBytes = originalKey.ExportPkcs8PrivateKey();
            var originalPrivateKeyCopy = privateKeyBytes.ToArray();
            try
            {
                keyStore.SavePrivateKey(privateKeyBytes);
            }
            finally
            {
                CryptographicOperations.ZeroMemory(privateKeyBytes);
            }

            Check(File.Exists(keyStore.PrivateKeyPath), "agent private key is persisted");
            var storedBytes = keyStore.ReadSecureFile(keyStore.PrivateKeyPath);
            if (OperatingSystem.IsWindows())
                Check(!storedBytes.SequenceEqual(originalPrivateKeyCopy),
                    "Windows private key is DPAPI protected at rest");
            else if (OperatingSystem.IsLinux())
                Check(storedBytes.SequenceEqual(originalPrivateKeyCopy),
                    "Linux private key is stored only inside its owner-only data directory");
            CryptographicOperations.ZeroMemory(storedBytes);
            CryptographicOperations.ZeroMemory(originalPrivateKeyCopy);

            using var loadedKey = keyStore.LoadPrivateKey();
            var nodeId = Guid.NewGuid();
            var heartbeat = AgentRequestSigner.CreateHeartbeat(loadedKey, nodeId);
            var timestamp = long.Parse(heartbeat.Timestamp, System.Globalization.CultureInfo.InvariantCulture);
            var agentCanonical = AgentRequestSigner.CreateCanonicalMessage(nodeId, timestamp, heartbeat.Nonce);
            var apiCanonical = AgentHeartbeatService.CreateCanonicalMessage(nodeId, timestamp, heartbeat.Nonce);
            Check(string.Equals(agentCanonical, apiCanonical, StringComparison.Ordinal),
                "agent and API use byte-for-byte identical heartbeat canonicalization");

            var signatureBytes = DecodeBase64Url(heartbeat.Signature);
            using var publicKey = ECDsa.Create();
            publicKey.ImportSubjectPublicKeyInfo(originalKey.ExportSubjectPublicKeyInfo(), out _);
            Check(publicKey.VerifyData(Encoding.UTF8.GetBytes(apiCanonical), signatureBytes,
                HashAlgorithmName.SHA256, DSASignatureFormat.Rfc3279DerSequence),
                "persisted agent key creates a signature accepted by the API verification algorithm");
            CryptographicOperations.ZeroMemory(signatureBytes);

            var pollSigned = AgentRequestSigner.CreateCommandPoll(loadedKey, nodeId);
            var pollTimestamp = long.Parse(pollSigned.Timestamp, System.Globalization.CultureInfo.InvariantCulture);
            var pollBodyHash = AgentRequestSigner.EncodeBase64Url(SHA256.HashData(Array.Empty<byte>()));
            var agentPollCanonical = AgentRequestSigner.CreateV2CanonicalMessage(nodeId, pollTimestamp,
                AgentRequestSigner.CommandPollMethod, AgentRequestSigner.CommandPollPath,
                pollSigned.Nonce, pollBodyHash);
            var apiPollCanonical = AgentCommandService.CreateCanonicalMessage(nodeId, pollTimestamp,
                AgentCommandService.PollMethod, AgentCommandService.PollPath, pollSigned.Nonce, pollBodyHash);
            Check(agentPollCanonical == apiPollCanonical, "agent and API command poll canonicalization match");
            var pollSignature = DecodeBase64Url(pollSigned.Signature);
            Check(publicKey.VerifyData(Encoding.UTF8.GetBytes(apiPollCanonical), pollSignature,
                HashAlgorithmName.SHA256, DSASignatureFormat.Rfc3279DerSequence),
                "agent command poll signature verifies with the enrolled public key");
            CryptographicOperations.ZeroMemory(pollSignature);

            var resultBody = Encoding.UTF8.GetBytes("""{"commandId":"00000000-0000-0000-0000-000000000001"}""");
            var resultSigned = AgentRequestSigner.CreateCommandResult(loadedKey, nodeId, resultBody);
            var resultTimestamp = long.Parse(resultSigned.Timestamp, System.Globalization.CultureInfo.InvariantCulture);
            var resultHash = AgentRequestSigner.EncodeBase64Url(SHA256.HashData(resultBody));
            var agentResultCanonical = AgentRequestSigner.CreateV2CanonicalMessage(nodeId, resultTimestamp,
                AgentRequestSigner.CommandResultMethod, AgentRequestSigner.CommandResultPath,
                resultSigned.Nonce, resultHash);
            var apiResultCanonical = AgentCommandService.CreateCanonicalMessage(nodeId, resultTimestamp,
                AgentCommandService.ResultMethod, AgentCommandService.ResultPath, resultSigned.Nonce, resultHash);
            Check(agentResultCanonical == apiResultCanonical, "agent and API command result canonicalization match");
            var resultSignature = DecodeBase64Url(resultSigned.Signature);
            Check(publicKey.VerifyData(Encoding.UTF8.GetBytes(apiResultCanonical), resultSignature,
                HashAlgorithmName.SHA256, DSASignatureFormat.Rfc3279DerSequence),
                "agent command result signature verifies with the enrolled public key");
            CryptographicOperations.ZeroMemory(resultSignature);
            CryptographicOperations.ZeroMemory(resultBody);

            var journal = new SocksDeck.Agent.Runtime.AgentCommandJournal(keyStore);
            var journalCommandId = Guid.NewGuid();
            var journalPayloadHash = new string('A', 43);
            var journalPayloadJson = "{\"commandId\":\"" + journalCommandId.ToString("D") + "\",\"payloadSha256\":\"" + journalPayloadHash + "\",\"status\":\"succeeded\",\"resultCode\":\"ok\",\"result\":{\"status\":\"ok\"}}";
            var journalPayload = Convert.ToBase64String(Encoding.UTF8.GetBytes(journalPayloadJson));
            var journalEntry = new SocksDeck.Agent.Runtime.PendingAgentCommandResult(
                journalCommandId, journalPayloadHash, journalPayload, DateTimeOffset.UtcNow);
            journal.Store(journalEntry);
            Check(journal.GetPending().Count == 1 && journal.Find(journalCommandId) is not null,
                "agent command result is durably journaled before network acknowledgement");
            var recoveredJournal = new SocksDeck.Agent.Runtime.AgentCommandJournal(keyStore);
            Check(recoveredJournal.Find(journalCommandId) is not null,
                "unacknowledged command result survives journal reconstruction");
            recoveredJournal.ScheduleRetry(journalCommandId, 503);
            var retryEntry = recoveredJournal.Find(journalCommandId);
            Check(recoveredJournal.GetPending().Count == 1 && retryEntry is not null &&
                retryEntry.DeliveryAttempts == 1 && retryEntry.LastHttpStatus == 503 &&
                retryEntry.NextAttemptAt.HasValue && retryEntry.NextAttemptAt.Value > DateTimeOffset.UtcNow,
                "transient result delivery failures persist a bounded retry schedule across restarts");

            var dueJournal = new SocksDeck.Agent.Runtime.AgentCommandJournal(
                new AgentKeyStore(Path.Combine(root, "due-results")));
            var delayedResultId = Guid.NewGuid();
            var delayedResultJson = JsonSerializer.Serialize(new
            {
                commandId = delayedResultId.ToString("D"),
                payloadSha256 = journalPayloadHash,
                status = "succeeded",
                resultCode = "ok"
            }, new JsonSerializerOptions(JsonSerializerDefaults.Web));
            dueJournal.Store(new SocksDeck.Agent.Runtime.PendingAgentCommandResult(
                delayedResultId, journalPayloadHash,
                Convert.ToBase64String(Encoding.UTF8.GetBytes(delayedResultJson)),
                DateTimeOffset.UtcNow, NextAttemptAt: DateTimeOffset.UtcNow.AddMinutes(3)));
            var readyResultId = Guid.NewGuid();
            var readyResultJson = JsonSerializer.Serialize(new
            {
                commandId = readyResultId.ToString("D"),
                payloadSha256 = journalPayloadHash,
                status = "succeeded",
                resultCode = "ok"
            }, new JsonSerializerOptions(JsonSerializerDefaults.Web));
            dueJournal.Store(new SocksDeck.Agent.Runtime.PendingAgentCommandResult(
                readyResultId, journalPayloadHash,
                Convert.ToBase64String(Encoding.UTF8.GetBytes(readyResultJson)),
                DateTimeOffset.UtcNow));
            Check(dueJournal.GetNextDue(DateTimeOffset.UtcNow)?.CommandId == readyResultId,
                "a delayed retry at the outbox head does not block a later result that is due");
            recoveredJournal.MarkDeadLetter(journalCommandId, 422);
            var deadLetter = recoveredJournal.Find(journalCommandId);
            Check(recoveredJournal.GetPending().Count == 0 && deadLetter is { IsDeadLetter: true, LastHttpStatus: 422, DeadLetteredAt: not null },
                "permanent HTTP rejection is quarantined and excluded from active delivery without deleting its payload");
            var recoveredDeadLetterJournal = new SocksDeck.Agent.Runtime.AgentCommandJournal(keyStore);
            var persistedDeadLetter = recoveredDeadLetterJournal.Find(journalCommandId);
            Check(persistedDeadLetter is { IsDeadLetter: true } &&
                persistedDeadLetter.ResultPayloadBase64 == journalPayload,
                "dead-letter status and exact original result payload survive agent restart");
            recoveredDeadLetterJournal.Remove(journalCommandId);
            Check(recoveredDeadLetterJournal.Find(journalCommandId) is null,
                "explicit journal removal clears an acknowledged or operator-resolved result");

            var capacityKeyStore = new AgentKeyStore(Path.Combine(root, "capacity"));
            var capacityJournal = new SocksDeck.Agent.Runtime.AgentCommandJournal(capacityKeyStore);
            Check(capacityJournal.CanAcceptNewCommand,
                "an empty agent command journal permits polling a new command");
            var capacityEntries = Enumerable.Range(0, 256).Select(_ =>
            {
                var commandId = Guid.NewGuid();
                var payloadJson = JsonSerializer.Serialize(new
                {
                    commandId = commandId.ToString("D"),
                    payloadSha256 = journalPayloadHash,
                    status = "failed",
                    errorCode = "execution_failed"
                }, new JsonSerializerOptions(JsonSerializerDefaults.Web));
                return new SocksDeck.Agent.Runtime.PendingAgentCommandResult(
                    commandId, journalPayloadHash, Convert.ToBase64String(Encoding.UTF8.GetBytes(payloadJson)),
                    DateTimeOffset.UtcNow, IsDeadLetter: true, LastHttpStatus: 422, DeadLetteredAt: DateTimeOffset.UtcNow);
            }).ToArray();
            var capacityBytes = JsonSerializer.SerializeToUtf8Bytes(
                capacityEntries, new JsonSerializerOptions(JsonSerializerDefaults.Web));
            try
            {
                capacityKeyStore.WriteSecureFile(
                    Path.Combine(capacityKeyStore.RootPath, "command-outbox.json"), capacityBytes, serviceWritable: true);
            }
            finally
            {
                CryptographicOperations.ZeroMemory(capacityBytes);
            }
            Check(!capacityJournal.CanAcceptNewCommand && capacityJournal.GetPending().Count == 0,
                "dead-letter entries count toward the bounded journal capacity even though they are excluded from active delivery");
            var newCapacityCommandId = Guid.NewGuid();
            var newCapacityPayload = JsonSerializer.Serialize(new
            {
                commandId = newCapacityCommandId.ToString("D"),
                payloadSha256 = journalPayloadHash,
                status = "succeeded",
                resultCode = "ok"
            }, new JsonSerializerOptions(JsonSerializerDefaults.Web));
            var newCapacityEntry = new SocksDeck.Agent.Runtime.PendingAgentCommandResult(
                newCapacityCommandId, journalPayloadHash,
                Convert.ToBase64String(Encoding.UTF8.GetBytes(newCapacityPayload)), DateTimeOffset.UtcNow);
            var fullJournalRejectedNewEntry = false;
            try { capacityJournal.Store(newCapacityEntry); }
            catch (InvalidOperationException) { fullJournalRejectedNewEntry = true; }
            Check(fullJournalRejectedNewEntry,
                "a full journal containing dead letters refuses new command results instead of dropping quarantined evidence");

            var invalidOutboxEntryRejected = false;
            try
            {
                journal.Store(journalEntry with { ResultPayloadBase64 = "not-base64" });
            }
            catch (ArgumentException) { invalidOutboxEntryRejected = true; }
            Check(invalidOutboxEntryRejected, "agent outbox rejects malformed result payloads before persistence");

            var outboxPath = Path.Combine(keyStore.RootPath, "command-outbox.json");
            keyStore.WriteSecureFile(outboxPath, Encoding.UTF8.GetBytes("[null]"), serviceWritable: true);
            var nullOutboxEntryRejected = false;
            try { _ = recoveredJournal.GetPending(); }
            catch (InvalidDataException) { nullOutboxEntryRejected = true; }
            Check(nullOutboxEntryRejected, "agent outbox fails closed on null or malformed persisted entries");

            var oversizedStatePath = Path.Combine(keyStore.RootPath, "oversized-state.bin");
            var oversizedStateBytes = new byte[4 * 1024 * 1024 + 1];
            try { keyStore.WriteSecureFile(oversizedStatePath, oversizedStateBytes); }
            finally { CryptographicOperations.ZeroMemory(oversizedStateBytes); }
            var oversizedStateRejected = false;
            try { _ = keyStore.ReadSecureFile(oversizedStatePath); }
            catch (InvalidDataException) { oversizedStateRejected = true; }
            Check(oversizedStateRejected,
                "agent secure state store rejects files larger than the bounded journal/state limit");

            var stateStore = new AgentStateStore(keyStore);
            var expectedState = new AgentState(
                "https://control.example.test/", nodeId, "agent-test-01",
                OperatingSystem.IsWindows() ? "windows" : "linux", "x64", "1.0.0");
            stateStore.Save(expectedState);
            var loadedState = stateStore.Load();
            Check(loadedState.NodeId == expectedState.NodeId &&
                loadedState.ServerUrl == expectedState.ServerUrl &&
                loadedState.NodeName == expectedState.NodeName,
                "agent control-plane state survives a secure write/read round trip");

            using var emptyArguments = JsonDocument.Parse("{}");
            var executor = new SocksDeck.Agent.Runtime.AgentCommandExecutor(
                new SocksDeck.Agent.Inventory.AgentTelemetryCollector(), stateStore);
            var versionCommandId = Guid.NewGuid();
            const string versionOperation = "agent.version.get";
            var versionCanonical = $"SocksDeck-Command-v1\n{versionCommandId:D}\n{nodeId:D}\n1\n{versionOperation}\n{{}}\n";
            var versionPayloadHash = AgentRequestSigner.EncodeBase64Url(SHA256.HashData(Encoding.UTF8.GetBytes(versionCanonical)));
            var versionCommand = new SocksDeck.Agent.Runtime.AgentCommandEnvelope(
                versionCommandId, 1, versionOperation, emptyArguments.RootElement.Clone(),
                versionPayloadHash, DateTimeOffset.UtcNow.AddMinutes(1));
            var versionResultBytes = executor.ExecuteAsync(versionCommand, CancellationToken.None).GetAwaiter().GetResult();
            using var versionResult = JsonDocument.Parse(versionResultBytes);
            Check(versionResult.RootElement.GetProperty("status").GetString() == "succeeded" &&
                versionResult.RootElement.GetProperty("result").GetProperty("agentVersion").GetString() == expectedState.AgentVersion,
                "agent version command executes locally without shell or caller-supplied arguments");
            CryptographicOperations.ZeroMemory(versionResultBytes);

            var tamperedCommandRejected = false;
            try
            {
                _ = executor.ExecuteAsync(versionCommand with { Operation = "host.health.get" }, CancellationToken.None)
                    .GetAwaiter().GetResult();
            }
            catch (InvalidDataException) { tamperedCommandRejected = true; }
            Check(tamperedCommandRejected,
                "agent rejects a command whose operation no longer matches the server-issued canonical payload hash");

            var tamperedSequenceRejected = false;
            try
            {
                _ = executor.ExecuteAsync(versionCommand with { SequenceNumber = 2 }, CancellationToken.None)
                    .GetAwaiter().GetResult();
            }
            catch (InvalidDataException) { tamperedSequenceRejected = true; }
            Check(tamperedSequenceRejected,
                "agent rejects a command whose sequence no longer matches the server-issued canonical payload hash");

            var unknownCommandId = Guid.NewGuid();
            var unknownCanonical = $"SocksDeck-Command-v1\n{unknownCommandId:D}\n{nodeId:D}\n1\nhost.shell.exec\n{{}}\n";
            var unknownHash = AgentRequestSigner.EncodeBase64Url(SHA256.HashData(Encoding.UTF8.GetBytes(unknownCanonical)));
            var unknownCommand = versionCommand with
            {
                CommandId = unknownCommandId,
                Operation = "host.shell.exec",
                PayloadSha256 = unknownHash
            };
            var unknownResultBytes = executor.ExecuteAsync(unknownCommand, CancellationToken.None).GetAwaiter().GetResult();
            using var unknownResult = JsonDocument.Parse(unknownResultBytes);
            Check(unknownResult.RootElement.GetProperty("status").GetString() == "rejected",
                "unknown remote operations are rejected by the local agent");
            CryptographicOperations.ZeroMemory(unknownResultBytes);

            var pathTraversalRejected = false;
            try { keyStore.WriteSecureFile(outsidePath, [1, 2, 3]); }
            catch (ArgumentException) { pathTraversalRejected = true; }
            Check(pathTraversalRejected, "secure state store rejects writes outside its data directory");

            if (OperatingSystem.IsLinux())
            {
                var sharedPermissions = UnixFileMode.GroupRead | UnixFileMode.GroupWrite |
                    UnixFileMode.GroupExecute | UnixFileMode.OtherRead |
                    UnixFileMode.OtherWrite | UnixFileMode.OtherExecute;
                Check((File.GetUnixFileMode(root) & sharedPermissions) == 0,
                    "Linux agent data directory is mode 0700");
                Check((File.GetUnixFileMode(keyStore.PrivateKeyPath) & sharedPermissions) == 0 &&
                    (File.GetUnixFileMode(keyStore.PrivateKeyPath) & (UnixFileMode.UserRead | UnixFileMode.UserWrite)) ==
                    (UnixFileMode.UserRead | UnixFileMode.UserWrite),
                    "Linux agent private key is mode 0600");
                Check((File.GetUnixFileMode(keyStore.StatePath) & sharedPermissions) == 0,
                    "Linux agent state file is owner-only");

                File.WriteAllText(outsidePath, "outside");
                var linkPath = Path.Combine(root, "linked-state.json");
                File.CreateSymbolicLink(linkPath, outsidePath);
                var symlinkRejected = false;
                try { _ = keyStore.ReadSecureFile(linkPath); }
                catch (IOException) { symlinkRejected = true; }
                Check(symlinkRejected, "agent state store refuses symbolic-link files");
            }

            var invalidUrlRejected = false;
            try
            {
                stateStore.Save(expectedState with { ServerUrl = "http://control.example.test/" });
            }
            catch (ArgumentException)
            {
                invalidUrlRejected = true;
            }
            Check(invalidUrlRejected, "agent state refuses non-HTTPS control-plane URLs");
            if (OperatingSystem.IsWindows())
            {
                var serviceInventory = SocksDeck.Agent.Inventory.WindowsServiceInventory.ListRunningServices();
                Check(serviceInventory.Status is "available" or "partial" or "unavailable" &&
                    serviceInventory.Services.Count <= 40,
                    "Windows SCM inventory is bounded and read-only");
            }

            Console.WriteLine("SocksDeck Agent runtime security tests passed.");
        }
        finally
        {
            if (Directory.Exists(root))
                Directory.Delete(root, recursive: true);
            if (File.Exists(outsidePath))
                File.Delete(outsidePath);
        }
    }

    private static byte[] DecodeBase64Url(string value)
    {
        var base64 = value.Replace('-', '+').Replace('_', '/');
        base64 += new string('=', (4 - base64.Length % 4) % 4);
        return Convert.FromBase64String(base64);
    }

    private static void Check(bool condition, string description)
    {
        if (!condition)
            throw new InvalidOperationException("Agent runtime test failed: " + description + ".");
    }
}
