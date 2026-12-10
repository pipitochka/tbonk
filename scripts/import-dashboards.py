"""Import the application dashboard and the upstream PostgreSQL exporter dashboard."""
import json
import os
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BASE = os.environ["GRAFANA_URL"].rstrip("/")
AUTH = os.environ.get("GRAFANA_AUTH", "admin:admin").encode()
POSTGRES_ID = os.environ.get("POSTGRES_DASHBOARD_ID", "9628")


def request(method, path, payload=None):
    data = None if payload is None else json.dumps(payload).encode()
    req = urllib.request.Request(
        BASE + path, data=data, method=method,
        headers={"Content-Type": "application/json", "Accept": "application/json"},
    )
    import base64
    token = base64.b64encode(AUTH).decode()
    req.add_header("Authorization", "Basic " + token)
    with urllib.request.urlopen(req, timeout=60) as response:
        body = response.read()
        return json.loads(body) if body else None


def ensure_datasource():
    existing = request("GET", "/api/datasources")
    for item in existing:
        if item.get("uid") == "victoriametrics":
            print("datasource already present:", item["name"])
            return
    created = request("POST", "/api/datasources", {
        "name": "VictoriaMetrics",
        "uid": "victoriametrics",
        "type": "prometheus",
        "access": "proxy",
        "url": "http://vm-single.monitoring.svc.cluster.local:8428",
        "isDefault": True,
        "jsonData": {"timeInterval": "15s", "httpMethod": "POST"},
    })
    print("datasource created:", created.get("message", created))


def import_dashboard(dashboard, inputs=None):
    dashboard.pop("id", None)
    result = request("POST", "/api/dashboards/import", {
        "dashboard": dashboard,
        "overwrite": True,
        "inputs": inputs or [],
        "folderId": 0,
    })
    print("imported:", result.get("title") or result.get("uid") or result.get("slug"), result.get("importedUrl", ""))
    return result


def main():
    ensure_datasource()
    app_dashboard = json.loads((ROOT / "docs/hw7/tbonk-dashboard.json").read_text())
    import_dashboard(app_dashboard)
    upstream = json.loads(urllib.request.urlopen(
        f"https://grafana.com/api/dashboards/{POSTGRES_ID}/revisions/latest/download", timeout=60
    ).read())
    inputs = []
    for item in upstream.get("__inputs", []):
        if item.get("type") == "datasource":
            inputs.append({
                "name": item["name"],
                "type": "datasource",
                "pluginId": item.get("pluginId", "prometheus"),
                "value": "victoriametrics",
            })
    imported = import_dashboard(upstream, inputs)
    meta = {
        "grafana_dashboard_id": int(POSTGRES_ID),
        "uid": imported.get("uid"),
        "title": imported.get("title"),
        "importedUrl": imported.get("importedUrl"),
        "datasource_uid": "victoriametrics",
    }
    meta_path = ROOT / "docs/hw7/postgres-import.json"
    meta_path.write_text(json.dumps(meta, ensure_ascii=False, indent=2) + "\n")
    print("saved", meta_path)
    app_export = request("GET", "/api/dashboards/uid/tbonk-app")
    export_path = ROOT / "docs/evidence/hw7-tbonk-dashboard-export.json"
    export_path.write_text(json.dumps(app_export["dashboard"], ensure_ascii=False, indent=2) + "\n")
    print("exported", export_path)


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print(error, file=sys.stderr)
        raise
