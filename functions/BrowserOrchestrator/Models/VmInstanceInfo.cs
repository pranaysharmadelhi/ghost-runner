using System.Text.Json.Serialization;

namespace GhostRunner.BrowserOrchestrator.Models;

public sealed class VmInstanceInfo
{
    [JsonPropertyName("instanceId")]
    public string InstanceId { get; set; } = string.Empty;

    [JsonPropertyName("vmName")]
    public string VmName { get; set; } = string.Empty;

    [JsonPropertyName("region")]
    public string Region { get; set; } = string.Empty;

    [JsonPropertyName("resourceId")]
    public string ResourceId { get; set; } = string.Empty;

    [JsonPropertyName("privateIp")]
    public string? PrivateIp { get; set; }

    [JsonPropertyName("resourceGroupName")]
    public string ResourceGroupName { get; set; } = string.Empty;

    [JsonPropertyName("vmssName")]
    public string VmssName { get; set; } = string.Empty;
}
