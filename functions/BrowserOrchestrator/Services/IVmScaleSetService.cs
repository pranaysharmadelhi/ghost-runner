using GhostRunner.BrowserOrchestrator.Models;

namespace GhostRunner.BrowserOrchestrator.Services;

public interface IVmScaleSetService
{
    Task<VmInstanceInfo> CreateInstanceAsync(
        string region,
        Dictionary<string, string> tags,
        CancellationToken cancellationToken = default);

    Task<string> GetInstanceStateAsync(
        VmInstanceInfo vmInfo,
        CancellationToken cancellationToken = default);

    Task<RunCommandResult> RunCommandAsync(
        VmInstanceInfo vmInfo,
        string script,
        CancellationToken cancellationToken = default);

    Task DeleteInstanceAsync(
        VmInstanceInfo vmInfo,
        CancellationToken cancellationToken = default);
}
