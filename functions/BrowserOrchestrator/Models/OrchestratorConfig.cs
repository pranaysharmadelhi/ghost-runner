namespace GhostRunner.BrowserOrchestrator.Models;

public sealed class OrchestratorConfig
{
    public const string SectionName = "Orchestrator";

    public string SubscriptionId { get; set; } = string.Empty;

    public string ResourceGroupPattern { get; set; } = "rg-ghostrunner-{region}";

    public string VmssNamePattern { get; set; } = "vmss-ghostrunner-{region}";

    public string AcrName { get; set; } = "ghostrunneracr";

    public List<string> Regions { get; set; } = ["eastus"];

    public int MaxVmWaitSeconds { get; set; } = 300;

    public int RunCommandTimeoutSeconds { get; set; } = 600;

    public string GetResourceGroupName(string region) =>
        ResourceGroupPattern.Replace("{region}", region, StringComparison.OrdinalIgnoreCase);

    public string GetVmssName(string region) =>
        VmssNamePattern.Replace("{region}", region, StringComparison.OrdinalIgnoreCase);
}
