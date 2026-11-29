$ErrorActionPreference = "Stop"
$env:AWS_PAGER = ""

$region = "us-east-2"
$clusterName = "cs4360-anomaly-cluster"
$taskDefinitionName = "cs4360-anomaly-backend:1"

$backendLambdaName = "cs4360-anomaly-backend-proxy"

$webSocketApiUrl = "wss://fc35hzqbi6.execute-api.us-east-2.amazonaws.com/dev"

$restApiUrl = "https://us7nrdubc9.execute-api.us-east-2.amazonaws.com/dev"

$networkConfigPath = "deployment\aws\config\ecs-backend-network.json"

$lambdaEnvironmentPath = "deployment\aws\config\lambda-backend-environment.json"

$lambdaTestEventPath = "deployment\aws\lambda\test-event.json"

$lambdaTestResponsePath = "deployment\aws\lambda\test-response.json"

$webSocketTestScript = "deployment\aws\tests\test_websocket_api.py"

$restTestScript = "deployment\aws\tests\test_rest_api.py"

$lambdaLogGroupName = "/aws/lambda/$backendLambdaName"

$logGroupName = "/ecs/cs4360-anomaly-backend"

$taskArn = $null
$environmentChanged = $false

function Confirm-CommandSuccess {

    param([string]$Message)

    if ($LASTEXITCODE -ne 0) {
        throw $Message
    }
}

Push-Location (Join-Path $PSScriptRoot "..\..\..")

try {

    Write-Host "`nPRECHECKS"

    $requiredFiles = @(
        $networkConfigPath,
        $lambdaTestEventPath,
        $webSocketTestScript,
        $restTestScript
    )

    foreach ($file in $requiredFiles) {

        if (-not (Test-Path $file)) {
            throw "Required file missing: $file"
        }
    }

    aws sts get-caller-identity --no-cli-pager

    Confirm-CommandSuccess "AWS authentication failed."

    $existingTasksJson = aws ecs list-tasks `
        --cluster $clusterName `
        --desired-status RUNNING `
        --region $region `
        --output json `
        --no-cli-pager

    Confirm-CommandSuccess "Unable to check existing tasks."

    $existingTasks = $existingTasksJson | ConvertFrom-Json

    if ($existingTasks.taskArns.Count -gt 0) {
        throw "Existing Fargate tasks found. Aborting."
    }

    $existingServicesJson = aws ecs list-services `
        --cluster $clusterName `
        --region $region `
        --output json `
        --no-cli-pager

    Confirm-CommandSuccess "Unable to check existing services."

    $existingServices = $existingServicesJson | ConvertFrom-Json

    if ($existingServices.serviceArns.Count -gt 0) {
        throw "Existing ECS services found. Aborting."
    }

    $existingEnvironmentJson = aws lambda get-function-configuration `
        --function-name $backendLambdaName `
        --region $region `
        --query "Environment" `
        --output json `
        --no-cli-pager

    Confirm-CommandSuccess "Unable to check Lambda environment."

    $existingEnvironment = $existingEnvironmentJson | ConvertFrom-Json

    if ($existingEnvironment.Variables) {

        if ($existingEnvironment.Variables.PSObject.Properties.Count -gt 0) {
            throw "Lambda environment is not empty. Aborting."
        }
    }

    Write-Host "PRECHECKS PASSED"


    Write-Host "`n5.6.4 - Launching Fargate backend"

    $launchJson = aws ecs run-task `
        --cluster $clusterName `
        --task-definition $taskDefinitionName `
        --launch-type FARGATE `
        --count 1 `
        --network-configuration "file://$networkConfigPath" `
        --started-by "cs4360-websocket-integration-test" `
        --region $region `
        --output json `
        --no-cli-pager

    Confirm-CommandSuccess "Fargate launch failed."

    $launchResult = $launchJson | ConvertFrom-Json

    if ($launchResult.tasks.Count -gt 0) {
        $taskArn = $launchResult.tasks[0].taskArn
    }

    if (-not $taskArn) {
        $launchResult | ConvertTo-Json -Depth 20
        throw "No Fargate task was created."
    }

    Write-Host "Task ARN: $taskArn"

    $healthy = $false

    for ($i = 1; $i -le 20; $i++) {

        $taskJson = aws ecs describe-tasks `
            --cluster $clusterName `
            --tasks $taskArn `
            --region $region `
            --output json `
            --no-cli-pager

        Confirm-CommandSuccess "Unable to describe Fargate task."

        $task = ($taskJson | ConvertFrom-Json).tasks[0]

        Write-Host "Attempt $i"
        Write-Host "Task status: $($task.lastStatus)"
        Write-Host "Health status: $($task.healthStatus)"

        if ($task.lastStatus -eq "STOPPED") {
            throw "Fargate stopped unexpectedly."
        }

        if (
            $task.lastStatus -eq "RUNNING" -and
            $task.healthStatus -eq "HEALTHY"
        ) {
            $healthy = $true
            break
        }

        Start-Sleep -Seconds 15
    }

    if (-not $healthy) {
        throw "Fargate did not become healthy."
    }

    Write-Host "FARGATE HEALTH CHECK PASSED"


    Write-Host "`n5.6.5 - Configuring Lambda connectivity"

    $backendPrivateIp = $task.attachments |
        ForEach-Object { $_.details } |
        Where-Object { $_.name -eq "privateIPv4Address" } |
        Select-Object -ExpandProperty value -First 1

    if (-not $backendPrivateIp) {
        throw "Backend private IP was not found."
    }

    Write-Host "Backend private IP: $backendPrivateIp"

    @{
        Variables = @{
            BACKEND_PRIVATE_IP = $backendPrivateIp
        }
    } | ConvertTo-Json -Depth 10 |
        Set-Content $lambdaEnvironmentPath -Encoding ASCII

    $environmentChanged = $true

    aws lambda update-function-configuration `
        --function-name $backendLambdaName `
        --environment "file://$lambdaEnvironmentPath" `
        --region $region `
        --no-cli-pager

    Confirm-CommandSuccess "Lambda configuration failed."

    aws lambda wait function-updated-v2 `
        --function-name $backendLambdaName `
        --region $region `
        --no-cli-pager

    Confirm-CommandSuccess "Lambda update did not finish."

    aws lambda invoke `
        --function-name $backendLambdaName `
        --payload "fileb://$lambdaTestEventPath" `
        --region $region `
        --no-cli-pager `
        $lambdaTestResponsePath

    Confirm-CommandSuccess "Lambda invocation failed."

    Get-Content $lambdaTestResponsePath

    $healthResponse = Get-Content $lambdaTestResponsePath -Raw |
        ConvertFrom-Json

    if ($healthResponse.statusCode -ne 200) {
        throw "Private backend health request failed."
    }

    $healthBody = $healthResponse.body | ConvertFrom-Json

    if ($healthBody.status -ne "ok") {
        throw "Unexpected backend health response."
    }

    Write-Host "LAMBDA-TO-FARGATE CONNECTIVITY PASSED"


    Write-Host "`n5.6.6 - Testing all seven WebSocket models"

    python $webSocketTestScript `
        $webSocketApiUrl `
        --mode models

    Confirm-CommandSuccess "WebSocket model testing failed."


    Write-Host "`n5.6.7 - Testing additional WebSocket actions"

    python $webSocketTestScript `
        $webSocketApiUrl `
        --mode actions

    Confirm-CommandSuccess "Additional WebSocket testing failed."


    Write-Host "`n5.6.8 - Verifying REST API compatibility"

    $restOutput = python $restTestScript `
        "${restApiUrl}/alerts?model=autoencoder&limit=5"

    Confirm-CommandSuccess "REST testing script failed."

    $restOutput | Write-Host

    if ($restOutput[0] -ne "HTTP Status: 200") {
        throw "REST API compatibility test failed."
    }

    $restBody = ($restOutput | Select-Object -Skip 1) -join "`n"

    $restAlerts = ConvertFrom-Json -InputObject $restBody

    if (@($restAlerts).Count -ne 5) {
        throw "Unexpected REST alert count."
    }

    Write-Host "REST API COMPATIBILITY PASSED"

    Write-Host "`nLambda CloudWatch logs:"

    aws logs tail $lambdaLogGroupName `
        --since 15m `
        --region $region `
        --no-cli-pager

    Confirm-CommandSuccess "Unable to retrieve Lambda logs."

    Write-Host "`nFargate CloudWatch logs:"

    aws logs tail $logGroupName `
        --since 15m `
        --region $region `
        --no-cli-pager

    Confirm-CommandSuccess "Unable to retrieve Fargate logs."

    Write-Host "`nALL CLOUD WEBSOCKET TESTS PASSED"

}

