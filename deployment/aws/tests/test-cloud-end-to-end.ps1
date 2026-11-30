$ErrorActionPreference = "Stop"
$env:AWS_PAGER = ""

Push-Location (Join-Path $PSScriptRoot "..\..\..")

$region = "us-east-2"
$clusterName = "cs4360-anomaly-cluster"
$taskDefinitionName = "cs4360-anomaly-backend:1"
$backendLambdaName = "cs4360-anomaly-backend-proxy"

$restApiUrl = "https://us7nrdubc9.execute-api.us-east-2.amazonaws.com/dev"

$webSocketApiUrl = "wss://fc35hzqbi6.execute-api.us-east-2.amazonaws.com/dev"

$networkConfigPath = "deployment\aws\config\ecs-backend-network.json"

$lambdaEnvironmentPath = "deployment\aws\config\lambda-backend-environment.json"

$lambdaTestEventPath = "deployment\aws\lambda\test-event.json"

$lambdaTestResponsePath = "deployment\aws\lambda\test-response.json"

$endToEndPythonScript = "deployment\aws\tests\test_end_to_end.py"

$lambdaLogGroupName = "/aws/lambda/$backendLambdaName"

$logGroupName = "/ecs/cs4360-anomaly-backend"

$taskArn = $null
$environmentChanged = $false

