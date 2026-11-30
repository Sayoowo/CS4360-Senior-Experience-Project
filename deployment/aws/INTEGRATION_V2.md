# Combined Backend Integration - V2

## Overview

The combined project integrates network-flow preprocessing, anomaly
detection, AI investigation, alert replay, investigation handoff,
dashboard functionality, Docker containerization, and AWS deployment.

The backend supports two recorded network-flow datasets:

- NSL-KDD: 22,544 demonstration records and seven selectable models.
- CICIDS2017: 25,037 demonstration records and four selectable models,
  including the AI agent.

The system processes recorded data rather than live network traffic.

## Investigation pipeline

1. A detection model produces anomaly scores and predictions.
2. The model adapter converts selected records into ingestion records.
3. Alert replay creates alerts and adds them to the investigation queue.
4. Alert handoff retrieves pending alerts.
5. The investigation agent supplies a verdict, confidence and explanation.
6. Investigation results are returned through the backend API.

The queue is request-local and in-memory. It is not persistent storage
or an asynchronous investigation worker.

## Docker

- Local image: cs4360-anomaly-backend:v2
- Image size: approximately 1.41 GB.
- Both datasets and all required model artifacts are included.
- Docker integration: 72 API checks passed.
- All 11 selectable models passed.
- Valid prediction requests passed for both datasets.
- Observed memory after testing: 513.2 MiB.
- Peak memory was not measured.

## AWS deployment

- Region: us-east-2
- ECS cluster: cs4360-anomaly-cluster
- ECS task definition: cs4360-anomaly-backend:2
- Fargate CPU: 512 units
- Fargate memory: 1024 MiB
- ECR image tag: v2
- Lambda proxy: cs4360-anomaly-backend-proxy

The previous v1 image and task definition remain available for rollback.

REST API and WebSocket connections retain AWS IAM authentication.
The backend is accessible through the Lambda proxy using private
networking and security group restrictions.

## API endpoints

| REST GET endpoint | WebSocket action |
|---|---|
| /health | getHealth |
| /datasets | getDatasets |
| /models | getModels |
| /summary | getSummary |
| /alerts | getAlerts |
| /traffic | getTraffic |
| /investigations | getInvestigations |

Dataset selection supports nslkdd and cicids2017.

Alert and investigation filtering supports top and uncertain.
WebSocket alert and investigation limits support 1 through 50.

The POST /predict endpoint is available locally but is not exposed
through the current AWS read-only proxy.

## Integration testing results

| Test | Result |
|---|---|
| Local regression tests before final verification | 138 passed |
| Local API integration | 69 checks passed |
| Docker API integration | 72 checks passed |
| AWS REST requests | 73 passed |
| AWS WebSocket requests | 74 passed |
| REST/WebSocket consistency | 70 passed |
| Invalid cloud requests | 7 passed |
| Selectable models verified | 11 |
| Offline REST checks | 7 passed |
| Offline WebSocket checks | 7 passed |
| Cloud API test duration | 24.56 seconds |

Invalid request checks are included in the REST and WebSocket totals.
Consistency comparisons exclude independently generated investigation
completion timestamps.

## Cloud model evaluation

| Dataset | Model | Flagged | Precision | Recall |
|---|---|---:|---:|---:|
| NSL-KDD | Autoencoder | 11650 | 0.9278 | 0.8423 |
| NSL-KDD | Mahalanobis | 11588 | 0.9379 | 0.8469 |
| NSL-KDD | Isolation Forest | 9326 | 0.9311 | 0.6766 |
| NSL-KDD | LR baseline 5 | 8652 | 0.9172 | 0.6184 |
| NSL-KDD | LR selftrained 5 | 8616 | 0.9155 | 0.6147 |
| NSL-KDD | LR baseline 1 | 8494 | 0.9152 | 0.6058 |
| NSL-KDD | LR selftrained 1 | 8463 | 0.9119 | 0.6013 |
| CICIDS2017 | Agent | 4484 | 0.9039 | 0.8176 |
| CICIDS2017 | Autoencoder | 3282 | 0.6907 | 0.4573 |
| CICIDS2017 | Mahalanobis | 3317 | 0.6892 | 0.4612 |
| CICIDS2017 | Isolation Forest | 2519 | 0.6082 | 0.3091 |

These metrics describe the recorded demonstration datasets.
They do not establish production detection performance.

## Shutdown and cost management

The temporary ECS task was stopped successfully with container exit
code zero. No running ECS tasks or ECS services remained.

The Lambda backend IP was cleared after testing.
Offline API requests correctly return HTTP or application status 503.

ECR images, API Gateway, Lambda configuration and ECS task definitions
are retained for future demonstrations.

AWS budgets are alerts rather than hard spending limits.
Retained resources may incur charges or consume AWS credits.

## Known limitations

- No live network capture or production traffic ingestion.
- No persistent investigation queue or investigation database.
- Legacy summary pending/completed counters are not persistent queue
  state measurements.
- Investigation confidence does not guarantee a correct verdict.
- Alert identifiers are scoped to individual datasets.
- Some preprocessing artifact tests produce scikit-learn version
  compatibility warnings.
- Cloud prediction requests are not exposed.
- Cloud frontend authentication and automatic WebSocket broadcasting
  are not implemented.
- Visual dashboard dataset switching requires final manual verification.
- Production load testing and peak memory measurement remain outstanding.
- Docker Desktop credential helper required a temporary authentication
  configuration workaround.
- Container vulnerability remediation has not been completed.
