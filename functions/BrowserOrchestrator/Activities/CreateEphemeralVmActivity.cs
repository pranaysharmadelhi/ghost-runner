using System.Text.Json.Serialization;
using GhostRunner.BrowserOrchestrator.Models;
using GhostRunner.BrowserOrchestrator.Services;
using Microsoft.Azure.Functions.Worker;
using Microsoft.Extensions.Logging;

namespace GhostRunner.BrowserOrchestrator.Activities;

public sealed class CreateEphemeralVmActivity
{
    private readonly IVmScaleSetService _vmService;
    private readonly ILogger<CreateEphemeralVmActivity> _logger;

    public CreateEphemeralVmActivity(
        IVmScaleSetService vmService,
        ILogger<CreateEphemeralVmActivity> logger)
    {
        _vmService = vmService;
        _logger = logger;
    }

    [Function(nameof(CreateEphemeralVmActivity))]
    public async Task<VmInstanceInfo> Run(
        [ActivityTrigger] CreateVmRequest request)
    {
        _logger.LogInformation(
            "Creating ephemeral VM in region {Region} for job {JobId} (correlationId={CorrelationId})",
            request.Region, request.JobId, request.CorrelationId);

        var tags = new Dictionary<string, string>
        {
            ["jobId"] = request.JobId,
            ["correlationId"] = request.CorrelationId ?? string.Empty,
            ["createdAt"] = DateTimeOffset.UtcNow.ToString("O")
        };

        var vmInfo = await _vmService.CreateInstanceAsync(request.Region, tags);

        _logger.LogInformation(
            "VM instance {InstanceId} created successfully in {Region} (correlationId={CorrelationId})",
            vmInfo.InstanceId, vmInfo.Region, request.CorrelationId);

        return vmInfo;
    }
}

public sealed class CreateVmRequest
{
    [JsonPropertyName("region")]
    public string Region { get; set; } = string.Empty;

    [JsonPropertyName("jobId")]
    public string JobId { get; set; } = string.Empty;

    [JsonPropertyName("correlationId")]
    public string? CorrelationId { get; set; }
}
