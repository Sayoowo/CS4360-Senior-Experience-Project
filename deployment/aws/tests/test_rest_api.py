import argparse
import json
import urllib.request
import urllib.error

import boto3

from botocore.auth import SigV4Auth
from botocore.awsrequest import AWSRequest


def main():

    parser = argparse.ArgumentParser()

    parser.add_argument("url")

    parser.add_argument(
        "--region",
        default="us-east-2"
    )

    args = parser.parse_args()

    session = boto3.Session(
        region_name=args.region
    )

    credentials = session.get_credentials()

    if credentials is None:
        raise RuntimeError(
            "AWS credentials were not found"
        )

    credentials = credentials.get_frozen_credentials()

    request = AWSRequest(
        method="GET",
        url=args.url
    )

    SigV4Auth(
        credentials,
        "execute-api",
        args.region
    ).add_auth(request)

    signed_request = urllib.request.Request(
        args.url,
        headers=dict(request.headers),
        method="GET"
    )

    try:

        with urllib.request.urlopen(
            signed_request,
            timeout=35
        ) as result:

            status = result.status

            body = result.read().decode("utf-8")

    except urllib.error.HTTPError as error:

        status = error.code

        body = error.read().decode("utf-8")

    print(f"HTTP Status: {status}")

    try:

        print(
            json.dumps(
                json.loads(body),
                indent=4
            )
        )

    except json.JSONDecodeError:

        print(body)


if __name__ == "__main__":
    main()