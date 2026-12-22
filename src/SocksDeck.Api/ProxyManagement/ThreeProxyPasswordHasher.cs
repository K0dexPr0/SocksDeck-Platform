using System.Diagnostics;
using System.Security.Cryptography;
using System.Text.RegularExpressions;

namespace SocksDeck.Api.ProxyManagement;

public sealed class ThreeProxyPasswordHasher(IConfiguration configuration)
{
    private static readonly Regex HashPattern = new(
        "^CR:\\$3\\$[A-Za-z0-9]{1,64}\\$[./0-9A-Za-z]{22}$",
        RegexOptions.CultureInvariant | RegexOptions.Compiled);
    private static readonly TimeSpan HashTimeout = TimeSpan.FromSeconds(5);

    public async Task<string> HashAsync(
        string password, CancellationToken cancellationToken = default)
    {
        if (string.IsNullOrEmpty(password) || password.Length is < 12 or > 128 ||
            password.Any(char.IsControl))
            throw new ArgumentException("Proxy password must contain 12–128 non-control characters.", nameof(password));

        var executable = configuration["SocksDeck:Proxy:ThreeProxyCryptPath"] ??
            "/usr/bin/3proxy_crypt";
        var salt = Convert.ToHexString(RandomNumberGenerator.GetBytes(16)).ToLowerInvariant();

        using var process = new Process
        {
            StartInfo = new ProcessStartInfo
            {
                FileName = executable,
                UseShellExecute = false,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                CreateNoWindow = true
            }
        };
        process.StartInfo.ArgumentList.Add(salt);
        process.StartInfo.ArgumentList.Add(password);

        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        timeout.CancelAfter(HashTimeout);
        try
        {
            if (!process.Start())
                throw new InvalidOperationException("3proxy password hashing utility could not start.");

            var outputTask = process.StandardOutput.ReadToEndAsync(timeout.Token);
            var errorTask = process.StandardError.ReadToEndAsync(timeout.Token);
            await process.WaitForExitAsync(timeout.Token);
            var output = await outputTask;
            _ = await errorTask;

            var hash = output.Trim();
            if (process.ExitCode != 0 || !HashPattern.IsMatch(hash))
                throw new InvalidOperationException("3proxy password hashing utility returned an invalid result.");

            return hash;
        }
        catch (OperationCanceledException) when (!cancellationToken.IsCancellationRequested)
        {
            try { if (!process.HasExited) process.Kill(entireProcessTree: true); }
            catch (InvalidOperationException) { }
            throw new TimeoutException("3proxy password hashing exceeded its time limit.");
        }
        catch (System.ComponentModel.Win32Exception)
        {
            throw new InvalidOperationException("3proxy_crypt is not installed on this VPS.");
        }
    }
}
