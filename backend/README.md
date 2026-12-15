# ResiDry — AI Maintenance Report Generation API

API REST de génération automatique des rapports de maintenance par machine pour les sociétés de lavage ResiDry.

## Démarrage rapide

```bash
python backend/server.py
```

Le serveur démarre par défaut sur `http://127.0.0.1:8000` (sans dépendances externes requises — Python 3.12 standard library).

- Console API interactive : `http://127.0.0.1:8000/docs`
- Schéma OpenAPI 3.0 : `http://127.0.0.1:8000/openapi.json`
- Health Check : `GET http://127.0.0.1:8000/health`

## Endpoint Principal

`POST /api/ai/generate-maintenance-report`

### Exemple de requête (`curl`)

```bash
curl -X POST http://127.0.0.1:8000/api/ai/generate-maintenance-report \
  -H "Content-Type: application/json" \
  -d '{
    "machine": {
      "id": "MCH-202",
      "societeId": "SOC-002",
      "nom": "SmartDryer 300",
      "type": "Sèche-linge",
      "statut": "Maintenance",
      "capaciteKg": 15.0,
      "temperatureC": 19.0,
      "vibrationLevel": 0.4,
      "consommationKwh": 3.8,
      "santeIot": 68
    },
    "societe": {
      "id": "SOC-002",
      "nom": "Clean&Dry Residence Service",
      "adresse": "Avenue Habib Bourguiba, Ariana"
    },
    "reportType": "Diagnostic complet",
    "symptoms": ["Séchage lent", "Surchauffe conduit"],
    "technicianNotes": "Filtre à peluches encrassé",
    "language": "fr",
    "useExternalAi": false
  }'
```

## LLM Externe Optionnel

Définissez `GEMINI_API_KEY` pour enrichir les synthèses narratives via Gemini, ou laissez `useExternalAi: true` pour interroger Pollinations AI avec bascule automatique sur le moteur prédictif IoT hors-ligne.

## Tests

```bash
python -m unittest backend/test_api.py -v
```
