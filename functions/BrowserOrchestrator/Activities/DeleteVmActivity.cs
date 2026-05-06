using GhostRunner.BrowserOrchestrator.Models;
using GhostRunner.BrowserOrchestrator.Services;
using Microsoft.Azure.Functions.Worker;
using Microsoft.Extensions.Logging;

namespace GhostRunner.BrowserOrchestrator.Activities;

public sealed class DeleteVmActivity
{
    private readonly IVmScaleSetService _vmService;
    private readonly ILogger<DeleteVmActivity> _logger;

    public DeleteVmActivity(
        IVmScaleSetService vmService,
        ILogger<DeleteVmActivity> logger)
    {
        _vmService = vmService;
        _logger = logger;
    }

    [Function(nameof(DeleteVmActivity))]
    public async Task Run(
        [ActivityTrigger] VmInstanceInfo vmInfo)
    {
        try
        {
            _logger.LogInformation(
                "Deleting VM instance {InstanceId} from VMSS {VmssName} in {Region}",
                vmInfo.InstanceId, vmInfo.VmssName, vmInfo.Region);

            await _vmService.DeleteInstanceAsync(vmInfo);

            _logger.LogInformation(
                "Successfully deleted VM instance {InstanceId}",
                vmInfo.InstanceId);
        }
        catch (Exception ex)
        {
            // Fire-and-forget: log but don't throw to avoid failing the orchestration
            _logger.LogError(ex,
                "Failed to delete VM instance {InstanceId} from VMSS {VmssName}. Manual cleanup may be needed",
                vmInfo.InstanceId, vmInfo.VmssName);
        }
    }
}
