using GhostRunner.BrowserOrchestrator.Services;
using Microsoft.Azure.Functions.Worker;
using Microsoft.Extensions.Logging;

namespace GhostRunner.BrowserOrchestrator.Activities;

public sealed class SelectRegionActivity
{
    private readonly IRegionSelector _regionSelector;
    private readonly ILogger<SelectRegionActivity> _logger;

    public SelectRegionActivity(
        IRegionSelector regionSelector,
        ILogger<SelectRegionActivity> logger)
    {
        _regionSelector = regionSelector;
        _logger = logger;
    }

    [Function(nameof(SelectRegionActivity))]
    public string Run([ActivityTrigger] object? input)
    {
        var region = _regionSelector.SelectRegion();
        _logger.LogInformation("Region selected: {Region}", region);
        return region;
    }
}
