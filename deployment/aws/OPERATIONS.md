# Backend Operations Guide

## Prerequisites

- Access to the project repository.
- Python 3.12 or a compatible testing environment.
- Docker Desktop for local container execution.
- AWS CLI configured with authorized account access.
- Python packages boto3, botocore with CRT support, and websocket-client.
- Access to the existing AWS deployment resources.

The cloud testing scripts target the project's existing AWS development environment. They do not automatically provision an independent AWS environment for another account.

## Local Docker Execution

From the repository root, build the backend image:

```powershell
docker build -f Dockerfile.backend -t cs4360-anomaly-backend:local .
```

Start the backend container:

```powershell
docker run --rm -d --name cs4360-backend-local -p 127.0.0.1:8002:8000 cs4360-anomaly-backend:local
```

Verify backend health:

```powershell
Invoke-RestMethod "http://127.0.0.1:8002/health"
```

View supported models:

```powershell
Invoke-RestMethod "http://127.0.0.1:8002/models"
```

Retrieve anomaly alerts:

```powershell
Invoke-RestMethod "http://127.0.0.1:8002/alerts?model=autoencoder&limit=5"
```

View container logs:

```powershell
docker logs cs4360-backend-local
```

Stop the local container:

```powershell
docker stop cs4360-backend-local
```

## AWS Authentication

Authenticate using an authorized AWS account session:

```powershell
aws login --region us-east-2
aws sts get-caller-identity --no-cli-pager
```

## Automated Cloud Testing

From the repository root:

```powershell
$env:AWS_PAGER = ""
Set-ExecutionPolicy -Scope Process -ExecutionPolicy RemoteSigned

& "deployment\aws\tests\test-cloud-end-to-end.ps1"
```

The script performs the following operations:

1. Verifies AWS authentication and deployment configuration.
2. Checks that no existing backend tasks or services are running.
3. Checks reported AWS spending.
4. Launches one temporary Fargate task.
5. Waits for the backend to become healthy.
6. Configures Lambda with the task's private IP address.
7. Verifies Lambda-to-backend connectivity.
8. Executes REST and WebSocket integration tests.
9. Compares returned data.
10. Retrieves CloudWatch logs.
11. Attempts to stop the Fargate task and clear Lambda configuration.

Running the cloud test may incur AWS resource charges.

## Independent Shutdown Verification

Check the ECS cluster:

```powershell
aws ecs describe-clusters `
    --clusters cs4360-anomaly-cluster `
    --region us-east-2 `
    --query "clusters[].{Running:runningTasksCount,Pending:pendingTasksCount,Services:activeServicesCount}" `
    --no-cli-pager
```

Expected values are zero for running tasks, pending tasks, and services.

Check Lambda configuration:

```powershell
aws lambda get-function-configuration `
    --function-name cs4360-anomaly-backend-proxy `
    --region us-east-2 `
    --query "{State:State,LastUpdateStatus:LastUpdateStatus,Environment:Environment}" `
    --no-cli-pager
```

Expected state:

- State: Active
- LastUpdateStatus: Successful
- Environment: Null or empty

## Emergency Cleanup

If automated cleanup fails, list the existing tasks:

```powershell
aws ecs list-tasks `
    --cluster cs4360-anomaly-cluster `
    --region us-east-2 `
    --no-cli-pager
```

Identify the task created by the current testing session before stopping it.

```powershell
aws ecs stop-task `
    --cluster cs4360-anomaly-cluster `
    --task "<TEST_TASK_ARN>" `
    --region us-east-2 `
    --no-cli-pager
```

Wait for the identified task to stop:

```powershell
aws ecs wait tasks-stopped `
    --cluster cs4360-anomaly-cluster `
    --tasks "<TEST_TASK_ARN>" `
    --region us-east-2 `
    --no-cli-pager
```

If the Lambda environment contains the temporary backend IP address from the failed test, and no other configuration is required, clear it:

```powershell
'{"Variables":{}}' |
    Set-Content "deployment\aws\config\lambda-backend-environment.json" -Encoding ASCII

aws lambda update-function-configuration `
    --function-name cs4360-anomaly-backend-proxy `
    --environment "file://deployment/aws/config/lambda-backend-environment.json" `
    --region us-east-2 `
    --no-cli-pager

aws lambda wait function-updated-v2 `
    --function-name cs4360-anomaly-backend-proxy `
    --region us-east-2 `
    --no-cli-pager
```

Repeat the independent shutdown verification.

## Budget Monitoring

```powershell
$accountId = aws sts get-caller-identity `
    --query Account `
    --output text `
    --no-cli-pager

aws budgets describe-budget `
    --account-id $accountId `
    --budget-name "NetworkAnomaly-ZeroSpend-Alert" `
    --region us-east-1 `
    --query "Budget.{Name:BudgetName,Limit:BudgetLimit,CalculatedSpend:CalculatedSpend}" `
    --no-cli-pager
```

## Important Operational Notes

- Do not leave Fargate running unnecessarily.
- Do not reuse a private IP address from a previous task.
- Do not commit AWS credentials or temporary authentication tokens.
- Do not assume automatic cleanup succeeded without independently verifying it.
- HTTP 503 responses are expected when the cloud backend is intentionally offline.
- API Gateway, ECR, Lambda, and CloudWatch resources remain configured after Fargate shutdown and may still incur applicable charges.
## Required Local Dataset

Before building Dockerfile.backend, obtain the NSL-KDD test
dataset and place it at:

    data/raw/KDDTest+.txt

Raw datasets are intentionally excluded from Git.

Verify that the required dataset exists:

    Test-Path "data\raw\KDDTest+.txt"

The expected result is True.

The backend Docker build also requires the trained model
artifacts in the artifacts directory.

The AWS configuration files target the existing project
environment and must be adapted for other AWS accounts.

## Initialize Temporary Lambda Configuration

Before running cloud tests in a fresh repository clone,
create the temporary environment configuration:

```powershell
'{"Variables":{}}' |
    Set-Content "deployment\aws\config\lambda-backend-environment.json" -Encoding ASCII
```

This generated file is intentionally excluded from Git.
Never reuse a backend IP address from a previous test.
