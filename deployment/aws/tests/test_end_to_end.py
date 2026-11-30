import argparse
import json
import time
import urllib.request
import urllib.error
import urllib.parse
import statistics

import boto3
from botocore.auth import SigV4Auth
from botocore.awsrequest import AWSRequest

from test_websocket_api import connect


MODELS = [
    "autoencoder",
    "mahalanobis",
    "isolation_forest",
    "lr_baseline_1",
    "lr_baseline_5",
    "lr_selftrained_1",
    "lr_selftrained_5",
]

TIMINGS = {
    "REST": [],
    "WebSocket": [],
}


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def rest_request(session, base_url, endpoint, params=None):

    url = f"{base_url.rstrip('/')}/{endpoint}"

    if params:
        url += "?" + urllib.parse.urlencode(params)

    credentials = session.get_credentials()

    require(
        credentials is not None,
        "AWS credentials were not found."
    )

    credentials = credentials.get_frozen_credentials()

    request = AWSRequest(
        method="GET",
        url=url,
    )

    SigV4Auth(
        credentials,
        "execute-api",
        session.region_name,
    ).add_auth(request)

    signed_request = urllib.request.Request(
        url,
        headers=dict(request.headers),
        method="GET",
    )

    start = time.perf_counter()

    try:
        with urllib.request.urlopen(
            signed_request,
            timeout=35,
        ) as result:

            status = result.status
            body = result.read().decode("utf-8")

    except urllib.error.HTTPError as error:

        status = error.code
        body = error.read().decode("utf-8")

    elapsed = time.perf_counter() - start

    TIMINGS["REST"].append(elapsed)

    print(
        f"REST /{endpoint}: "
        f"HTTP {status}, {elapsed:.3f}s"
    )

    require(
        status == 200,
        f"REST request failed: {body}"
    )

    return json.loads(body)


def websocket_request(ws, action, params=None):

    message = {"action": action}

    if params:
        message.update(params)

    start = time.perf_counter()

    ws.send(json.dumps(message))

    response = json.loads(ws.recv())

    elapsed = time.perf_counter() - start

    TIMINGS["WebSocket"].append(elapsed)

    status = response.get("statusCode")

    print(
        f"WebSocket {action}: "
        f"Status {status}, {elapsed:.3f}s"
    )

    require(
        response.get("action") == action,
        "Unexpected WebSocket response action."
    )

    require(
        status == 200,
        f"WebSocket request failed: {response}"
    )

    require(
        "data" in response,
        "WebSocket response has no data."
    )

    return response["data"]


def compare_results(name, rest_data, websocket_data):

    require(
        rest_data == websocket_data,
        f"REST and WebSocket mismatch: {name}"
    )

    print(f"CONSISTENCY PASSED: {name}")


def validate_alerts(alerts, model):

    require(
        isinstance(alerts, list),
        f"Invalid alert response for {model}"
    )

    require(
        len(alerts) == 5,
        f"Expected five alerts for {model}"
    )

    for alert in alerts:

        for field in ("id", "score", "status"):

            require(
                field in alert and alert[field] is not None,
                f"Missing alert field: {field}"
            )

    print(f"ALERT VALIDATION PASSED: {model}")


def test_invalid_requests(ws):

    print("\n--- WebSocket error handling ---")

    invalid_messages = [
        json.dumps({"action": "invalidAction"}),
        json.dumps({
            "action": "getAlerts",
            "limit": 10000,
        }),
        "not-json",
    ]

    for message in invalid_messages:

        ws.send(message)

        response = json.loads(ws.recv())

        require(
            response.get("statusCode") == 400,
            f"Expected status 400: {response}"
        )

        print(f"VALIDATION PASSED: {message}")


def print_performance():

    print("\n--- Response time summary ---")

    for protocol, values in TIMINGS.items():

        if not values:
            continue

        print(f"\n{protocol}")
        print(f"Requests: {len(values)}")
        print(f"Minimum: {min(values):.3f}s")
        print(f"Maximum: {max(values):.3f}s")
        print(f"Average: {statistics.mean(values):.3f}s")
        print(f"Median: {statistics.median(values):.3f}s")


def main():

    parser = argparse.ArgumentParser()

    parser.add_argument("--rest-url", required=True)
    parser.add_argument("--websocket-url", required=True)
    parser.add_argument("--region", default="us-east-2")

    args = parser.parse_args()

    session = boto3.Session(
        region_name=args.region
    )

    ws = None

    try:

        ws = connect(
            args.websocket_url,
            args.region,
        )

        print("\n--- Health verification ---")

        rest_health = rest_request(
            session,
            args.rest_url,
            "health",
        )

        websocket_health = websocket_request(
            ws,
            "getHealth",
        )

        require(
            rest_health.get("status") == "ok",
            "Backend health check failed."
        )

        compare_results(
            "health",
            rest_health,
            websocket_health,
        )

        print("\n--- Model verification ---")

        rest_models = rest_request(
            session,
            args.rest_url,
            "models",
        )

        websocket_models = websocket_request(
            ws,
            "getModels",
        )

        require(
            isinstance(rest_models, list),
            "Expected a model list."
        )

        require(
            len(rest_models) == len(MODELS),
            "Unexpected number of models."
        )

        compare_results(
            "models",
            rest_models,
            websocket_models,
        )

        for model in MODELS:

            print(f"\n--- Testing model: {model} ---")

            params = {
                "model": model,
                "limit": 5,
            }

            rest_alerts = rest_request(
                session,
                args.rest_url,
                "alerts",
                params,
            )

            websocket_alerts = websocket_request(
                ws,
                "getAlerts",
                params,
            )

            validate_alerts(rest_alerts, model)
            validate_alerts(websocket_alerts, model)

            compare_results(
                f"alerts/{model}",
                rest_alerts,
                websocket_alerts,
            )

            params = {"model": model}

            rest_summary = rest_request(
                session,
                args.rest_url,
                "summary",
                params,
            )

            websocket_summary = websocket_request(
                ws,
                "getSummary",
                params,
            )

            compare_results(
                f"summary/{model}",
                rest_summary,
                websocket_summary,
            )

            print(
                "Summary:",
                json.dumps(rest_summary)
            )

            params = {
                "model": model,
                "buckets": 7,
            }

            rest_traffic = rest_request(
                session,
                args.rest_url,
                "traffic",
                params,
            )

            websocket_traffic = websocket_request(
                ws,
                "getTraffic",
                params,
            )

            compare_results(
                f"traffic/{model}",
                rest_traffic,
                websocket_traffic,
            )

        print("\n--- Investigation endpoint ---")

        rest_investigations = rest_request(
            session,
            args.rest_url,
            "investigations",
        )

        websocket_investigations = websocket_request(
            ws,
            "getInvestigations",
        )

        compare_results(
            "investigations",
            rest_investigations,
            websocket_investigations,
        )

        test_invalid_requests(ws)

        print_performance()

        print("\nALL END-TO-END API TESTS PASSED")

    finally:

        if ws is not None:

            ws.close()

            print("\nWEBSOCKET CONNECTION CLOSED")


if __name__ == "__main__":
    main()