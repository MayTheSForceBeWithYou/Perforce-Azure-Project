#!/usr/bin/env python3
"""Uploads a build's outputs to Blob storage with the agent VM's managed identity.

    python tools/publish.py --out out        (the pipeline runs this after every build)

Reads out/build-info.json and uploads:
    artifacts/lantern-keeper/cl<changelist>/b<build>/<package>.zip    (successful builds)
    build-metadata/lantern-keeper/b<build>-cl<changelist>.json       (every build)

No keys and no SAS: the token comes from the instance metadata service (IMDS), which only
answers inside the VM, for the VM's own identity. That identity has Storage Blob Data
Contributor on these two containers and nothing else (terraform/core/rbac.tf).
Needs STORAGE_ACCOUNT in the environment (Jenkins sets it for every agent).
"""
import argparse
import json
import os
import pathlib
import sys
import urllib.parse
import urllib.request

IMDS = "http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=https%3A%2F%2Fstorage.azure.com%2F"
API_VERSION = "2023-11-03"


def get_token(opener=urllib.request.urlopen):
    req = urllib.request.Request(IMDS, headers={"Metadata": "true"})
    with opener(req, timeout=10) as resp:
        return json.load(resp)["access_token"]


def blob_url(account, container, name):
    return f"https://{account}.blob.core.windows.net/{container}/{urllib.parse.quote(name)}"


def plan(info, out):
    """[(container, blob name, local file, content type)] for this build."""
    project, cl, build = info["project"], info["changelist"], info["build_number"]
    uploads = []
    if info.get("result") == "SUCCESS" and info.get("package"):
        uploads.append(("artifacts", f"{project}/cl{cl}/b{build}/{info['package']}", out / info["package"], "application/zip"))
    uploads.append(("build-metadata", f"{project}/b{build}-cl{cl}.json", out / "build-info.json", "application/json"))
    return uploads


def put_blob(url, data, content_type, token, opener=urllib.request.urlopen):
    req = urllib.request.Request(url, data=data, method="PUT", headers={
        "Authorization": f"Bearer {token}",
        "x-ms-version": API_VERSION,
        "x-ms-blob-type": "BlockBlob",
        "x-ms-blob-content-type": content_type,
        "Content-Length": str(len(data)),
    })
    with opener(req, timeout=300) as resp:
        if resp.status != 201:
            raise RuntimeError(f"PUT {url} returned {resp.status}")


def main(argv=None, opener=urllib.request.urlopen):
    parser = argparse.ArgumentParser(description="Publish build outputs to Blob storage.")
    parser.add_argument("--out", type=pathlib.Path, default=pathlib.Path("out"))
    parser.add_argument("--account", default=os.environ.get("STORAGE_ACCOUNT", ""))
    args = parser.parse_args(argv)
    if not args.account:
        print("STORAGE_ACCOUNT isn't set: nothing published.")
        return 1
    info = json.loads((args.out / "build-info.json").read_text(encoding="utf-8"))
    token = get_token(opener)
    # Try every upload even if one fails: build-metadata is the build's record and must be
    # published even when the package can't be (separate containers, separate roles).
    failures = []
    for container, name, path, content_type in plan(info, args.out):
        url = blob_url(args.account, container, name)
        try:
            put_blob(url, path.read_bytes(), content_type, token, opener)
            print(f"Published {url}")
        except Exception as exc:  # report it, then try the next upload
            failures.append(f"{url}: {exc}")
            print(f"publish failed: {url}: {exc}", file=sys.stderr)
    return 1 if failures else 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:  # say why, then fail the step
        print(f"publish failed: {exc}", file=sys.stderr)
        sys.exit(1)
