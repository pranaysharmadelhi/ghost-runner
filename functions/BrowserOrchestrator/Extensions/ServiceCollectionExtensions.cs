using Azure.Identity;
using Azure.ResourceManager;
using GhostRunner.BrowserOrchestrator.Models;
using GhostRunner.BrowserOrchestrator.Services;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;

namespace GhostRunner.BrowserOrchestrator.Extensions;

public static class ServiceCollectionExtensions
{
    public static IServiceCollection AddOrchestratorServices(
        this IServiceCollection services,
        IConfiguration configuration)
    {
        // Bind configuration
        services.Configure<OrchestratorConfig>(
            configuration.GetSection(OrchestratorConfig.SectionName));

        // Register Azure ARM client with DefaultAzureCredential
        services.AddSingleton(_ =>
        {
            var credential = new DefaultAzureCredential();
            return new ArmClient(credential);
        });

        // Register services
        services.AddSingleton<IRegionSelector, RegionSelector>();
        services.AddSingleton<IVmScaleSetService, VmScaleSetService>();

        return services;
    }
}
