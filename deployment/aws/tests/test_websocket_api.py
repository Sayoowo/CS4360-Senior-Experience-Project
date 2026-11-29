import argparse
import json
from urllib.parse import urlsplit, urlunsplit

import boto3
import websocket

from botocore.auth import SigV4Auth
from botocore.awsrequest import AWSRequest


MODELS = [
    "autoencoder",
    "mahalanobis",
    "isolation_forest",
    "lr_baseline_1",
    "lr_baseline_5",
    "lr_selftrained_1",
    "lr_selftrained_5",
]


def connect(url, region):

    session = boto3.Session(region_name=region)

    credentials = session.get_credentials()

    if credentials is None:
        raise RuntimeError("AWS credentials were not found")

    credentials = credentials.get_frozen_credentials()

    parsed = urlsplit(url)

    signing_url = urlunsplit((
        "https",
        parsed.netloc,
        parsed.path or "/",
        parsed.query,
        ""
    ))

    request = AWSRequest(
        method="GET",
        url=signing_url,
        headers={"Host": parsed.netloc}
    )

    SigV4Auth(
        credentials,
        "execute-api",
        region
    ).add_auth(request)

    headers = [
        f"{key}: {value}"
        for key, value in request.headers.items()
        if key.lower() != "host"
    ]

    connection = websocket.create_connection(
        url,
        header=headers,
        timeout=35
    )

    print("AUTHENTICATED WEBSOCKET CONNECTED")

    return connection


def send_request(connection, message):

    print("\nSending:")
    print(json.dumps(message, indent=4))

    connection.send(json.dumps(message))

    raw_response = connection.recv()

    if not raw_response:
        raise RuntimeError("Empty WebSocket response")

    result = json.loads(raw_response)

    print("Received:")
    print(json.dumps(result, indent=4))

    if not isinstance(result, dict):
        raise RuntimeError("Unexpected response format")

    return result


def require(condition, message):

    if not condition:
        raise RuntimeError(message)


def check_response(result, action, status):

    require(
        result.get("action") == action,
        f"Unexpected action for {action}"
    )

    require(
        result.get("statusCode") == status,
        f"Unexpected status for {action}: {result}"
    )

    return result.get("data")


def test_offline(connection):

    result = send_request(connection, {
        "action": "getAlerts",
        "model": "autoencoder",
        "limit": 5
    })

    data = check_response(
        result,
        "getAlerts",
        503
    )

    require(
        isinstance(data, dict)
        and data.get("error") == "Backend is not configured",
        "Unexpected offline response"
    )

    print("\nOFFLINE WEBSOCKET TEST PASSED")


def test_models(connection):

    for model in MODELS:

        result = send_request(connection, {
            "action": "getAlerts",
            "model": model,
            "limit": 5
        })

        alerts = check_response(
            result,
            "getAlerts",
            200
        )

        require(
            isinstance(alerts, list)
            and len(alerts) == 5,
            f"Unexpected alert count for {model}"
        )

        for alert in alerts:

            require(
                isinstance(alert, dict)
                and all(
                    key in alert
                    for key in ["id", "score", "status"]
                ),
                f"Invalid alert format for {model}"
            )

        print(f"PASSED: {model}")

    print("\nALL SEVEN WEBSOCKET MODEL REQUESTS PASSED")


def test_actions(connection):

    requests = [
        {"action": "getHealth"},
        {"action": "getModels"},
        {
            "action": "getSummary",
            "model": "autoencoder"
        },
        {
            "action": "getTraffic",
            "model": "autoencoder",
            "buckets": 7
        },
        {"action": "getInvestigations"}
    ]

    for message in requests:

        action = message["action"]

        result = send_request(connection, message)

        data = check_response(
            result,
            action,
            200
        )

        require(
            data is not None,
            f"Missing response data for {action}"
        )

        if action == "getHealth":

            require(
                isinstance(data, dict)
                and data.get("status") == "ok",
                "Unexpected backend health response"
            )

        if action == "getModels":

            require(
                isinstance(data, list)
                and len(data) == 7,
                "Unexpected model count"
            )

        print(f"PASSED: {action}")

    result = send_request(connection, {
        "action": "invalidAction"
    })

    require(
        result.get("statusCode") == 400,
        "Invalid action was not rejected"
    )

    print("PASSED: Invalid action rejection")

    result = send_request(connection, {
        "action": "getAlerts",
        "limit": 10000
    })

    require(
        result.get("statusCode") == 400,
        "Invalid alert limit was not rejected"
    )

    print("PASSED: Invalid limit rejection")

    print("\nALL ADDITIONAL WEBSOCKET ACTIONS PASSED")


def main():

    parser = argparse.ArgumentParser()

    parser.add_argument("url")

    parser.add_argument(
        "--region",
        default="us-east-2"
    )

    parser.add_argument(
        "--mode",
        choices=["offline", "models", "actions"],
        required=True
    )

    args = parser.parse_args()

    connection = connect(
        args.url,
        args.region
    )

    try:

        if args.mode == "offline":
            test_offline(connection)

        elif args.mode == "models":
            test_models(connection)

        elif args.mode == "actions":
            test_actions(connection)

    finally:

        connection.close()

        print("\nWEBSOCKET CONNECTION CLOSED")


if __name__ == "__main__":
    main()