using System.Net;
using System.Text.Json;
using Microsoft.Azure.Functions.Worker;
using Microsoft.Azure.Functions.Worker.Http;
using Microsoft.DurableTask.Client;
using Microsoft.Extensions.Logging;

namespace GhostRunner.BrowserOrchestrator.Functions;

public sealed class StatusQueryFunction
{
    private readonly ILogger<StatusQueryFunction> _logger;

    public StatusQueryFunction(ILogger<StatusQueryFunction> logger)
    {
        _logger = logger;
    }

    [Function("BrowserJob_StatusQuery")]
    public async Task<HttpResponseData> Run(
        [HttpTrigger(AuthorizationLevel.Function, "get", Route = "browser-job/{instanceId}")] HttpRequestData req,
        [DurableClient] DurableTaskClient client,
        string instanceId)
    {
        _logger.LogDebug("Querying status for orchestration {InstanceId}", instanceId);

        var metadata = await client.GetInstanceAsync(instanceId, getInputsAndOutputs: true);

        if (metadata is null)
        {
            var notFound = req.CreateResponse(HttpStatusCode.NotFound);
            notFound.Headers.Add("Content-Type", "application/json");
            await notFound.WriteStringAsync(
                JsonSerializer.Serialize(new { error = $"Orchestration '{instanceId}' not found." }));
            return notFound;
        }

        var response = req.CreateResponse(HttpStatusCode.OK);
        response.Headers.Add("Content-Type", "application/json");

        var body = new
        {
            instanceId = metadata.InstanceId,
            runtimeStatus = metadata.RuntimeStatus.ToString(),
            customStatus = metadata.ReadCustomStatusAs<string>(),
            createdAt = metadata.CreatedAt,
            lastUpdatedAt = metadata.LastUpdatedAt,
            output = metadata.RuntimeStatus == OrchestrationRuntimeStatus.Completed
                ? metadata.ReadOutputAs<object>()
                : null
        };

        await response.WriteStringAsync(JsonSerializer.Serialize(body));
        return response;
    }
}
