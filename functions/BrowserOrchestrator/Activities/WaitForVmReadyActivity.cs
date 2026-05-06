using GhostRunner.BrowserOrchestrator.Models;
using GhostRunner.BrowserOrchestrator.Services;
using Microsoft.Azure.Functions.Worker;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;

namespace GhostRunner.BrowserOrchestrator.Activities;

public sealed class WaitForVmReadyActivity
{
    private readonly IVmScaleSetService _vmService;
    private readonly OrchestratorConfig _config;
    private readonly ILogger<WaitForVmReadyActivity> _logger;

    public WaitForVmReadyActivity(
        IVmScaleSetService vmService,
        IOptions<OrchestratorConfig> config,
        ILogger<WaitForVmReadyActivity> logger)
    {
        _vmService = vmService;
        _config = config.Value;
        _logger = logger;
    }

    [Function(nameof(WaitForVmReadyActivity))]
    public async Task<bool> Run(
        [ActivityTrigger] VmInstanceInfo vmInfo)
    {
        _logger.LogInformation(
            "Waiting for VM {InstanceId} to be ready in {Region}",
            vmInfo.InstanceId, vmInfo.Region);

        var timeout = TimeSpan.FromSeconds(_config.MaxVmWaitSeconds);
        var deadline = DateTimeOffset.UtcNow.Add(timeout);
        var pollInterval = TimeSpan.FromSeconds(10);

        while (DateTimeOffset.UtcNow < deadline)
        {
            var state = await _vmService.GetInstanceStateAsync(vmInfo);

            if (string.Equals(state, "Succeeded", StringComparison.OrdinalIgnoreCase))
            {
                _logger.LogInformation(
                    "VM {InstanceId} is ready (state={State})",
                    vmInfo.InstanceId, state);
                return true;
            }

            if (string.Equals(state, "Failed", StringComparison.OrdinalIgnoreCase))
            {
                _logger.LogError(
                    "VM {InstanceId} provisioning failed (state={State})",
                    vmInfo.InstanceId, state);
                throw new InvalidOperationException(
                    $"VM instance {vmInfo.InstanceId} provisioning failed.");
            }

            _logger.LogDebug(
                "VM {InstanceId} not ready yet (state={State}), polling again in {PollSeconds}s",
                vmInfo.InstanceId, state, pollInterval.TotalSeconds);

            await Task.Delay(pollInterval);
        }

        throw new TimeoutException(
            $"VM instance {vmInfo.InstanceId} did not become ready within {timeout.TotalSeconds}s.");
    }
}