finally {

    Write-Host "`n5.6.9 - Beginning cleanup"

    try {

        if ($taskArn) {

            Write-Host "Stopping temporary Fargate task..."

            aws ecs stop-task `
                --cluster $clusterName `
                --task $taskArn `
                --reason "CS4360 WebSocket integration test finished" `
                --region $region `
                --no-cli-pager

            if ($LASTEXITCODE -ne 0) {

                Write-Warning "Fargate stop request failed. Manual verification required."

            } else {

                aws ecs wait tasks-stopped `
                    --cluster $clusterName `
                    --tasks $taskArn `
                    --region $region `
                    --no-cli-pager

                aws ecs describe-tasks `
                    --cluster $clusterName `
                    --tasks $taskArn `
                    --region $region `
                    --query "tasks[].{Status:lastStatus,DesiredStatus:desiredStatus,StoppedReason:stoppedReason}" `
                    --no-cli-pager
            }
        }

    }

    finally {

        try {

            if ($environmentChanged) {

                Write-Host "Clearing temporary Lambda backend address..."

                '{"Variables":{}}' |
                    Set-Content $lambdaEnvironmentPath -Encoding ASCII

                aws lambda update-function-configuration `
                    --function-name $backendLambdaName `
                    --environment "file://$lambdaEnvironmentPath" `
                    --region $region `
                    --no-cli-pager

                if ($LASTEXITCODE -eq 0) {

                    aws lambda wait function-updated-v2 `
                        --function-name $backendLambdaName `
                        --region $region `
                        --no-cli-pager

                } else {

                    Write-Warning "Lambda cleanup failed. Manual verification required."
                }
            }

        }

        finally {

            Pop-Location

            Write-Host "`nCleanup attempted. Verify results in 5.6.10."
        }
    }
}