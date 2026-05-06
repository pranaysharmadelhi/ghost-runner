using System.Net;
using System.Text.Json;
using GhostRunner.BrowserOrchestrator.Models;
using Microsoft.Azure.Functions.Worker;
using Microsoft.Azure.Functions.Worker.Http;
using Microsoft.DurableTask.Client;
using Microsoft.Extensions.Logging;

namespace GhostRunner.BrowserOrchestrator.Functions;

public sealed class HttpStartFunction
{
    private readonly ILogger<HttpStartFunction> _logger;

    public HttpStartFunction(ILogger<HttpStartFunction> logger)
    {
        _logger = logger;
    }

    [Function("BrowserJob_HttpStart")]
    public async Task<HttpResponseData> Run(
        [HttpTrigger(AuthorizationLevel.Function, "post", Route = "browser-job")] HttpRequestData req,
        [DurableClient] DurableTaskClient client)
    {
        var correlationId = req.Headers.TryGetValues("X-Correlation-Id", out var values)
            ? values.FirstOrDefault()
            : Guid.NewGuid().ToString("N");

        _logger.LogInformation(
            "Received browser job request (correlationId={CorrelationId})",
            correlationId);

        BrowserJobRequest? input;
        try
        {
            var body = await req.ReadAsStringAsync();
            if (string.IsNullOrWhiteSpace(body))
            {
                return await CreateErrorResponse(req, HttpStatusCode.BadRequest,
                    "Request body is required.");
            }

            input = JsonSerializer.Deserialize<BrowserJobRequest>(body);
            if (input is null)
            {
                return await CreateErrorResponse(req, HttpStatusCode.BadRequest,
                    "Failed to deserialize request body.");
            }

            input.CorrelationId = correlationId;
            input.Validate();
        }
        catch (ArgumentException ex)
        {
            _logger.LogWarning(ex, "Validation error (correlationId={CorrelationId})", correlationId);
            return await CreateErrorResponse(req, HttpStatusCode.BadRequest, ex.Message);
        }
        catch (JsonException ex)
        {
            _logger.LogWarning(ex, "JSON parse error (correlationId={CorrelationId})", correlationId);
            return await CreateErrorResponse(req, HttpStatusCode.BadRequest,
                $"Invalid JSON: {ex.Message}");
        }

        var instanceId = await client.ScheduleNewOrchestrationInstanceAsync(
            nameof(BrowserJobOrchestrator),
            input);

        _logger.LogInformation(
            "Started orchestration {InstanceId} (correlationId={CorrelationId})",
            instanceId, correlationId);

        var response = req.CreateResponse(HttpStatusCode.Accepted);
        response.Headers.Add("Content-Type", "application/json");

        var responseBody = new
        {
            instanceId,
            correlationId,
            statusQueryUrl = $"/api/browser-job/{instanceId}",
            message = "Orchestration started successfully."
        };

        await response.WriteStringAsync(JsonSerializer.Serialize(responseBody));
        return response;
    }

    private static async Task<HttpResponseData> CreateErrorResponse(
        HttpRequestData req, HttpStatusCode statusCode, string message)
    {
        var response = req.CreateResponse(statusCode);
        response.Headers.Add("Content-Type", "application/json");
        await response.WriteStringAsync(
            JsonSerializer.Serialize(new { error = message }));
        return response;
    }
}
