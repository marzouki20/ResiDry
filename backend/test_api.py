"""Automated tests for ResiDry AI Maintenance Report Generation API."""

from __future__ import annotations

import json
import os
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from pathlib import Path

from server import run_server


class MaintenanceReportApiTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        os.environ["RESIDRY_QUIET_LOGS"] = "1"
        cls.tmpdir = tempfile.TemporaryDirectory()
        db_path = Path(cls.tmpdir.name) / "test_reports.db"
        cls.server = run_server(host="127.0.0.1", port=0, db_path=db_path)
        cls.port = cls.server.server_address[1]
        cls.base_url = f"http://127.0.0.1:{cls.port}"
        cls.thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.thread.start()

    @classmethod
    def tearDownClass(cls) -> None:
        cls.server.shutdown()
        cls.server.server_close()
        cls.tmpdir.cleanup()

    def _request(self, method: str, path: str, body: dict | None = None) -> tuple[int, dict]:
        data = json.dumps(body).encode("utf-8") if body is not None else None
        headers = {"Content-Type": "application/json"} if body is not None else {}
        req = urllib.request.Request(f"{self.base_url}{path}", data=data, headers=headers, method=method)
        try:
            with urllib.request.urlopen(req, timeout=5) as resp:
                return resp.status, json.loads(resp.read().decode("utf-8"))
        except urllib.error.HTTPError as err:
            return err.code, json.loads(err.read().decode("utf-8"))

    def test_health_and_openapi(self) -> None:
        status, health = self._request("GET", "/health")
        self.assertEqual(status, 200)
        self.assertEqual(health["status"], "ok")
        self.assertEqual(health["endpoint"], "POST /api/ai/generate-maintenance-report")

        status, spec = self._request("GET", "/openapi.json")
        self.assertEqual(status, 200)
        self.assertIn("/api/ai/generate-maintenance-report", spec["paths"])

    def test_generate_report_for_dryer_in_maintenance(self) -> None:
        payload = {
            "machine": {
                "id": "MCH-202",
                "societeId": "SOC-002",
                "nom": "SmartDryer 300",
                "type": "Sèche-linge",
                "statut": "Maintenance",
                "capaciteKg": 15.0,
                "temperatureC": 19.0,
                "vibrationLevel": 0.4,
                "consommationKwh": 4.2,
                "santeIot": 68,
            },
            "societe": {
                "id": "SOC-002",
                "nom": "Clean&Dry Residence Service",
                "adresse": "Ariana",
            },
            "symptoms": ["Temps de séchage anormal", "Surchauffe conduit"],
            "technicianNotes": "Peluches accumulées dans le condenseur",
            "language": "fr",
            "useExternalAi": False,
        }
        status, report = self._request("POST", "/api/ai/generate-maintenance-report", payload)
        self.assertEqual(status, 200)
        self.assertEqual(report["machine"]["nom"], "SmartDryer 300")
        self.assertEqual(report["machine"]["type"], "Sèche-linge")
        self.assertIn(report["severity"], ("URGENT", "CRITIQUE"))
        self.assertEqual(report["recommendedStatus"], "Maintenance")
        self.assertTrue(any("Condenseur" in c["component"] for c in report["probableCauses"]))
        self.assertGreaterEqual(len(report["checklist"]), 2)
        self.assertIn("Rapport de Maintenance IA", report["markdownReport"])

        # Verify persisted report can be queried back via GET
        list_status, listing = self._request("GET", "/api/ai/maintenance-reports?machineId=MCH-202")
        self.assertEqual(list_status, 200)
        self.assertGreaterEqual(listing["count"], 1)
        self.assertEqual(listing["reports"][0]["reportId"], report["reportId"])

    def test_generate_report_for_washer_high_vibration(self) -> None:
        payload = {
            "machine": {
                "id": "MCH-201",
                "societeId": "SOC-002",
                "nom": "IndusWash 500",
                "type": "Lave-linge",
                "statut": "En cycle",
                "capaciteKg": 25.0,
                "temperatureC": 60.0,
                "vibrationLevel": 2.9,
                "consommationKwh": 2.4,
                "santeIot": 82,
            },
            "reportType": "Diagnostic complet",
            "useExternalAi": False,
        }
        status, report = self._request("POST", "/api/ai/generate-maintenance-report", payload)
        self.assertEqual(status, 200)
        self.assertTrue(any("Roulements" in c["component"] for c in report["probableCauses"]))
        vib_sensor = next(d for d in report["sensorDiagnostics"] if "Vibration" in d["sensor"])
        self.assertEqual(vib_sensor["status"], "CRITICAL")

    def test_generate_report_for_eco_machine_healthy(self) -> None:
        payload = {
            "machine": {
                "id": "MCH-103",
                "societeId": "SOC-001",
                "nom": "GreenClean Steam 03",
                "type": "Nettoyage Écologique",
                "statut": "Disponible",
                "capaciteKg": 20.0,
                "temperatureC": 25.0,
                "vibrationLevel": 0.4,
                "consommationKwh": 0.3,
                "santeIot": 100,
            },
            "language": "en",
            "useExternalAi": False,
        }
        status, report = self._request("POST", "/api/ai/generate-maintenance-report", payload)
        self.assertEqual(status, 200)
        self.assertEqual(report["severity"], "NOMINAL")
        self.assertEqual(report["language"], "en")
        self.assertEqual(report["energyEfficiencyRating"], "A+")

    def test_validation_errors(self) -> None:
        status, err = self._request("POST", "/api/ai/generate-maintenance-report", {"symptoms": []})
        self.assertEqual(status, 400)
        self.assertEqual(err["error"], "Validation error")


if __name__ == "__main__":
    unittest.main()
