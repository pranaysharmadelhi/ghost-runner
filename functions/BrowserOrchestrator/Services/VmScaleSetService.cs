using Azure.ResourceManager;
using Azure.ResourceManager.Compute;
using Azure.ResourceManager.Compute.Models;
using GhostRunner.BrowserOrchestrator.Models;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;

namespace GhostRunner.BrowserOrchestrator.Services;

public sealed class VmScaleSetService : IVmScaleSetService
{
    private readonly ArmClient _armClient;
    private readonly OrchestratorConfig _config;
    private readonly ILogger<VmScaleSetService> _logger;

    public VmScaleSetService(
        ArmClient armClient,
        IOptions<OrchestratorConfig> config,
        ILogger<VmScaleSetService> logger)
    {
        _armClient = armClient;
        _config = config.Value;
        _logger = logger;
    }

    public async Task<VmInstanceInfo> CreateInstanceAsync(
        string region,
        Dictionary<string, string> tags,
        CancellationToken cancellationToken = default)
    {
        var resourceGroupName = _config.GetResourceGroupName(region);
        var vmssName = _config.GetVmssName(region);

        _logger.LogInformation(
            "Creating VMSS instance in {Region} (RG={ResourceGroup}, VMSS={VmssName})",
            region, resourceGroupName, vmssName);

        var vmss = await GetVmScaleSetAsync(resourceGroupName, vmssName, cancellationToken);
        var vmssVms = vmss.GetVirtualMachineScaleSetVms();

        // Scale up by updating capacity
        var currentCapacity = vmss.Data.Sku.Capacity ?? 0;
        var newCapacity = currentCapacity + 1;

        var patchData = new VirtualMachineScaleSetPatch
        {
            Sku = new ComputeSku
            {
                Name = vmss.Data.Sku.Name,
                Tier = vmss.Data.Sku.Tier,
                Capacity = newCapacity
            }
        };

        var updateOperation = await vmss.UpdateAsync(
            Azure.WaitUntil.Completed,
            patchData,
            cancellationToken);

        var updatedVmss = updateOperation.Value;

        // Find the newest instance
        VirtualMachineScaleSetVmResource? newestVm = null;
        await foreach (var vm in vmssVms.GetAllAsync(cancellationToken: cancellationToken))
        {
            if (newestVm is null ||
                string.Compare(vm.Data.InstanceId, newestVm.Data.InstanceId, StringComparison.Ordinal) > 0)
            {
                newestVm = vm;
            }
        }

        if (newestVm is null)
        {
            throw new InvalidOperationException(
                $"Failed to find new VM instance after scaling VMSS '{vmssName}' in region '{region}'.");
        }

        // Apply tags to the instance
        if (tags.Count > 0)
        {
            await newestVm.SetTagsAsync(tags, cancellationToken);
        }

        var vmInfo = new VmInstanceInfo
        {
            InstanceId = newestVm.Data.InstanceId,
            VmName = newestVm.Data.Name,
            Region = region,
            ResourceId = newestVm.Id.ToString(),
            ResourceGroupName = resourceGroupName,
            VmssName = vmssName
        };

        _logger.LogInformation(
            "Created VMSS instance {InstanceId} ({VmName}) in {Region}",
            vmInfo.InstanceId, vmInfo.VmName, vmInfo.Region);

        return vmInfo;
    }

    public async Task<string> GetInstanceStateAsync(
        VmInstanceInfo vmInfo,
        CancellationToken cancellationToken = default)
    {
        var vmss = await GetVmScaleSetAsync(
            vmInfo.ResourceGroupName, vmInfo.VmssName, cancellationToken);

        var vmInstance = await vmss
            .GetVirtualMachineScaleSetVms()
            .GetAsync(vmInfo.InstanceId, cancellationToken: cancellationToken);

        var provisioningState = vmInstance.Value.Data.ProvisioningState ?? "Unknown";

        _logger.LogDebug(
            "VM instance {InstanceId} provisioning state: {State}",
            vmInfo.InstanceId, provisioningState);

        return provisioningState;
    }

