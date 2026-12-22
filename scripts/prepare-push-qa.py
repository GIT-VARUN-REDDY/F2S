"""Validate non-production push QA inputs without printing client config."""
import json
import os
import pathlib
import sys
import urllib.parse

PACKAGE = "app.pairzee.pairzee.pushqa"
PRODUCTION_HOSTS = {
    "f2s-3xfa.onrender.com",
    "find2some.vercel.app",
    "pairzee.vercel.app",
    "pairzee.vercel.com",
}

def validate(raw: str, api: str, project: str):
    try:
        config = json.loads(raw)
        assert config["project_info"]["project_id"] == project and project
        assert config["project_info"]["project_number"]
        android = [
            c for c in config["client"]
            if c["client_info"].get("android_client_info", {}).get("package_name") == PACKAGE
        ]
        assert len(android) == 1
        assert android[0]["client_info"]["mobilesdk_app_id"]
        assert any(k.get("current_key") for k in android[0]["api_key"])
    except (ValueError, KeyError, TypeError, AssertionError, AttributeError):
        sys.exit("Provide google-services.json for the configured QA Firebase project and app.pairzee.pairzee.pushqa.")
    target = urllib.parse.urlsplit(api)
    if (target.scheme != "https" or not target.hostname or target.hostname.lower() in PRODUCTION_HOSTS
        or target.hostname in {"localhost", "127.0.0.1", "::1"} or target.username or target.password
        or target.query or target.fragment or target.path not in ("", "/")):
        sys.exit("PAIRZEE_PUSH_QA_API_URL must be the HTTPS origin of a separate staging backend.")
    return config

if __name__ == "__main__":
    config = validate(os.getenv("ANDROID_FIREBASE_CONFIG", ""),
        os.getenv("PAIRZEE_PUSH_QA_API_URL", ""), os.getenv("PAIRZEE_PUSH_QA_FIREBASE_PROJECT", ""))
    path = pathlib.Path("android/app/src/debug/google-services.json")
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("x", encoding="utf-8") as file:
        json.dump(config, file)
