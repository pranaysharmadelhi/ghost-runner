using System.Text.Json.Serialization;

namespace GhostRunner.BrowserOrchestrator.Models;

public sealed class BrowserJobResult
{
    [JsonPropertyName("success")]
    public bool Success { get; set; }

    [JsonPropertyName("data")]
    public object? Data { get; set; }

    [JsonPropertyName("error")]
    public BrowserJobError? Error { get; set; }

    [JsonPropertyName("metadata")]
    public BrowserJobMetadata Metadata { get; set; } = new();

    public static BrowserJobResult Succeeded(object? data, BrowserJobMetadata metadata) =>
        new() { Success = true, Data = data, Metadata = metadata };

    public static BrowserJobResult Failed(string code, string message, bool retryable, BrowserJobMetadata metadata) =>
        new()
        {
            Success = false,
            Error = new BrowserJobError { Code = code, Message = message, Retryable = retryable },
            Metadata = metadata
        };
}

public sealed class BrowserJobError
{
    [JsonPropertyName("code")]
    public string Code { get; set; } = string.Empty;

    [JsonPropertyName("message")]
    public string Message { get; set; } = string.Empty;

    [JsonPropertyName("retryable")]
    public bool Retryable { get; set; }
}

public sealed class BrowserJobMetadata
{
    [JsonPropertyName("durationMs")]
    public long DurationMs { get; set; }

    [JsonPropertyName("region")]
    public string? Region { get; set; }

    [JsonPropertyName("vmInstanceId")]
    public string? VmInstanceId { get; set; }

    [JsonPropertyName("correlationId")]
    public string? CorrelationId { get; set; }
}
