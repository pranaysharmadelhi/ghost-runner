using System.Text.Json;
using System.Text.Json.Serialization;

namespace GhostRunner.BrowserOrchestrator.Models;

/// <summary>
/// Generic browser job request. The orchestrator is payload-agnostic —
/// it passes <see cref="Payload"/> as-is to the Docker worker via STDIN.
/// </summary>
public sealed class BrowserJobRequest
{
    /// <summary>
    /// Maximum payload size in characters. Azure RunCommand has a ~256KB script limit,
    /// and the payload is base64-encoded (33% expansion), so cap at 64KB raw.
    /// </summary>
    private const int MaxPayloadLength = 65_536;

    /// <summary>
    /// Arbitrary JSON payload forwarded verbatim to the worker container.
    /// The orchestrator never inspects its contents.
    /// </summary>
    [JsonPropertyName("payload")]
    public JsonElement Payload { get; set; }

    /// <summary>
    /// Maximum wall-clock seconds for the entire job (VM create → result).
    /// </summary>
    [JsonPropertyName("timeout")]
    public int Timeout { get; set; } = 300;

    /// <summary>
    /// Optional caller-supplied correlation ID for distributed tracing.
    /// Generated automatically if not provided.
    /// </summary>
    [JsonPropertyName("correlationId")]
    public string? CorrelationId { get; set; }

    public void Validate()
    {
        if (Payload.ValueKind is JsonValueKind.Undefined or JsonValueKind.Null)
        {
            throw new ArgumentException("payload is required and must be a valid JSON value.", nameof(Payload));
        }

        var payloadText = Payload.GetRawText();
        if (payloadText.Length > MaxPayloadLength)
        {
            throw new ArgumentException(
                $"payload must not exceed {MaxPayloadLength} characters ({payloadText.Length} provided).",
                nameof(Payload));
        }

        if (Timeout is < 1 or > 1800)
        {
            throw new ArgumentException("timeout must be between 1 and 1800 seconds.", nameof(Timeout));
        }
    }

    /// <summary>
    /// Serializes <see cref="Payload"/> to a JSON string for piping into the worker.
    /// </summary>
    public string GetPayloadJson() => Payload.GetRawText();
}
