"""Validate non-production push QA inputs without printing client config."""
import json
import os
import pathlib
import sys
import urllib.parse

PACKAGE = "app.pairzee.pairzee.pushqa"
PRODUCTION_HOSTS = {
    "f2s-3xfa.onrender.com",
    "pairzee-api.onrender.com",
    "find2some.vercel.app",
    "pairzee.vercel.app",
    "pairzee.vercel.com",
}

def validate(raw: str, api: str, project: str):
    try:
        config = json.loads(raw)
        assert project and project != "pairzee-f2s-app"
        assert config["project_info"]["project_id"] == project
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
    host = (target.hostname or "").rstrip(".").lower()
    if (target.scheme != "https" or not host or host in PRODUCTION_HOSTS
        or host != "pairzee-push-qa.onrender.com" or target.port not in (443, None) or target.username or target.password
        or target.query or target.fragment or target.path not in ("", "/")):
        sys.exit("PAIRZEE_PUSH_QA_API_URL must be the HTTPS origin of a separate staging backend.")
    return config

def verify_server(raw: str, project: str):
    try:
        doc = json.loads(raw)
        assert doc["fcmEnabled"] is True and doc["offlineChatEnabled"] is True
        assert doc["nativeCallQa"] == {"transport": 2, "firebaseProject": project}
    except (ValueError, KeyError, TypeError, AssertionError):
        sys.exit("Staging must be live with native call transport 2 and the matching QA Firebase project.")

if __name__ == "__main__":
    if sys.argv[1:] == ["--verify-server"]:
        verify_server(sys.stdin.read(), os.environ["PAIRZEE_PUSH_QA_FIREBASE_PROJECT"])
        sys.exit(0)
    config = validate(os.getenv("ANDROID_FIREBASE_CONFIG", ""),
        os.getenv("PAIRZEE_PUSH_QA_API_URL", ""), os.getenv("PAIRZEE_PUSH_QA_FIREBASE_PROJECT", ""))
    path = pathlib.Path("android/app/src/debug/google-services.json")
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("x", encoding="utf-8") as file:
        json.dump(config, file)
