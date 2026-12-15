"""ResiDry AI Maintenance Report Generation REST API Server.

Exposes:
  POST /api/ai/generate-maintenance-report
  GET  /api/ai/maintenance-reports
  GET  /api/ai/maintenance-reports/{report_id}
  GET  /health
  GET  /openapi.json
  GET  /docs
"""

from __future__ import annotations

import contextlib
import json
import os
import sqlite3
import threading
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any
from urllib.parse import parse_qs, urlparse

try:
    from .report_engine import generate_maintenance_report
except ImportError:
    from report_engine import generate_maintenance_report


DB_LOCK = threading.Lock()
DEFAULT_DB_PATH = Path(__file__).resolve().parent / "maintenance_reports.db"


class ReportStore:
    """Thread-safe SQLite store for generated maintenance reports."""

    def __init__(self, db_path: Path | str = DEFAULT_DB_PATH) -> None:
        self.db_path = str(db_path)
        self._init_db()

    def _connect(self) -> contextlib.AbstractContextManager[sqlite3.Connection]:
        conn = sqlite3.connect(self.db_path, check_same_thread=False)
        conn.row_factory = sqlite3.Row
        return contextlib.closing(conn)

    def _init_db(self) -> None:
        with DB_LOCK:
            with self._connect() as conn:
                conn.execute(
                    """
                    CREATE TABLE IF NOT EXISTS maintenance_reports (
                        report_id TEXT PRIMARY KEY,
                        machine_id TEXT NOT NULL,
                        societe_id TEXT NOT NULL,
                        machine_name TEXT NOT NULL,
                        machine_type TEXT NOT NULL,
                        severity TEXT NOT NULL,
                        health_score INTEGER NOT NULL,
                        risk_score INTEGER NOT NULL,
                        generated_at TEXT NOT NULL,
                        payload_json TEXT NOT NULL
                    )
                    """
                )
                conn.commit()

    def save(self, report: dict[str, Any]) -> None:
        machine = report.get("machine", {})
        societe = report.get("societe", {})
        with DB_LOCK:
            with self._connect() as conn:
                conn.execute(
                    """
                    INSERT OR REPLACE INTO maintenance_reports (
                        report_id, machine_id, societe_id, machine_name, machine_type,
                        severity, health_score, risk_score, generated_at, payload_json
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    (
                        report["reportId"],
                        machine.get("id", ""),
                        societe.get("id", machine.get("societeId", "")),
                        machine.get("nom", ""),
                        machine.get("type", ""),
                        report["severity"],
                        int(report["healthScore"]),
                        int(report["riskScore"]),
                        report["generatedAt"],
                        json.dumps(report, ensure_ascii=False),
                    ),
                )
                conn.commit()

    def list_reports(
        self, machine_id: str | None = None, societe_id: str | None = None, limit: int = 50
    ) -> list[dict[str, Any]]:
        query = "SELECT payload_json FROM maintenance_reports"
        clauses: list[str] = []
        params: list[Any] = []
        if machine_id:
            clauses.append("machine_id = ?")
            params.append(machine_id)
        if societe_id:
            clauses.append("societe_id = ?")
            params.append(societe_id)
        if clauses:
            query += " WHERE " + " AND ".join(clauses)
        query += " ORDER BY generated_at DESC LIMIT ?"
        params.append(max(1, min(200, limit)))

        with DB_LOCK:
            with self._connect() as conn:
                rows = conn.execute(query, params).fetchall()
        return [json.loads(r["payload_json"]) for r in rows]

    def get_report(self, report_id: str) -> dict[str, Any] | None:
        with DB_LOCK:
            with self._connect() as conn:
                row = conn.execute(
                    "SELECT payload_json FROM maintenance_reports WHERE report_id = ?",
                    (report_id,),
                ).fetchone()
        return json.loads(row["payload_json"]) if row else None


def build_openapi_spec(host: str = "http://127.0.0.1:8000") -> dict[str, Any]:
    return {
        "openapi": "3.0.3",
        "info": {
            "title": "ResiDry AI Maintenance Report Generation API",
            "version": "1.0.0",
            "description": (
                "API de génération automatique des rapports de maintenance par machine "
                "pour les sociétés de lavage partenaires ResiDry."
            ),
        },
        "servers": [{"url": host}],
        "paths": {
            "/api/ai/generate-maintenance-report": {
                "post": {
                    "summary": "Generate AI Maintenance Report for a Machine",
                    "description": "Génère un rapport technique IA complet adapté au type de machine et à sa télémétrie IoT.",
                    "requestBody": {
                        "required": True,
                        "content": {
                            "application/json": {
                                "schema": {
                                    "type": "object",
                                    "required": ["machine"],
                                    "properties": {
                                        "machine": {
                                            "type": "object",
                                            "required": ["nom", "type"],
                                            "properties": {
                                                "id": {"type": "string", "example": "MCH-202"},
                                                "societeId": {"type": "string", "example": "SOC-002"},
                                                "nom": {"type": "string", "example": "SmartDryer 300"},
                                                "type": {"type": "string", "example": "Sèche-linge"},
                                                "statut": {"type": "string", "example": "Maintenance"},
                                                "capaciteKg": {"type": "number", "example": 15.0},
                                                "temperatureC": {"type": "number", "example": 19.0},
                                                "vibrationLevel": {"type": "number", "example": 0.8},
                                                "consommationKwh": {"type": "number", "example": 2.4},
                                                "santeIot": {"type": "integer", "example": 68},
                                                "programmeActuel": {"type": "string", "nullable": True},
                                            },
                                        },
                                        "societe": {
                                            "type": "object",
                                            "properties": {
                                                "id": {"type": "string", "example": "SOC-002"},
                                                "nom": {"type": "string", "example": "Clean&Dry Residence Service"},
                                                "adresse": {"type": "string", "example": "Avenue Habib Bourguiba, Ariana"},
                                            },
                                        },
                                        "reportType": {"type": "string", "example": "Diagnostic complet"},
                                        "symptoms": {
                                            "type": "array",
                                            "items": {"type": "string"},
                                            "example": ["Temps de séchage anormal", "Surchauffe"],
                                        },
                                        "technicianNotes": {"type": "string", "example": "Filtre encrassé observé"},
                                        "language": {"type": "string", "enum": ["fr", "en"], "default": "fr"},
                                        "useExternalAi": {"type": "boolean", "default": False},
                                    },
                                }
                            }
                        },
                    },
                    "responses": {
                        "200": {"description": "Maintenance report generated successfully"},
                        "400": {"description": "Invalid JSON or missing required machine fields"},
                    },
                }
            },
            "/api/ai/maintenance-reports": {
                "get": {
                    "summary": "List stored maintenance reports",
                    "responses": {"200": {"description": "Array of generated reports"}},
                }
            },
            "/health": {
                "get": {
                    "summary": "API Health Check",
                    "responses": {"200": {"description": "Service operational"}},
                }
            },
        },
    }


DOCS_HTML = """<!doctype html>
<html lang="fr">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width,initial-scale=1" />
  <title>ResiDry AI Maintenance Report API</title>
  <style>
    :root { --navy:#1E3A8A; --cyan:#06B6D4; --violet:#7C3AED; --bg:#F8F6F0; --card:#FFFFFF; --line:#DDE5F6; --muted:#5F6F97; }
    body { margin:0; font-family:system-ui,-apple-system,Segoe UI,Roboto,sans-serif; background:var(--bg); color:#0F172A; }
    header { background:linear-gradient(135deg,var(--navy),var(--violet)); color:#fff; padding:28px 24px; }
    header h1 { margin:0 0 6px; font-size:22px; }
    header p { margin:0; opacity:.9; font-size:14px; }
    .badge { display:inline-block; background:rgba(255,255,255,.18); padding:4px 10px; border-radius:99px; font-size:12px; font-weight:700; margin-bottom:10px; }
    main { max-width:1040px; margin:24px auto; padding:0 16px; display:grid; grid-template-columns:1fr 1fr; gap:18px; }
    @media (max-width:860px){ main { grid-template-columns:1fr; } }
    .card { background:var(--card); border:1px solid var(--line); border-radius:16px; padding:18px; box-shadow:0 4px 16px rgba(15,23,42,.04); }
    h2 { margin:0 0 12px; font-size:16px; color:var(--navy); }
    textarea { width:100%; min-height:320px; font-family:ui-monospace,Consolas,monospace; font-size:12px; border:1px solid var(--line); border-radius:12px; padding:12px; box-sizing:border-box; background:#FAFBFD; }
    .row { display:flex; gap:8px; flex-wrap:wrap; margin-bottom:12px; }
    button { cursor:pointer; border:0; border-radius:10px; padding:10px 14px; font-weight:700; font-size:13px; }
    .btn-primary { background:linear-gradient(135deg,var(--violet),var(--navy)); color:#fff; }
    .btn-preset { background:#EEF2FF; color:var(--navy); }
    pre { background:#0F172A; color:#E2E8F0; padding:14px; border-radius:12px; overflow:auto; max-height:460px; font-size:12px; margin:0; }
    .meta { font-size:12px; color:var(--muted); margin-bottom:8px; }
  </style>
</head>
<body>
  <header>
    <div class="badge">POST /api/ai/generate-maintenance-report</div>
    <h1>ResiDry — AI Maintenance Report Generation API</h1>
    <p>API de génération automatique des rapports de maintenance selon la machine et sa télémétrie IoT.</p>
  </header>
  <main>
    <section class="card">
      <h2>1. Requête JSON (Machine &amp; Symptômes)</h2>
      <div class="row">
        <button class="btn-preset" onclick="loadPreset('washer')">Lave-linge (Vibrations)</button>
        <button class="btn-preset" onclick="loadPreset('dryer')">Sèche-linge (Maintenance)</button>
        <button class="btn-preset" onclick="loadPreset('eco')">Nettoyage Écologique</button>
      </div>
      <textarea id="payload"></textarea>
      <div class="row" style="margin-top:12px;margin-bottom:0;">
        <button class="btn-primary" onclick="sendRequest()">Générer le Rapport IA</button>
      </div>
    </section>
    <section class="card">
      <h2>2. Réponse API Structurée</h2>
      <div id="status" class="meta">Prêt à appeler POST /api/ai/generate-maintenance-report</div>
      <pre id="output">{ "hint": "Cliquez sur 'Générer le Rapport IA' pour tester l'API." }</pre>
    </section>
  </main>
  <script>
    const PRESETS = {
      washer: {
        machine: { id:"MCH-201", societeId:"SOC-002", nom:"IndusWash 500", type:"Lave-linge", statut:"En cycle", capaciteKg:25, temperatureC:60, vibrationLevel:2.8, consommationKwh:4.9, santeIot:76, programmeActuel:"Coton Intensif 60°C" },
        societe: { id:"SOC-002", nom:"Clean&Dry Residence Service", adresse:"Avenue Habib Bourguiba, Ariana" },
        reportType: "Diagnostic complet",
        symptoms: ["Vibrations fortes à l'essorage", "Bruit tambour"],
        technicianNotes: "Vibration ressentie dès 800 tr/min",
        language: "fr",
        useExternalAi: false
      },
      dryer: {
        machine: { id:"MCH-202", societeId:"SOC-002", nom:"SmartDryer 300", type:"Sèche-linge", statut:"Maintenance", capaciteKg:15, temperatureC:19, vibrationLevel:0.6, consommationKwh:3.9, santeIot:68 },
        societe: { id:"SOC-002", nom:"Clean&Dry Residence Service", adresse:"Avenue Habib Bourguiba, Ariana" },
        reportType: "Intervention urgence",
        symptoms: ["Séchage lent", "Surchauffe conduit"],
        technicianNotes: "Le linge reste humide après un cycle complet",
        language: "fr",
        useExternalAi: false
      },
      eco: {
        machine: { id:"MCH-103", societeId:"SOC-001", nom:"GreenClean Steam 03", type:"Nettoyage Écologique", statut:"Disponible", capaciteKg:20, temperatureC:25, vibrationLevel:0.4, consommationKwh:0.3, santeIot:100 },
        societe: { id:"SOC-001", nom:"EcoWash Express Premium", adresse:"Résidence Les Jasmins, Tunis" },
        reportType: "Maintenance préventive",
        symptoms: [],
        technicianNotes: "Contrôle périodique mensuel",
        language: "fr",
        useExternalAi: false
      }
    };
    function loadPreset(k){ document.getElementById('payload').value = JSON.stringify(PRESETS[k], null, 2); }
    loadPreset('dryer');
    async function sendRequest(){
      const st = document.getElementById('status');
      const out = document.getElementById('output');
      st.textContent = 'Appel POST /api/ai/generate-maintenance-report en cours...';
      try {
        const res = await fetch('/api/ai/generate-maintenance-report', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: document.getElementById('payload').value
        });
        const data = await res.json();
        st.textContent = `HTTP ${res.status} — Rapport ${data.reportId || ''} (${data.severity || 'error'})`;
        out.textContent = JSON.stringify(data, null, 2);
      } catch (e) {
        st.textContent = 'Erreur réseau: ' + e;
      }
    }
  </script>
</body>
</html>
"""


def _validate_generate_payload(data: Any) -> tuple[bool, str | None]:
    if not isinstance(data, dict):
        return False, "Request body must be a JSON object."
    machine = data.get("machine")
    if not isinstance(machine, dict):
        return False, "Missing required object field 'machine'."
    if not str(machine.get("nom") or "").strip():
        return False, "Missing required field 'machine.nom'."
    if not str(machine.get("type") or "").strip():
        return False, "Missing required field 'machine.type'."
    return True, None


def create_handler(store: ReportStore) -> type[BaseHTTPRequestHandler]:
    class MaintenanceApiHandler(BaseHTTPRequestHandler):
        server_version = "ResiDryAI/1.0"

        def _send_cors_headers(self) -> None:
            self.send_header("Access-Control-Allow-Origin", "*")
            self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
            self.send_header("Access-Control-Allow-Headers", "Content-Type, Authorization")

        def _send_json(self, status: int, payload: Any) -> None:
            body = json.dumps(payload, ensure_ascii=False, indent=2).encode("utf-8")
            self.send_response(status)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self._send_cors_headers()
            self.end_headers()
            self.wfile.write(body)

        def _send_html(self, status: int, html: str) -> None:
            body = html.encode("utf-8")
            self.send_response(status)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self._send_cors_headers()
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, format: str, *args: Any) -> None:
            if os.environ.get("RESIDRY_QUIET_LOGS") != "1":
                super().log_message(format, *args)

        def do_OPTIONS(self) -> None:
            self.send_response(HTTPStatus.NO_CONTENT)
            self._send_cors_headers()
            self.end_headers()

        def do_GET(self) -> None:
            parsed = urlparse(self.path)
            path = parsed.path.rstrip("/") or "/"
            query = parse_qs(parsed.query)

            if path in ("/", "/docs"):
                self._send_html(HTTPStatus.OK, DOCS_HTML)
                return

            if path == "/health":
                self._send_json(
                    HTTPStatus.OK,
                    {
                        "status": "ok",
                        "service": "ResiDry AI Maintenance Report API",
                        "endpoint": "POST /api/ai/generate-maintenance-report",
                        "llmProvider": "gemini" if os.environ.get("GEMINI_API_KEY") else "pollinations+rules",
                    },
                )
                return

            if path == "/openapi.json":
                host = f"http://{self.headers.get('Host', '127.0.0.1:8000')}"
                self._send_json(HTTPStatus.OK, build_openapi_spec(host))
                return

            if path == "/api/ai/maintenance-reports":
                machine_id = query.get("machineId", [None])[0]
                societe_id = query.get("societeId", [None])[0]
                reports = store.list_reports(machine_id=machine_id, societe_id=societe_id)
                self._send_json(HTTPStatus.OK, {"count": len(reports), "reports": reports})
                return

            if path.startswith("/api/ai/maintenance-reports/"):
                report_id = path.split("/")[-1]
                report = store.get_report(report_id)
                if report is None:
                    self._send_json(
                        HTTPStatus.NOT_FOUND,
                        {"error": "Report not found", "reportId": report_id},
                    )
                    return
                self._send_json(HTTPStatus.OK, report)
                return

            self._send_json(HTTPStatus.NOT_FOUND, {"error": "Endpoint not found", "path": path})

        def do_POST(self) -> None:
            parsed = urlparse(self.path)
            path = parsed.path.rstrip("/")
            if path != "/api/ai/generate-maintenance-report":
                self._send_json(HTTPStatus.NOT_FOUND, {"error": "Endpoint not found", "path": path})
                return

            try:
                content_length = int(self.headers.get("Content-Length", "0"))
            except ValueError:
                self._send_json(HTTPStatus.BAD_REQUEST, {"error": "Invalid Content-Length header"})
                return

            raw_body = self.rfile.read(content_length) if content_length > 0 else b""
            try:
                payload = json.loads(raw_body.decode("utf-8"))
            except Exception as exc:
                self._send_json(
                    HTTPStatus.BAD_REQUEST,
                    {"error": "Invalid JSON payload", "details": str(exc)},
                )
                return

            ok, error_msg = _validate_generate_payload(payload)
            if not ok:
                self._send_json(
                    HTTPStatus.BAD_REQUEST,
                    {"error": "Validation error", "details": error_msg},
                )
                return

            report = generate_maintenance_report(payload)
            store.save(report)
            self._send_json(HTTPStatus.OK, report)

    return MaintenanceApiHandler


def run_server(
    host: str = "0.0.0.0",
    port: int | None = None,
    db_path: Path | str = DEFAULT_DB_PATH,
) -> ThreadingHTTPServer:
    resolved_port = int(port if port is not None else os.environ.get("PORT", "8000"))
    store = ReportStore(db_path=db_path)
    return ThreadingHTTPServer((host, resolved_port), create_handler(store))


if __name__ == "__main__":
    port = int(os.environ.get("PORT", "8000"))
    server = run_server(host="0.0.0.0", port=port)
    print(f"ResiDry AI Maintenance Report API listening on http://127.0.0.1:{port}")
    print(f"Interactive API console: http://127.0.0.1:{port}/docs")
    print(f"Endpoint: POST http://127.0.0.1:{port}/api/ai/generate-maintenance-report")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        server.server_close()
