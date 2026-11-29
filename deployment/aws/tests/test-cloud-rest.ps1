$taskArn = $null
$environmentChanged = $false

function Confirm-AwsSuccess {
    param([string]$Message)

    if ($LASTEXITCODE -ne 0) {
        throw $Message
    }
}

try {

    # ==========================================
    # 5.4.3 - Launch temporary Fargate backend
    # ==========================================

    Write-Host "`n5.4.3 - Launching Fargate backend"

    $launchJson = aws ecs run-task `
        --cluster $clusterName `
        --task-definition $taskDefinitionName `
        --launch-type FARGATE `
        --count 1 `
        --network-configuration "file://$networkConfigPath" `
        --started-by "cs4360-rest-integration-test" `
        --region $region `
        --output json `
        --no-cli-pager

    Confirm-AwsSuccess "Fargate launch failed."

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

        Confirm-AwsSuccess "Unable to describe task."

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


    # ==========================================
    # 5.4.4 - Retrieve backend private IP
    # ==========================================

    Write-Host "`n5.4.4 - Retrieving private IP"

    $backendPrivateIp = $task.attachments |
        ForEach-Object { $_.details } |
        Where-Object { $_.name -eq "privateIPv4Address" } |
        Select-Object -ExpandProperty value -First 1

    if (-not $backendPrivateIp) {
        throw "Backend private IP was not found."
    }

    Write-Host "Backend private IP: $backendPrivateIp"


    # ==========================================
    # 5.4.5 - Configure Lambda backend address
    # ==========================================

    Write-Host "`n5.4.5 - Configuring Lambda"

    @{
        Variables = @{
            BACKEND_PRIVATE_IP = $backendPrivateIp
        }
    } | ConvertTo-Json -Depth 10 |
        Set-Content -Path $lambdaEnvironmentPath -Encoding ASCII

    $environmentChanged = $true

    aws lambda update-function-configuration `
        --function-name $backendLambdaName `
        --environment "file://$lambdaEnvironmentPath" `
        --region $region `
        --no-cli-pager

    Confirm-AwsSuccess "Lambda configuration failed."

    aws lambda wait function-updated-v2 `
        --function-name $backendLambdaName `
        --region $region

    Confirm-AwsSuccess "Lambda update did not finish."

    Write-Host "LAMBDA BACKEND ADDRESS CONFIGURED"


    # ==========================================
    # 5.4.6 - Test Lambda-to-Fargate connection
    # ==========================================

    Write-Host "`n5.4.6 - Testing private connectivity"

    aws lambda invoke `
        --function-name $backendLambdaName `
        --payload "fileb://$lambdaTestEventPath" `
        --region $region `
        --no-cli-pager `
        $lambdaTestResponsePath

    Confirm-AwsSuccess "Lambda invocation failed."

    Get-Content $lambdaTestResponsePath

    $healthResponse = Get-Content `
        $lambdaTestResponsePath -Raw |
        ConvertFrom-Json

    if ($healthResponse.statusCode -ne 200) {
        throw "Private backend health request failed."
    }

    $healthBody = $healthResponse.body | ConvertFrom-Json

    if ($healthBody.status -ne "ok") {
        throw "Unexpected backend health response."
    }

    Write-Host "LAMBDA-TO-FARGATE CONNECTIVITY PASSED"


    # ==========================================
    # 5.4.7 - Test actual REST detection results
    # ==========================================

    Write-Host "`n5.4.7 - Testing REST API"

    $models = @(
        "autoencoder",
        "mahalanobis",
        "isolation_forest",
        "lr_baseline_1",
        "lr_baseline_5",
        "lr_selftrained_1",
        "lr_selftrained_5"
    )

    foreach ($model in $models) {

        Write-Host "`nTesting model: $model"

        $testUrl = "${restApiUrl}/alerts?model=$model&limit=5"

        $restOutput = python $restTestScript $testUrl

        Confirm-AwsSuccess "REST testing script failed."

        $restOutput | Write-Host

        if ($restOutput[0] -ne "HTTP Status: 200") {
            throw "REST API request failed for $model."
        }

        $jsonBody = ($restOutput |
            Select-Object -Skip 1) -join "`n"

        $alertResults = ConvertFrom-Json `
            -InputObject $jsonBody

        if (@($alertResults).Count -ne 5) {
            throw "Unexpected alert count for $model."
        }

        foreach ($alert in $alertResults) {
            if (
                $null -eq $alert.id -or
                $null -eq $alert.score -or
                $null -eq $alert.status
            ) {
                throw "Unexpected alert format for $model."
            }
        }

        Write-Host "PASSED: $model"
    }

    Write-Host "`nALL SEVEN REST MODEL REQUESTS PASSED"


    # ==========================================
    # 5.4.8 - Verify CloudWatch logs
    # ==========================================

    Write-Host "`n5.4.8 - Verifying CloudWatch logs"

    Write-Host "`nLambda logs:"

    aws logs tail $lambdaLogGroupName `
        --since 15m `
        --region $region `
        --no-cli-pager

    Write-Host "`nFargate backend logs:"

    aws logs tail $logGroupName `
        --since 15m `
        --region $region `
        --no-cli-pager

}
finally {

    # ==========================================
    # 5.4.9 - Stop Fargate and clear configuration
    # ==========================================

    Write-Host "`n5.4.9 - Beginning cleanup"

    if ($taskArn) {

        Write-Host "Stopping temporary Fargate task..."

        aws ecs stop-task `
            --cluster $clusterName `
            --task $taskArn `
            --reason "CS4360 REST integration test finished" `
            --region $region `
            --no-cli-pager

        aws ecs wait tasks-stopped `
            --cluster $clusterName `
            --tasks $taskArn `
            --region $region

        aws ecs describe-tasks `
            --cluster $clusterName `
            --tasks $taskArn `
            --region $region `
            --query "tasks[].{Status:lastStatus,DesiredStatus:desiredStatus,StoppedReason:stoppedReason}" `
            --no-cli-pager
    }

    if ($environmentChanged) {

        Write-Host "Clearing temporary Lambda backend address..."

        '{"Variables":{}}' |
            Set-Content -Path $lambdaEnvironmentPath -Encoding ASCII

        aws lambda update-function-configuration `
            --function-name $backendLambdaName `
            --environment "file://$lambdaEnvironmentPath" `
            --region $region `
            --no-cli-pager

        aws lambda wait function-updated-v2 `
            --function-name $backendLambdaName `
            --region $region
    }

    Write-Host "`nCleanup attempted. Verify results in 5.4.10."
}