    public async Task<RunCommandResult> RunCommandAsync(
        VmInstanceInfo vmInfo,
        string script,
        CancellationToken cancellationToken = default)
    {
        _logger.LogInformation(
            "Executing RunCommand on VM {InstanceId} in {Region}",
            vmInfo.InstanceId, vmInfo.Region);

        var vmss = await GetVmScaleSetAsync(
            vmInfo.ResourceGroupName, vmInfo.VmssName, cancellationToken);

        var vmInstance = await vmss
            .GetVirtualMachineScaleSetVms()
            .GetAsync(vmInfo.InstanceId, cancellationToken: cancellationToken);

        var runCommandInput = new RunCommandInput("RunShellScript")
        {
            Script = { script }
        };

        var operation = await vmInstance.Value.RunCommandAsync(
            Azure.WaitUntil.Completed,
            runCommandInput,
            cancellationToken);

        var response = operation.Value;
        var stdout = string.Empty;
        var stderr = string.Empty;
        var exitCode = -1;

        if (response.Value is { Count: > 0 })
        {
            foreach (var output in response.Value)
            {
                if (output.Code != null && output.Code.Contains("StdOut", StringComparison.OrdinalIgnoreCase))
                {
                    stdout = output.Message ?? string.Empty;
                    // If the code ends with "succeeded", the command succeeded
                    if (output.Code.EndsWith("succeeded", StringComparison.OrdinalIgnoreCase))
                    {
                        exitCode = 0;
                    }
                }
                else if (output.Code != null && output.Code.Contains("StdErr", StringComparison.OrdinalIgnoreCase))
                {
                    stderr = output.Message ?? string.Empty;
                }
            }
        }

        // If we couldn't determine exit code from response codes, fall back to
        // checking if stdout contains valid JSON with a success indicator
        if (exitCode == -1)
        {
            var trimmedStdout = stdout.TrimStart();
            if (!string.IsNullOrWhiteSpace(trimmedStdout) && trimmedStdout.StartsWith('{'))
            {
                // Check for explicit failure markers in the JSON output
                exitCode = trimmedStdout.Contains("\"success\":false", StringComparison.OrdinalIgnoreCase)
                    || trimmedStdout.Contains("\"success\": false", StringComparison.OrdinalIgnoreCase)
                    ? 1
                    : 0;
            }
            else
            {
                exitCode = 1;
            }
        }

        _logger.LogInformation(
            "RunCommand completed on VM {InstanceId} with exit code {ExitCode} (stdout={StdoutLen}b, stderr={StderrLen}b)",
            vmInfo.InstanceId, exitCode, stdout.Length, stderr.Length);

        return new RunCommandResult
        {
            ExitCode = exitCode,
            Stdout = stdout,
            Stderr = stderr
        };
    }

    public async Task DeleteInstanceAsync(
        VmInstanceInfo vmInfo,
        CancellationToken cancellationToken = default)
    {
        _logger.LogInformation(
            "Deleting VM instance {InstanceId} from VMSS {VmssName} in {Region}",
            vmInfo.InstanceId, vmInfo.VmssName, vmInfo.Region);

        var vmss = await GetVmScaleSetAsync(
            vmInfo.ResourceGroupName, vmInfo.VmssName, cancellationToken);

        var vmInstance = await vmss
            .GetVirtualMachineScaleSetVms()
            .GetAsync(vmInfo.InstanceId, cancellationToken: cancellationToken);

        await vmInstance.Value.DeleteAsync(
            Azure.WaitUntil.Completed,
            cancellationToken: cancellationToken);

        _logger.LogInformation(
            "Deleted VM instance {InstanceId} from VMSS {VmssName}",
            vmInfo.InstanceId, vmInfo.VmssName);
    }

    private async Task<VirtualMachineScaleSetResource> GetVmScaleSetAsync(
        string resourceGroupName,
        string vmssName,
        CancellationToken cancellationToken)
    {
        var subscriptionId = _config.SubscriptionId;
        var resourceId = VirtualMachineScaleSetResource.CreateResourceIdentifier(
            subscriptionId, resourceGroupName, vmssName);

        var vmss = _armClient.GetVirtualMachineScaleSetResource(resourceId);
        var response = await vmss.GetAsync(cancellationToken: cancellationToken);
        return response.Value;
    }
}
