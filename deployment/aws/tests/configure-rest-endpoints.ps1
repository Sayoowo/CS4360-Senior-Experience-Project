$ErrorActionPreference = "Stop"
$env:AWS_PAGER = ""

$region = "us-east-2"
$stageName = "dev"
$restApiId = "us7nrdubc9"
$backendLambdaName = "cs4360-anomaly-backend-proxy"

function Confirm-AwsSuccess {

    param([string]$Message)

    if ($LASTEXITCODE -ne 0) {
        throw $Message
    }
}

$accountId = aws sts get-caller-identity `
    --query Account `
    --output text `
    --no-cli-pager

Confirm-AwsSuccess "Unable to retrieve AWS account."

$backendLambdaArn = aws lambda get-function-configuration `
    --function-name $backendLambdaName `
    --region $region `
    --query FunctionArn `
    --output text `
    --no-cli-pager

Confirm-AwsSuccess "Unable to retrieve Lambda ARN."

$integrationUri = "arn:aws:apigateway:${region}:lambda:path/2015-03-31/functions/$backendLambdaArn/invocations"

$rootResourceId = aws apigateway get-resources `
    --rest-api-id $restApiId `
    --region $region `
    --query "items[?path=='/'].id | [0]" `
    --output text `
    --no-cli-pager

Confirm-AwsSuccess "Unable to retrieve root resource."

$endpoints = @(
    "health",
    "datasets",
    "models",
    "summary",
    "traffic",
    "investigations"
)

foreach ($endpoint in $endpoints) {

    Write-Host "`nConfiguring /$endpoint"

    $resourcesJson = aws apigateway get-resources `
        --rest-api-id $restApiId `
        --region $region `
        --output json `
        --no-cli-pager

    Confirm-AwsSuccess "Unable to retrieve resources."

    $resources = $resourcesJson | ConvertFrom-Json

    $existingResource = $resources.items |
        Where-Object { $_.path -eq "/$endpoint" }

    if ($existingResource) {

        $resourceId = $existingResource.id

        Write-Host "Resource already exists: $resourceId"

    } else {

        $resourceId = aws apigateway create-resource `
            --rest-api-id $restApiId `
            --parent-id $rootResourceId `
            --path-part $endpoint `
            --region $region `
            --query id `
            --output text `
            --no-cli-pager

        Confirm-AwsSuccess "Unable to create /$endpoint."

        Write-Host "Created resource: $resourceId"
    }

    if (
        $existingResource -and
        $existingResource.resourceMethods -and
        $existingResource.resourceMethods.PSObject.Properties["GET"]
    ) {

        aws apigateway update-method `
            --rest-api-id $restApiId `
            --resource-id $resourceId `
            --http-method GET `
            --patch-operations "op=replace,path=/authorizationType,value=AWS_IAM" `
            --region $region `
            --no-cli-pager

        Confirm-AwsSuccess "Unable to update GET method."

    } else {

        aws apigateway put-method `
            --rest-api-id $restApiId `
            --resource-id $resourceId `
            --http-method GET `
            --authorization-type AWS_IAM `
            --no-api-key-required `
            --region $region `
            --no-cli-pager

        Confirm-AwsSuccess "Unable to create GET method."
    }

    aws apigateway put-integration `
        --rest-api-id $restApiId `
        --resource-id $resourceId `
        --http-method GET `
        --type AWS_PROXY `
        --integration-http-method POST `
        --uri $integrationUri `
        --timeout-in-millis 29000 `
        --region $region `
        --no-cli-pager

    Confirm-AwsSuccess "Unable to configure Lambda integration."

    $statementId = "cs4360-rest-$endpoint-invoke"

    $sourceArn = "arn:aws:execute-api:${region}:${accountId}:${restApiId}/${stageName}/GET/$endpoint"

    $policyJson = aws lambda get-policy `
        --function-name $backendLambdaName `
        --region $region `
        --output json `
        --no-cli-pager

    Confirm-AwsSuccess "Unable to retrieve Lambda policy."

    $policy = ($policyJson | ConvertFrom-Json).Policy |
        ConvertFrom-Json

    $existingStatement = $policy.Statement |
        Where-Object { $_.Sid -eq $statementId }

    if (-not $existingStatement) {

        aws lambda add-permission `
            --function-name $backendLambdaName `
            --statement-id $statementId `
            --action "lambda:InvokeFunction" `
            --principal "apigateway.amazonaws.com" `
            --source-arn $sourceArn `
            --region $region `
            --no-cli-pager

        Confirm-AwsSuccess "Unable to configure Lambda permission."

    } else {

        if (
            $existingStatement.Condition.ArnLike.'AWS:SourceArn' -ne $sourceArn -or
            $existingStatement.Principal.Service -ne "apigateway.amazonaws.com" -or
            $existingStatement.Action -ne "lambda:InvokeFunction" -or
            $existingStatement.Effect -ne "Allow"
        ) {
            throw "Existing Lambda permission does not match expected configuration."
        }

        Write-Host "Matching Lambda permission already exists."
    }

    Write-Host "CONFIGURED: /$endpoint"
}

Write-Host "`nALL SIX ADDITIONAL REST ENDPOINTS CONFIGURED"
