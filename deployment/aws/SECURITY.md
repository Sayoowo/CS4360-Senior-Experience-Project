# AWS Security and API Configuration

## Project

CS4360 Senior Experience
Network Anomaly Detection and Automated Threat Analysis

## Deployment Architecture

Authenticated Client
    -> AWS API Gateway
    -> AWS Lambda Proxy
    -> Private ECS Fargate Backend
    -> Dockerized FastAPI Application
    -> Anomaly Detection Models

## AWS Configuration

Region: us-east-2
Deployment Stage: dev

## REST API

All six supported read-only endpoints are configured
to use AWS IAM authentication.

- GET /health
- GET /models
- GET /summary
- GET /alerts
- GET /traffic
- GET /investigations

The REST API uses AWS Lambda proxy integration.

## WebSocket API

Authentication is enforced on the connection route
using AWS IAM.

Supported actions:

- getHealth
- getModels
- getSummary
- getAlerts
- getTraffic
- getInvestigations

The WebSocket API supports authenticated
request-response communication.

Automatic alert broadcasting is not implemented.

## Lambda Security

The Lambda proxy uses a dedicated execution role
and VPC connectivity.

API Gateway invocation permissions are scoped
to the intended API, stage, and route.

The backend private IP is configured temporarily
during cloud testing and removed after shutdown.

## Network Security

The Fargate backend is intended to accept inbound
TCP port 8000 traffic only from the Lambda
security group.

The backend uses a public IP for outbound
connectivity during temporary cloud testing.

Public inbound access to the backend is prohibited
by the intended security group configuration.

## Container Security

The container image is stored in a private
Amazon ECR repository.

Repository configuration includes:

- Immutable image tags
- Scan on push
- Encryption at rest

Previously identified vulnerability findings:

- CVE-2026-124851: libzstd
- CVE-2026-91094: dpkg

These findings require review and are not
considered remediated.

## Request Validation

The Lambda proxy restricts supported endpoints
and HTTP methods.

WebSocket messages are validated for supported
actions and parameter types.

WebSocket alert limits are restricted to
integers between 1 and 50.

## Cost Management

Fargate tasks are launched temporarily for testing.

No continuously running ECS service is required
for the current testing workflow.

A monthly AWS budget of $1.00 is configured.

Budget alerts are not hard spending limits.

## Current Limitations

- Frontend cloud authentication is not implemented.
- Automatic WebSocket alert broadcasting is not implemented.
- AI investigation integration is incomplete.
- The backend uses recorded network data.
- Backend availability requires a running Fargate task.
- Container vulnerability remediation remains subject to review.
- Production load testing has not been completed.

## Verification Status

REST and WebSocket integration tests were completed
during Steps 5.4 and 5.6.

Expanded REST endpoint configuration and security
verification are performed during Step 5.7.

Final cloud testing is performed during Step 6.

## Final Security and Integration Verification — November 29, 2026

The final cloud integration test successfully verified authenticated REST and WebSocket communication, Lambda-to-backend connectivity, consistent API responses, and controlled backend shutdown.

The WebSocket request validation tests successfully rejected unsupported actions, excessive alert limits, and malformed JSON messages.

Following testing, the temporary Fargate task was stopped and the Lambda backend environment configuration was cleared.

### Outstanding Container Vulnerability Findings

The ECR image scan reported two findings:

| Vulnerability | Package | Reported Severity |
|---|---|---|
| CVE-2026-124851 | libzstd | Undefined |
| CVE-2026-91094 | dpkg | Medium |

These findings have not been remediated. The container image should be reviewed, updated, rebuilt, and rescanned before production deployment.

### Remaining Limitations

- Browser-based AWS authentication has not been integrated into the frontend dashboard.
- The WebSocket API supports authenticated request-response communication but does not automatically broadcast new alerts.
- The AI investigation endpoint exists, but completed AI investigation functionality has not been verified.
- The backend uses recorded network data rather than live network traffic.
- The deployment uses a temporary Fargate task instead of a continuously available ECS service.
- Production load testing and concurrent request capacity have not been evaluated.
- Custom API throttling and comprehensive production request validation have not been implemented or fully verified.
- The AWS budget provides spending monitoring rather than automatic enforcement of a spending limit.
- The current deployment scripts contain environment-specific AWS resource identifiers and require authorized account access.

### Final Assessment

The AWS deployment is suitable for controlled academic demonstrations and development integration testing. Additional security remediation, authentication integration, operational automation, and performance testing are required before production use.