// SPDX-License-Identifier: Apache-2.0
using System.Text.Json;
using System.Text.RegularExpressions;

internal sealed partial class Workflow
{
    private sealed record Section(string Name, string[] Columns, string[] Rows);
    private sealed record SearchProof(int Documents, int Policies, Dictionary<string, string> ByEvidence, List<string> Output);
    internal sealed record Citation(string Id, string Hash);

    [GeneratedRegex(@"(?m)^## (?<name>[a-z]+)\s*$")]
    private static partial Regex SectionHeading();

    [GeneratedRegex(@"Evidence: (?<id>ev-[a-z0-9]+)\s+Logical result hash: (?<hash>sha256:[a-f0-9]{64})")]
    private static partial Regex EvidenceLocator();

    internal static Dictionary<string, Citation> ReadCitations(string text)
    {
        var headings = SectionHeading().Matches(text);
        var citations = new Dictionary<string, Citation>(StringComparer.Ordinal);
        for (var index = 0; index < headings.Count; index++)
        {
            var heading = headings[index];
            var end = index + 1 < headings.Count ? headings[index + 1].Index : text.Length;
            var matches = EvidenceLocator().Matches(text[heading.Index..end]);
            Check(matches.Count == 1, $"Expected exactly one sealed citation for {heading.Groups["name"].Value}.");
            citations.Add(heading.Groups["name"].Value,
                new Citation(matches[0].Groups["id"].Value, matches[0].Groups["hash"].Value));
        }
        return citations;
    }

    private async Task<SearchProof> VerifySearchAsync(bool semantic, string handling, string dispatch, string retired)
    {
        var evidence = new Dictionary<string, string>(StringComparer.Ordinal);
        var output = new List<string>();
        var documents = 0;
        foreach (var date in new[] { September, October })
        {
            var second = date == October;
            var stations = new Section("stations", ["order_id", "station_name", "units"],
                second ? ["101:Juniper kiln:12", "102:Alder press:7"] : ["101:Juniper kiln:12"]);
            var orders = new Section("orders", ["order_id", "units"], second ? ["101:12", "102:7"] : ["101:12"]);
            var results = await VerifyDocumentAsync(Production, date, "kiln press production work orders", semantic, retired,
                evidence, stations, orders);
            output.Add($"postgres {IsoDate(date)} {string.Join(' ', results)}");
            documents++;
        }
        foreach (var date in new[] { September, October })
        {
            var stock = new Section("stock", ["revision", "units"], date == October ? ["1:30", "2:18"] : ["1:30"]);
            var results = await VerifyDocumentAsync(Stock, date, "ceramic stock arrivals inventory", semantic, retired, evidence, stock);
            output.Add($"dynamodb {IsoDate(date)} {results.Single()}");
            documents++;
        }
        if (semantic)
        {
            await VerifyPolicyAsync(handling, retired, "Where should broken pottery be isolated?", "handling.md", "violet bin");
            await VerifyPolicyAsync(dispatch, retired, "What do workers do before a shipment is collected?", "dispatch.md",
                "amber dispatch board");
        }
        return new SearchProof(documents, semantic ? 2 : 0, evidence, output);
    }

    private async Task<List<string>> VerifyDocumentAsync(string name, DateOnly date, string query, bool semantic,
        string retired, Dictionary<string, string> evidence, params Section[] expected)
    {
        var path = SlicePath(name, date);
        var hits = await SearchAsync($"Recorded {query} as of {IsoDate(date)}", semantic);
        Check(!hits.EnumerateArray().Any(hit => Text(hit, "source_path") == retired), "Search returned a retired policy.");
        var matching = hits.EnumerateArray().Where(hit => Text(hit, "source_path") == path)
            .OrderBy(hit => hit.GetProperty("metadata").GetProperty("location").GetProperty("character_start").GetInt32())
            .ToArray();
        Check(matching.Length > 0, $"Search did not cite {path}.");
        var (sourceId, contentHash) = await ResolveSourceAsync(matching[0]);
        Check(matching.All(hit => Text(hit, "source_id") == sourceId && Text(hit, "source_content_hash") == contentHash),
            $"Search combined different source versions for {path}.");
        var document = string.Join('\n', matching.Select(hit => Text(hit, "text")));
        Check(document.Contains($"Slice: {IsoDate(date)}", StringComparison.Ordinal), $"Wrong date in {path}.");
        var citations = ReadCitations(document);
        Check(citations.Count == expected.Length, $"Unexpected number of sealed citations for {path}.");
        var results = new List<string>();
        foreach (var section in expected)
        {
            Check(citations.ContainsKey(section.Name), $"Missing {section.Name} citation in {path}.");
            var citation = citations[section.Name];
            Check(evidence.TryAdd(citation.Id, citation.Hash), $"Reused evidence ID in {path}.");
            var route = $"/v1/evidence/{Uri.EscapeDataString(citation.Id)}";
            var manifest = await RestAsync(HttpMethod.Get, route);
            var completeness = manifest.GetProperty("completeness");
            Check(Text(manifest, "evidence_id") == citation.Id && Text(manifest, "tenant") == "slices"
                && Text(manifest, "logical_result_hash") == citation.Hash
                && !completeness.GetProperty("truncated").GetBoolean()
                && completeness.GetProperty("rows_covered").GetInt32() == section.Rows.Length,
                $"Unmatched or incomplete sealed evidence in {path}.");
            var rows = await RestAsync(HttpMethod.Get, $"{route}/rows?from=0&limit=20");
            Check(Text(rows, "evidence_id") == citation.Id && rows.GetProperty("from").GetInt32() == 0
                && !rows.GetProperty("has_more").GetBoolean()
                && rows.GetProperty("total").GetInt32() == section.Rows.Length, $"Incomplete sealed rows for {path}.");
            var values = rows.GetProperty("rows").EnumerateArray()
                .Select(row => string.Join(':', section.Columns.Select(column => Text(row, column))))
                .ToArray();
            Check(values.SequenceEqual(section.Rows), $"Unexpected sealed rows for {path}, section {section.Name}.");
            results.Add($"{section.Name}={string.Join(',', values)}");
        }
        return results;
    }

    private async Task VerifyPolicyAsync(string path, string retired, string query, string fixture, string phrase)
    {
        var hits = await SearchAsync(query, true);
        Check(!hits.EnumerateArray().Any(hit => Text(hit, "source_path") == retired), "Search returned a retired policy.");
        var cited = hits.EnumerateArray().FirstOrDefault(hit => Text(hit, "source_path") == path
            && Text(hit, "text").Contains(phrase, StringComparison.Ordinal));
        Check(cited.ValueKind != JsonValueKind.Undefined, $"Search did not cite the updated policy {fixture}.");
        var (_, hash) = await ResolveSourceAsync(cited);
        Check(hash == Hash(await File.ReadAllBytesAsync(Path.Combine(fixtures, "folder", "updated", fixture))),
            $"The cited policy source hash does not match {fixture}.");
    }

    private async Task<(string Id, string Hash)> ResolveSourceAsync(JsonElement hit)
    {
        var sourceId = Text(hit, "source_id");
        var path = Text(hit, "source_path");
        var hash = Text(hit, "source_content_hash");
        var source = await OkAsync(server.GetSourceAsync(PathParameter("source_id", sourceId)), "Resolve cited source");
        Check(Text(source, "source_id") == sourceId && Text(source, "filename") == path
            && Text(source, "content_hash") == hash, $"Citation or source hash mismatch for {path}.");
        return (sourceId, hash);
    }
}
