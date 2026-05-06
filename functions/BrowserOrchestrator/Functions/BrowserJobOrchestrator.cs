using System.Diagnostics;
using System.Text.Json;
using GhostRunner.BrowserOrchestrator.Activities;
using GhostRunner.BrowserOrchestrator.Models;
using Microsoft.Azure.Functions.Worker;
using Microsoft.DurableTask;
using Microsoft.Extensions.Logging;

namespace GhostRunner.BrowserOrchestrator.Functions;

public sealed class BrowserJobOrchestrator
{
    [Function(nameof(BrowserJobOrchestrator))]
    public async Task<BrowserJobResult> RunOrchestrator(
        [OrchestrationTrigger] TaskOrchestrationContext context)
    {
        var input = context.GetInput<BrowserJobRequest>()
            ?? throw new InvalidOperationException("Orchestrator input is null.");

        var logger = context.CreateReplaySafeLogger<BrowserJobOrchestrator>();
        var correlationId = input.CorrelationId ?? context.InstanceId;
        var startTime = context.CurrentUtcDateTime;

        var metadata = new BrowserJobMetadata
        {
            CorrelationId = correlationId
        };

        VmInstanceInfo? vmInfo = null;

        try
        {
            // Step 1: Select region via activity (deterministic orchestrator)
            context.SetCustomStatus("Selecting region");
            logger.LogInformation("Selecting region for job {CorrelationId}", correlationId);

            var region = await context.CallActivityAsync<string>(
                nameof(SelectRegionActivity), input: null);

            metadata.Region = region;

            // Step 2: Create ephemeral VM with retry
            context.SetCustomStatus($"Creating VM in {region}");
            logger.LogInformation("Creating VM in {Region} for job {CorrelationId}", region, correlationId);

            var retryOptions = new TaskOptions(
                new TaskRetryOptions(new RetryPolicy(
                    maxNumberOfAttempts: 3,
                    firstRetryInterval: TimeSpan.FromSeconds(5))));

            var createRequest = new CreateVmRequest
            {
                Region = region,
                JobId = context.InstanceId,
                CorrelationId = correlationId
            };

            vmInfo = await context.CallActivityAsync<VmInstanceInfo>(
                nameof(CreateEphemeralVmActivity),
                createRequest,
                retryOptions);

            metadata.VmInstanceId = vmInfo.InstanceId;

            try
            {
                // Step 3: Wait for VM to be ready
                context.SetCustomStatus("Waiting for VM ready");
                logger.LogInformation(
                    "Waiting for VM {InstanceId} to be ready (correlationId={CorrelationId})",
                    vmInfo.InstanceId, correlationId);

                await context.CallActivityAsync<bool>(
                    nameof(WaitForVmReadyActivity),
                    vmInfo,
                    retryOptions);

                // Step 4: Execute browser job
                context.SetCustomStatus("Running browser job");
                logger.LogInformation(
                    "Running browser job on VM {InstanceId} (correlationId={CorrelationId})",
                    vmInfo.InstanceId, correlationId);

                var jobPayload = input.GetPayloadJson();
                var runInput = new RunBrowserJobInput
                {
                    VmInfo = vmInfo,
                    JobPayload = jobPayload,
                    CorrelationId = correlationId
                };

                var runResult = await context.CallActivityAsync<RunCommandResult>(
                    nameof(RunBrowserJobActivity),
                    runInput);

                // Step 5: Parse result
                context.SetCustomStatus("Parsing result");

                var durationMs = (long)(context.CurrentUtcDateTime - startTime).TotalMilliseconds;
                metadata.DurationMs = durationMs;

                if (runResult.ExitCode != 0)
                {
                    logger.LogWarning(
                        "Browser job failed with exit code {ExitCode} (correlationId={CorrelationId})",
                        runResult.ExitCode, correlationId);

                    return BrowserJobResult.Failed(
                        "JOB_EXECUTION_FAILED",
                        $"Job exited with code {runResult.ExitCode}: {runResult.Stderr}",
                        retryable: true,
                        metadata);
                }

                // Try to parse stdout as JSON
                object? resultData = null;
                try
                {
                    resultData = JsonSerializer.Deserialize<object>(runResult.Stdout);
                }
                catch (JsonException)
                {
                    // Not valid JSON — return raw stdout
                    resultData = runResult.Stdout;
                }

                logger.LogInformation(
                    "Browser job completed successfully (correlationId={CorrelationId}, durationMs={DurationMs})",
                    correlationId, durationMs);

                context.SetCustomStatus("Completed");
                return BrowserJobResult.Succeeded(resultData, metadata);
            }
            finally
            {
                // Step 6: ALWAYS delete VM (even on failure)
                context.SetCustomStatus("Cleaning up VM");
                logger.LogInformation(
                    "Deleting VM {InstanceId} (correlationId={CorrelationId})",
                    vmInfo.InstanceId, correlationId);

                await context.CallActivityAsync(
                    nameof(DeleteVmActivity), vmInfo);
            }
        }
        catch (TaskFailedException ex)
        {
            var durationMs = (long)(context.CurrentUtcDateTime - startTime).TotalMilliseconds;
            metadata.DurationMs = durationMs;

            logger.LogError(ex,
                "Orchestration failed for job {CorrelationId}: {Error}",
                correlationId, ex.Message);

            context.SetCustomStatus("Failed");
            return BrowserJobResult.Failed(
                "ORCHESTRATION_FAILED",
                ex.Message,
                retryable: true,
                metadata);
        }
        catch (Exception ex)
        {
            var durationMs = (long)(context.CurrentUtcDateTime - startTime).TotalMilliseconds;
            metadata.DurationMs = durationMs;

            logger.LogError(ex,
                "Unexpected error in orchestration for job {CorrelationId}: {Error}",
                correlationId, ex.Message);

            context.SetCustomStatus("Failed");
            return BrowserJobResult.Failed(
                "UNEXPECTED_ERROR",
                ex.Message,
                retryable: false,
                metadata);
        }
    }
}
