// SPDX-License-Identifier: Apache-2.0
using System.Text.Json;
using System.Text.RegularExpressions;
using Ioka.Munarium.Client;

namespace Demo.Web.Services;

/// <summary>Reads only the public version endpoint; never sends application credentials.</summary>
public sealed class ServerVersionClient(HttpClient http, MunariumOptions options)
{
    public async Task<string?> GetAsync(CancellationToken ct)
    {
        try
        {
            await using var server = ServerApiClient.Rest(new MunariumClientOptions
            {
                Endpoint = options.BaseUrl,
                RequestTimeout = TimeSpan.FromSeconds(1),
            }, http);
            var response = await server.VersionInfoAsync(ct: ct);
            var version = response.Json().Deserialize<VersionResponse>(JsonSerializerOptions.Web);
            return version is { Name: "munarium-server", Version.Length: > 0 and <= 64 }
                && Regex.IsMatch(version.Version, @"\A[0-9]+\.[0-9]+\.[0-9]+(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?\z")
                ? version.Version : null;
        }
        catch (Exception ex) when (ex is MunariumException or OperationCanceledException or JsonException)
        {
            return null;
        }
    }

    private sealed record VersionResponse(string? Name, string? Version);
}