function Invoke-Aws {

    $result = & aws @args `
        --no-cli-pager `
        --cli-connect-timeout 10 `
        --cli-read-timeout 30

    if ($LASTEXITCODE -ne 0) {

        throw "AWS CLI command failed: $args"
    }

    return $result
}

try {

    Write-Host "`n--- PRELAUNCH CHECKS ---"

    $requiredFiles = @(
        $networkConfigPath,
        $lambdaTestEventPath,
        $endToEndPythonScript
    )

    foreach ($file in $requiredFiles) {

        if (-not (Test-Path $file)) {

            throw "Missing required file: $file"
        }
    }

    $identity = Invoke-Aws sts get-caller-identity `
        --output json | ConvertFrom-Json

    $accountId = $identity.Account

    $cluster = Invoke-Aws ecs describe-clusters `
        --clusters $clusterName `
        --region $region `
        --output json | ConvertFrom-Json

    if ($cluster.clusters.Count -ne 1) {

        throw "Expected ECS cluster was not found."
    }

    $clusterState = $cluster.clusters[0]

    if (
        $clusterState.status -ne "ACTIVE" -or
        $clusterState.runningTasksCount -ne 0 -or
        $clusterState.pendingTasksCount -ne 0 -or
        $clusterState.activeServicesCount -ne 0
    ) {

        throw "Unexpected ECS cluster state."
    }

    $lambda = Invoke-Aws lambda get-function-configuration `
        --function-name $backendLambdaName `
        --region $region `
        --output json | ConvertFrom-Json

    if (
        $lambda.State -ne "Active" -or
        $lambda.LastUpdateStatus -ne "Successful"
    ) {

        throw "Lambda is not ready."
    }

    if (
        $lambda.Environment.Variables -and
        $lambda.Environment.Variables.PSObject.Properties.Count -gt 0
    ) {

        throw "Lambda environment is not empty."
    }

    $budget = Invoke-Aws budgets describe-budget `
        --account-id $accountId `
        --budget-name "NetworkAnomaly-ZeroSpend-Alert" `
        --region us-east-1 `
        --output json | ConvertFrom-Json

    $actualSpend = [decimal]$budget.Budget.CalculatedSpend.ActualSpend.Amount

    if ($actualSpend -ge 0.01) {

        throw "Reported spending requires review before launch."
    }

    Write-Host "PRELAUNCH CHECKS PASSED"

    Write-Host "`n6.3 - LAUNCH CLOUD BACKEND"

    $launch = Invoke-Aws ecs run-task `
        --cluster $clusterName `
        --task-definition $taskDefinitionName `
        --launch-type FARGATE `
        --count 1 `
        --network-configuration "file://$networkConfigPath" `
        --started-by "cs4360-final-e2e-test" `
        --region $region `
        --output json | ConvertFrom-Json

    if ($launch.tasks.Count -gt 0) {

        $taskArn = $launch.tasks[0].taskArn
    }

    if (-not $taskArn) {

        throw "No Fargate task was created."
    }

    Write-Host "Task ARN: $taskArn"

    $healthy = $false

    for ($i = 1; $i -le 20; $i++) {

        $taskResult = Invoke-Aws ecs describe-tasks `
            --cluster $clusterName `
            --tasks $taskArn `
            --region $region `
            --output json | ConvertFrom-Json

        $task = $taskResult.tasks[0]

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

    $backendPrivateIp = $task.attachments |
        ForEach-Object { $_.details } |
        Where-Object { $_.name -eq "privateIPv4Address" } |
        Select-Object -ExpandProperty value -First 1

    if (-not $backendPrivateIp) {

        throw "Backend private IP was not found."
    }

    Write-Host "Backend private IP: $backendPrivateIp"

    Write-Host "`n6.4 - VERIFY LAMBDA CONNECTIVITY"

    @{
        Variables = @{
            BACKEND_PRIVATE_IP = $backendPrivateIp
        }
    } |
        ConvertTo-Json -Depth 10 |
        Set-Content $lambdaEnvironmentPath -Encoding ASCII

    $environmentChanged = $true

    Invoke-Aws lambda update-function-configuration `
        --function-name $backendLambdaName `
        --environment "file://$lambdaEnvironmentPath" `
        --region $region

    Invoke-Aws lambda wait function-updated-v2 `
        --function-name $backendLambdaName `
        --region $region

    Invoke-Aws lambda invoke `
        --function-name $backendLambdaName `
        --payload "fileb://$lambdaTestEventPath" `
        --region $region `
        $lambdaTestResponsePath

    $healthResponse = Get-Content `
        $lambdaTestResponsePath -Raw |
        ConvertFrom-Json

    if ($healthResponse.statusCode -ne 200) {

        throw "Lambda-to-backend health request failed."
    }

    $healthBody = $healthResponse.body | ConvertFrom-Json

    if ($healthBody.status -ne "ok") {

        throw "Unexpected backend health response."
    }

    Write-Host "LAMBDA CONNECTIVITY PASSED"

    Write-Host "`n6.5 - 6.8: END-TO-END API TESTS"

    python $endToEndPythonScript `
        --rest-url $restApiUrl `
        --websocket-url $webSocketApiUrl `
        --region $region

    if ($LASTEXITCODE -ne 0) {

        throw "End-to-end API tests failed."
    }

    Write-Host "`n6.8 - CLOUDWATCH LOG REVIEW"

    Invoke-Aws logs tail $lambdaLogGroupName `
        --since 15m `
        --region $region

    Invoke-Aws logs tail $logGroupName `
        --since 15m `
        --region $region

    Write-Host "`nALL CLOUD INTEGRATION TESTS PASSED"

} finally {

    Write-Host "`n6.9 - RESOURCE CLEANUP"

    try {

        if ($taskArn) {

            Invoke-Aws ecs stop-task `
                --cluster $clusterName `
                --task $taskArn `
                --reason "CS4360 final integration test finished" `
                --region $region

            Invoke-Aws ecs wait tasks-stopped `
                --cluster $clusterName `
                --tasks $taskArn `
                --region $region

            Invoke-Aws ecs describe-tasks `
                --cluster $clusterName `
                --tasks $taskArn `
                --region $region `
                --query "tasks[].{Status:lastStatus,DesiredStatus:desiredStatus,StoppedReason:stoppedReason}"
        }

    } finally {

        try {

            if ($environmentChanged) {

                '{"Variables":{}}' |
                    Set-Content $lambdaEnvironmentPath -Encoding ASCII

                Invoke-Aws lambda update-function-configuration `
                    --function-name $backendLambdaName `
                    --environment "file://$lambdaEnvironmentPath" `
                    --region $region

                Invoke-Aws lambda wait function-updated-v2 `
                    --function-name $backendLambdaName `
                    --region $region

                Write-Host "LAMBDA ENVIRONMENT CLEARED"
            }

        } finally {

            Pop-Location
        }
    }
}