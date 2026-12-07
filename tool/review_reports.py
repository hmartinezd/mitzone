#!/usr/bin/env python3
"""Open the restricted Mitzone report queue from a trusted terminal."""
import argparse
from getpass import getpass
import json
import re
import urllib.error
import urllib.request


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("project_url", help="Exact https://<project-ref>.supabase.co URL")
parser.add_argument("--before", help="created_at of last report on previous page")
parser.add_argument("--before-id", help="id of last report on previous page")
args = parser.parse_args()
if not re.fullmatch(r"https://[a-z]{20}\.supabase\.co", args.project_url):
    parser.error("Use the exact Supabase HTTPS project origin without a trailing slash.")
if bool(args.before) != bool(args.before_id):
    parser.error("Supply both --before and --before-id to paginate.")
key = getpass("Client publishable key (not a service or legacy secret key): ")
if not key.startswith("sb_publishable_"):
    parser.error("Only a client publishable key is accepted.")
opener = urllib.request.build_opener(NoRedirect())

def post(path, payload, token=None):
    headers = {"apikey": key, "Content-Type": "application/json"}
    if token:
        headers["Authorization"] = "Bearer " + token
    req = urllib.request.Request(args.project_url + path, json.dumps(payload).encode(), headers)
    with opener.open(req, timeout=15) as rsp:
        return json.load(rsp)

try:
    session = post("/auth/v1/token?grant_type=password", {
        "email": input("Authorized staff account: ").strip(),
        "password": getpass("Staff account password: "),
    })
    rows = post("/rest/v1/rpc/list_mitzone_reports", {
        "p_limit": 30, "p_before": args.before, "p_before_id": args.before_id,
    }, session["access_token"])
except urllib.error.HTTPError as exc:
    raise SystemExit(f"Review request denied or failed (HTTP {exc.code}). No data displayed.") from None
except (urllib.error.URLError, KeyError, ValueError, TimeoutError):
    raise SystemExit("Review service unavailable. No data displayed.") from None

# JSON encoding also escapes terminal controls embedded in submitted text.
print(json.dumps(rows, ensure_ascii=True, indent=2))
