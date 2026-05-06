using System.Text.Json;
using System.Text.Json.Serialization;
using GhostRunner.BrowserOrchestrator.Models;
using GhostRunner.BrowserOrchestrator.Services;
using Microsoft.Azure.Functions.Worker;
using Microsoft.Extensions.Logging;

namespace GhostRunner.BrowserOrchestrator.Activities;

public sealed class RunBrowserJobActivity
{
    private readonly IVmScaleSetService _vmService;
    private readonly ILogger<RunBrowserJobActivity> _logger;

    public RunBrowserJobActivity(
        IVmScaleSetService vmService,
        ILogger<RunBrowserJobActivity> logger)
    {
        _vmService = vmService;
        _logger = logger;
    }

    [Function(nameof(RunBrowserJobActivity))]
    public async Task<RunCommandResult> Run(
        [ActivityTrigger] RunBrowserJobInput input)
    {
        _logger.LogInformation(
            "Executing browser job on VM {InstanceId} in {Region} (correlationId={CorrelationId})",
            input.VmInfo.InstanceId, input.VmInfo.Region, input.CorrelationId);

        // Base64-encode payload to eliminate shell injection risks
        var base64Payload = Convert.ToBase64String(
            System.Text.Encoding.UTF8.GetBytes(input.JobPayload));
        var script = $"echo '{base64Payload}' | base64 -d | /opt/worker/run-job.sh";

        var result = await _vmService.RunCommandAsync(input.VmInfo, script);

        if (result.ExitCode != 0)
        {
            _logger.LogWarning(
                "RunCommand on VM {InstanceId} returned exit code {ExitCode}. Stderr: {Stderr}",
                input.VmInfo.InstanceId, result.ExitCode, result.Stderr);
        }
        else
        {
            _logger.LogInformation(
                "RunCommand on VM {InstanceId} completed successfully",
                input.VmInfo.InstanceId);
        }

        return result;
    }

}

public sealed class RunBrowserJobInput
{
    [JsonPropertyName("vmInfo")]
    public VmInstanceInfo VmInfo { get; set; } = new();

    [JsonPropertyName("jobPayload")]
    public string JobPayload { get; set; } = string.Empty;

    [JsonPropertyName("correlationId")]
    public string? CorrelationId { get; set; }
}
