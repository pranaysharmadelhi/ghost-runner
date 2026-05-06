using GhostRunner.BrowserOrchestrator.Models;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;

namespace GhostRunner.BrowserOrchestrator.Services;

public sealed class RegionSelector : IRegionSelector
{
    private readonly OrchestratorConfig _config;
    private readonly ILogger<RegionSelector> _logger;

    public RegionSelector(
        IOptions<OrchestratorConfig> config,
        ILogger<RegionSelector> logger)
    {
        _config = config.Value;
        _logger = logger;
    }

    public string SelectRegion()
    {
        var regions = _config.Regions;

        if (regions is not { Count: > 0 })
        {
            throw new InvalidOperationException("No regions configured.");
        }

        var selected = regions[Random.Shared.Next(regions.Count)];

        _logger.LogInformation(
            "Selected region {Region} from {RegionCount} available regions",
            selected, regions.Count);

        return selected;
    }
}
