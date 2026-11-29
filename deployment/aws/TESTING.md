# Cloud Integration Testing Results

## Test Date

November 29, 2026

## Objective

Verify that the containerized anomaly detection backend can be deployed to AWS and accessed through authenticated REST and WebSocket APIs.

## Testing Environment

- AWS region: us-east-2
- Deployment stage: dev
- ECS Fargate CPU: 0.5 vCPU
- ECS Fargate memory: 1 GB
- Backend dataset: NSL-KDD
- Dataset records: 22,544
- Supported models: 7

## Automated Testing Scripts

| Script | Purpose |
|---|---|
| test_rest_api.py | Authenticated REST API requests |
| test_websocket_api.py | Authenticated WebSocket requests |
| test-cloud-rest.ps1 | Automated REST cloud integration testing |
| test-cloud-websocket.ps1 | Automated WebSocket cloud integration testing |
| test_end_to_end.py | REST and WebSocket integration and consistency testing |
| test-cloud-end-to-end.ps1 | Complete cloud testing lifecycle |

## Final Integration Results

| Test | Result |
|---|---|
| AWS authentication | Passed |
| Fargate deployment | Passed |
| Container health verification | Passed |
| Lambda-to-backend connectivity | Passed |
| REST API requests | 24/24 passed |
| WebSocket API requests | 24/24 passed |
| Model coverage | 7/7 models |
| REST and WebSocket consistency | 24/24 comparisons passed |
| Invalid WebSocket requests | 3/3 passed |
| CloudWatch log verification | Passed |
| Fargate shutdown | Passed |
| Lambda environment cleanup | Passed |
| Offline REST endpoint verification | 6/6 passed |
| Offline WebSocket verification | Passed |

## Endpoint Coverage

The health, models, and investigations endpoints were each tested once per protocol.

The alerts, summary, and traffic endpoints were each tested for all seven supported models.

A total of 48 successful API requests were completed during the final integration test.

## Model Results

| Model | Flagged Records | Precision | Recall |
|---|---:|---:|---:|
| Autoencoder | 11,650 | 0.9278 | 0.8423 |
| Mahalanobis | 11,588 | 0.9379 | 0.8469 |
| Isolation Forest | 9,326 | 0.9311 | 0.6766 |
| Logistic Regression Baseline 1 | 8,494 | 0.9152 | 0.6058 |
| Logistic Regression Baseline 5 | 8,652 | 0.9172 | 0.6184 |
| Logistic Regression Self-trained 1 | 8,463 | 0.9119 | 0.6013 |
| Logistic Regression Self-trained 5 | 8,616 | 0.9155 | 0.6147 |

These values were returned by the deployed backend during integration testing. Each model processed the same 22,544 recorded network connection records.

## API Performance

| Measurement | REST | WebSocket |
|---|---:|---:|
| Successful requests | 24 | 24 |
| Minimum response time | 174 ms | 67 ms |
| Maximum response time | 482 ms | 105 ms |
| Average response time | 221 ms | 80 ms |
| Median response time | 190 ms | 76 ms |

The established WebSocket connection demonstrated approximately 63.8% lower average measured request latency during this testing session.

These measurements represent sequential integration testing. They do not establish production performance, concurrent user capacity, or guaranteed response times. REST requests were performed before equivalent WebSocket requests, which may have benefited WebSocket measurements through backend caching. WebSocket connection establishment was not included in the request timing.

## Error Handling

The WebSocket API successfully rejected:

- Unsupported actions.
- Alert limits outside the supported range.
- Malformed JSON messages.

All three invalid requests returned application status code 400.

## Resource Cleanup

Following integration testing:

- The temporary Fargate task was stopped.
- Running ECS tasks: 0.
- Pending ECS tasks: 0.
- Active ECS services: 0.
- The temporary Lambda backend IP address was removed.
- All six REST endpoints returned the expected HTTP 503 response.
- The authenticated WebSocket API returned the expected application status code 503.

## Cost Verification

At the time of final verification, AWS Budgets reported:

- Actual spending: $0.00.
- Forecasted spending: $0.00.
- Monthly budget limit: $1.00.

Reported spending may be affected by credits and delayed billing updates. The configured budget is a monitoring mechanism, not a hard spending cap.

## Testing Limitations

The final integration test verifies cloud infrastructure, model access, API communication, response consistency, error handling, and resource cleanup.

It does not verify live network traffic collection, production load capacity, browser-based cloud authentication, automatic WebSocket broadcasting, or completed AI investigation functionality.

## Conclusion

All planned final cloud integration tests passed. The Dockerized anomaly detection backend successfully communicated through both AWS API interfaces and returned consistent results for all seven supported models.