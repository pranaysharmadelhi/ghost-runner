using System.Text.Json.Serialization;

namespace GhostRunner.BrowserOrchestrator.Models;

public sealed class RunCommandResult
{
    [JsonPropertyName("exitCode")]
    public int ExitCode { get; set; }

    [JsonPropertyName("stdout")]
    public string Stdout { get; set; } = string.Empty;

    [JsonPropertyName("stderr")]
    public string Stderr { get; set; } = string.Empty;
}
