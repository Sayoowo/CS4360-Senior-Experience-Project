# AWS Deployment and Architecture

## Project

CS4360 Senior Experience — Network Anomaly Detection and Automated Threat Analysis

## Deployment Objective

The objective of the AWS deployment is to provide a cloud-hosted anomaly detection backend capable of processing recorded network data, executing trained machine learning models, and returning detection results through authenticated REST and WebSocket APIs.

## System Architecture

The backend is packaged into a Docker container and stored in Amazon Elastic Container Registry (ECR). Amazon Elastic Container Service (ECS) with AWS Fargate runs the container when cloud testing is required.

Amazon API Gateway provides REST and WebSocket interfaces. AWS Lambda acts as a proxy between API Gateway and the containerized FastAPI backend.

The communication flow is:

1. An authenticated client submits an API request.
2. API Gateway receives the request.
3. AWS Lambda validates or forwards the request.
4. Lambda communicates with the backend using its private IP address.
5. The FastAPI backend processes the request using recorded network data and trained model artifacts.
6. The response is returned to the client through the requested API.

## AWS Services

| Service | Responsibility |
|---|---|
| Amazon ECR | Stores the backend Docker image |
| Amazon ECS | Manages backend container tasks |
| AWS Fargate | Provides container execution resources |
| Amazon API Gateway | Provides REST and WebSocket interfaces |
| AWS Lambda | Proxies requests to the private backend |
| Amazon VPC | Provides network isolation and connectivity |
| AWS IAM | Controls authentication and service permissions |
| Amazon CloudWatch | Stores application and infrastructure logs |
| AWS Budgets | Monitors reported AWS spending |

## Deployment Configuration

- AWS region: us-east-2
- Deployment stage: dev
- ECS cluster: cs4360-anomaly-cluster
- ECS task definition: cs4360-anomaly-backend:1
- ECR repository: cs4360-anomaly-backend
- Container image tag: v1
- Lambda function: cs4360-anomaly-backend-proxy
- Backend application port: 8000
- Fargate CPU allocation: 0.5 vCPU
- Fargate memory allocation: 1 GB
- Lambda runtime: Python 3.13
- Lambda memory allocation: 128 MB
- Lambda timeout: 25 seconds
- CloudWatch log retention: 7 days

## Docker Containerization

The backend Docker image contains the Python runtime, application dependencies, FastAPI application, trained model artifacts, and recorded NSL-KDD test dataset.

The backend dependency configuration uses a scikit-learn version compatible with the saved model artifacts.

The container provides a consistent execution environment for local development and AWS deployment.

## API Interfaces

| REST Endpoint | HTTP Method | WebSocket Action |
|---|---|---|
| /health | GET | getHealth |
| /models | GET | getModels |
| /alerts | GET | getAlerts |
| /summary | GET | getSummary |
| /traffic | GET | getTraffic |
| /investigations | GET | getInvestigations |

REST requests require AWS IAM authentication. WebSocket connections require an authenticated AWS IAM handshake.

## Supported Models

- Autoencoder
- Mahalanobis Distance
- Isolation Forest
- Logistic Regression Baseline 1
- Logistic Regression Baseline 5
- Logistic Regression Self-trained 1
- Logistic Regression Self-trained 5

## Data Source

The deployed backend uses the NSL-KDD test dataset containing 22,544 recorded network connection records.

The current deployment does not capture live network traffic.

## Network Security

The backend security group permits inbound TCP traffic on port 8000 from the Lambda security group.

The Fargate task receives a public IP address for outbound service connectivity, but its backend application port is not publicly exposed through its configured inbound security group rules.

Lambda communicates with the backend using its private IP address.

## Deployment Lifecycle

The backend is deployed temporarily for testing rather than maintained as a continuously running ECS service.

Automated scripts launch a Fargate task, verify its health, configure Lambda connectivity, execute API tests, retrieve logs, stop the task, and clear the temporary Lambda environment configuration.

Independent shutdown verification is performed after testing to minimize unnecessary resource usage.

## Deployment Status

The Dockerized backend, AWS infrastructure, REST API, WebSocket API, and end-to-end cloud integration have been successfully tested.

The backend is intentionally offline when testing is not being performed.

This deployment represents a validated academic development environment rather than a production-ready, continuously available cybersecurity platform.

See TESTING.md, OPERATIONS.md, and SECURITY.md for additional information.