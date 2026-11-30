import json
import os
import urllib.request
import urllib.error
import urllib.parse
import ipaddress


ALLOWED_ROUTES = {
    "/health",
    "/datasets",
    "/models",
    "/summary",
    "/alerts",
    "/traffic",
    "/investigations",
}


WEBSOCKET_ACTIONS = {
    "getHealth": "/health",
    "getDatasets": "/datasets",
    "getModels": "/models",
    "getSummary": "/summary",
    "getAlerts": "/alerts",
    "getTraffic": "/traffic",
    "getInvestigations": "/investigations",
}


def response(status_code, body):
    return {
        "statusCode": status_code,
        "headers": {
            "Content-Type": "application/json"
        },
        "body": json.dumps(body),
    }


def backend_request(method, path, query_params=None):

    if method != "GET":
        return response(405, {
            "error": "Method not allowed"
        })

    if path not in ALLOWED_ROUTES:
        return response(404, {
            "error": "Endpoint not found"
        })

    backend_ip = os.environ.get("BACKEND_PRIVATE_IP")

    if not backend_ip:
        return response(503, {
            "error": "Backend is not configured"
        })

    try:
        address = ipaddress.IPv4Address(backend_ip)

        if address not in ipaddress.IPv4Network("172.31.0.0/16"):
            raise ValueError("Invalid backend address")

    except ValueError:
        return response(503, {
            "error": "Invalid backend configuration"
        })

    query_string = urllib.parse.urlencode(query_params or {})

    url = f"http://{backend_ip}:8000{path}"

    if query_string:
        url += f"?{query_string}"

    try:

        request = urllib.request.Request(
            url,
            method="GET"
        )

        with urllib.request.urlopen(request, timeout=20) as result:

            body = result.read().decode("utf-8")

            return {
                "statusCode": result.status,
                "headers": {
                    "Content-Type": "application/json"
                },
                "body": body,
            }

    except urllib.error.HTTPError as error:

        return {
            "statusCode": error.code,
            "headers": {
                "Content-Type": "application/json"
            },
            "body": error.read().decode("utf-8"),
        }

    except Exception as error:

        print(f"Backend request failed: {error}")

        return response(503, {
            "error": "Backend is unavailable"
        })


def websocket_request(event):

    try:
        message = json.loads(event.get("body") or "{}")

    except (json.JSONDecodeError, TypeError):

        return response(200, {
            "statusCode": 400,
            "error": "Invalid JSON message"
        })

    if not isinstance(message, dict):

        return response(200, {
            "statusCode": 400,
            "error": "Message must be a JSON object"
        })

    action = message.get("action")

    if not isinstance(action, str) or action not in WEBSOCKET_ACTIONS:

        return response(200, {
            "statusCode": 400,
            "error": "Unsupported WebSocket action",
            "supportedActions": list(WEBSOCKET_ACTIONS)
        })

    path = WEBSOCKET_ACTIONS[action]

    query_params = {}

    if "dataset" in message:

        if message["dataset"] not in ("nslkdd", "cicids2017"):
            return response(200, {
                "statusCode": 400,
                "error": "Invalid dataset"
            })

        query_params["dataset"] = message["dataset"]

    if "focus" in message:

        if message["focus"] not in ("top", "uncertain"):
            return response(200, {
                "statusCode": 400,
                "error": "Invalid focus"
            })

        query_params["focus"] = message["focus"]

    if "model" in message:

        if not isinstance(message["model"], str):
            return response(200, {
                "statusCode": 400,
                "error": "Invalid model"
            })

        query_params["model"] = message["model"]

    if action in {"getAlerts", "getInvestigations"}:

        limit = message.get("limit", 5)

        if type(limit) is not int or not 1 <= limit <= 50:

            return response(200, {
                "statusCode": 400,
                "error": "Limit must be an integer from 1 to 50"
            })

        query_params["limit"] = limit

    if action == "getTraffic" and "buckets" in message:

        buckets = message["buckets"]

        if type(buckets) is not int or not 1 <= buckets <= 50:

            return response(200, {
                "statusCode": 400,
                "error": "Buckets must be an integer from 1 to 50"
            })

        query_params["buckets"] = buckets

    result = backend_request(
        method="GET",
        path=path,
        query_params=query_params
    )

    try:
        data = json.loads(result["body"])

    except (json.JSONDecodeError, TypeError):
        data = result["body"]

    message_body = {
        "action": action,
        "statusCode": result["statusCode"],
        "data": data,
    }

    if len(json.dumps(message_body).encode("utf-8")) > 30000:

        return response(200, {
            "action": action,
            "statusCode": 413,
            "error": "Response too large"
        })

    return response(200, message_body)


def lambda_handler(event, context):

    request_context = event.get("requestContext") or {}

    event_type = request_context.get("eventType")

    if event_type == "MESSAGE":
        return websocket_request(event)

    if event_type in {"CONNECT", "DISCONNECT"}:
        return response(200, {"status": "ok"})

    method = event.get("httpMethod", "GET")
    path = event.get("path", "/health")

    query_params = event.get("queryStringParameters") or {}

    return backend_request(
        method=method,
        path=path,
        query_params=query_params
    )