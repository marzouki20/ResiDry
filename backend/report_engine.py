"""Machine-specific AI diagnostic and maintenance report engine for ResiDry."""

from __future__ import annotations

import json
import os
import random
import urllib.parse
import urllib.request
from datetime import datetime, timezone
from typing import Any


MACHINE_PROFILES: dict[str, dict[str, Any]] = {
    "Lave-linge": {
        "key": "washer",
        "temp_idle_warn": 40.0,
        "temp_cycle_max": 90.0,
        "vib_warn": 1.5,
        "vib_crit": 2.6,
        "kwh_per_kg_warn": 0.16,
        "kwh_per_kg_crit": 0.24,
        "base_cost_tnd": (75, 190),
        "components": [
            "Roulements tambour & croisillon",
            "Résistance chauffante & sonde NTC",
            "Pompe de vidange & filtre à corps étrangers",
            "Électrovanne d'admission d'eau",
            "Joint de hublot & verrouillage sécurité",
            "Amortisseurs de cuve & courroie/moteur DirectDrive",
        ],
        "parts_catalog": {
            "vibration": ["Kit roulements SKF tambour", "Paire d'amortisseurs de cuve", "Courroie poly-V"],
            "temperature": ["Sonde de température NTC", "Résistance thermoplongeur 2000W", "Relais carte puissance"],
            "energy": ["Résistance anti-calcaire", "Cartouche détartrant industriel", "Condensateur moteur"],
            "drain": ["Turbine pompe de vidange", "Joint filtre de pompe", "Pressostat de niveau"],
            "door": ["Manchette joint hublot", "Sécurité verrou porte bimétal"],
            "preventive": ["Kit détartrage professionnel", "Joint filtre arrivée d'eau", "Graisse silicone haute température"],
        },
        "safety_fr": [
            "Consigner électriquement la machine (disjoncteur OFF) et fermer l'arrivée d'eau avant ouverture du panneau.",
            "Vérifier la vidange complète de la cuve et attendre le refroidissement sous 40°C.",
            "Effectuer un test d'isolement terre (< 0.5 Ω) après toute intervention sur le circuit chauffant.",
        ],
        "safety_en": [
            "Isolate electrical supply and shut off water inlet valves before removing service panels.",
            "Confirm full drum drainage and verify water temperature is below 40°C.",
            "Perform earth-continuity and insulation checks after servicing heating components.",
        ],
    },
    "Sèche-linge": {
        "key": "dryer",
        "temp_idle_warn": 36.0,
        "temp_cycle_max": 82.0,
        "vib_warn": 1.2,
        "vib_crit": 2.2,
        "kwh_per_kg_warn": 0.22,
        "kwh_per_kg_crit": 0.32,
        "base_cost_tnd": (85, 220),
        "components": [
            "Filtre à peluches & conduit d'extraction d'air",
            "Batterie chauffante / Pompe à chaleur & condenseur",
            "Thermostat limiteur (Klixon) & sonde thermique",
            "Turbine de ventilation & moteur ventilateur",
            "Courroie d'entraînement tambour & galet tendeur",
            "Capteurs d'humidité résiduelle",
        ],
        "parts_catalog": {
            "vibration": ["Galet tendeur de tambour", "Courroie d'entraînement sèche-linge", "Roulement palier arrière"],
            "temperature": ["Thermostat sécurité Klixon", "Sonde CTN flux d'air", "Résistance blindée / Détendeur PAC"],
            "energy": ["Filtre condenseur haute densité", "Joint feutre tambour avant/arrière"],
            "airflow": ["Turbine ventilateur", "Gaine d'évacuation calorifugée"],
            "preventive": ["Brosse ramonage conduit peluches", "Nettoyant ailettes condenseur", "Bandelette feutre d'étanchéité"],
        },
        "safety_fr": [
            "Risque thermique et incendie : dépoussiérer impérativement les peluches autour de la résistance et du conduit.",
            "Couper l'alimentation triphasée/monophasée et laisser refroidir la batterie chauffante 15 minutes.",
            "Contrôler le réarmement du thermostat de sécurité avant remise en service.",
        ],
        "safety_en": [
            "Thermal & fire hazard: vacuum all lint accumulation around heating coils and exhaust ducts.",
            "Disconnect mains power and let the heating assembly cool for 15 minutes.",
            "Test safety thermal cutout trip and airflow switch before restarting.",
        ],
    },
    "Nettoyage Écologique": {
        "key": "eco",
        "temp_idle_warn": 35.0,
        "temp_cycle_max": 78.0,
        "vib_warn": 1.0,
        "vib_crit": 1.8,
        "kwh_per_kg_warn": 0.14,
        "kwh_per_kg_crit": 0.22,
        "base_cost_tnd": (110, 280),
        "components": [
            "Générateur de vapeur haute pression & chaudière",
            "Circuit d'eau déminéralisée & résine adoucissante",
            "Injecteurs pompe doseuse bio-solvants",
            "Buses de pulvérisation micro-brouillard",
            "Condenseur de récupération & filtre charbon actif",
            "Soupape de sûreté & capteur de pression",
        ],
        "parts_catalog": {
            "vibration": ["Silent-blocs pompe haute pression", "Raccord flexible anti-vibratoire"],
            "temperature": ["Cartouche résistance chaudière vapeur", "Capteur pression/température PT100", "Soupape tarée 4 bar"],
            "energy": ["Cartouche résine déminéralisation", "Kit détartrage écologique acide citrique"],
            "dosing": ["Membrane pompe doseuse péristaltique", "Buse micro-vapeur laiton", "Filtre charbon actif COV"],
            "preventive": ["Kit joints Viton circuit vapeur", "Filtre charbon régénéré", "Solution test dureté TH"],
        },
        "safety_fr": [
            "Dépressuriser complètement le générateur de vapeur (manomètre à 0 bar) avant toute intervention.",
            "Porter gants nitrile et lunettes lors de la manipulation des bio-solvants et agents détartrants.",
            "Vérifier l'étanchéité du circuit vapeur et l'absence de fuite au démarrage.",
        ],
        "safety_en": [
            "Depressurize the steam boiler completely (0 bar on gauge) before opening fittings.",
            "Wear nitrile gloves and protective goggles when handling bio-solvents or descaling agents.",
            "Run a pressurized leak-check cycle prior to returning the unit to production.",
        ],
    },
}


def _resolve_profile(machine_type: str) -> tuple[str, dict[str, Any]]:
    normalized = machine_type.strip().lower()
    if "sèche" in normalized or "seche" in normalized or "dry" in normalized:
        return "Sèche-linge", MACHINE_PROFILES["Sèche-linge"]
    if "éco" in normalized or "eco" in normalized or "vapeur" in normalized or "pressing" in normalized:
        return "Nettoyage Écologique", MACHINE_PROFILES["Nettoyage Écologique"]
    return "Lave-linge", MACHINE_PROFILES["Lave-linge"]


def _safe_float(value: Any, default: float) -> float:
    try:
        return float(value)
    except (TypeError, ValueError):
        return default


def _safe_int(value: Any, default: int) -> int:
    try:
        return int(round(float(value)))
    except (TypeError, ValueError):
        return default


def _build_sensor_diagnostics(
    machine: dict[str, Any],
    profile: dict[str, Any],
    canonical_type: str,
    lang: str,
) -> tuple[list[dict[str, Any]], dict[str, bool], int]:
    statut = str(machine.get("statut", "Disponible"))
    is_running = statut == "En cycle"
    temp = _safe_float(machine.get("temperatureC"), 25.0)
    vib = _safe_float(machine.get("vibrationLevel"), 0.5)
    kwh = _safe_float(machine.get("consommationKwh"), 0.5)
    cap = max(1.0, _safe_float(machine.get("capaciteKg"), 15.0))
    sante = max(0, min(100, _safe_int(machine.get("santeIot"), 95)))
    kwh_per_kg = round(kwh / cap, 3)

    flags = {
        "temp_issue": False,
        "vib_issue": False,
        "energy_issue": False,
        "iot_issue": False,
        "status_issue": statut in ("Maintenance", "Hors service"),
    }
    penalty = 0

    # Temperature check
    temp_warn_threshold = profile["temp_cycle_max"] if is_running else profile["temp_idle_warn"]
    if temp > profile["temp_cycle_max"] + 5 or (not is_running and temp > profile["temp_idle_warn"] + 10):
        temp_status = "CRITICAL"
        flags["temp_issue"] = True
        penalty += 22
        temp_msg = (
            f"Surchauffe détectée ({temp:.1f}°C) pour l'état « {statut} »."
            if lang == "fr"
            else f"Overheating detected ({temp:.1f}°C) while status is '{statut}'."
        )
    elif temp > temp_warn_threshold or (is_running and temp < 18.0):
        temp_status = "WARN"
        flags["temp_issue"] = True
        penalty += 10
        temp_msg = (
            f"Dérive thermique ({temp:.1f}°C) — contrôle sonde NTC/chauffe conseillé."
            if lang == "fr"
            else f"Thermal drift ({temp:.1f}°C) — inspect NTC probe and heating loop."
        )
    else:
        temp_status = "OK"
        temp_msg = (
            f"Plage thermique nominale pour {canonical_type} ({temp:.1f}°C)."
            if lang == "fr"
            else f"Thermal behavior nominal for {canonical_type} ({temp:.1f}°C)."
        )

    # Vibration check
    if vib >= profile["vib_crit"]:
        vib_status = "CRITICAL"
        flags["vib_issue"] = True
        penalty += 25
        vib_msg = (
            f"Vibrations excessives ({vib:.1f} m/s² ≥ {profile['vib_crit']} m/s²) — risque mécanique."
            if lang == "fr"
            else f"Excessive vibration ({vib:.1f} m/s² ≥ {profile['vib_crit']} m/s²) — mechanical wear risk."
        )
    elif vib >= profile["vib_warn"]:
        vib_status = "WARN"
        flags["vib_issue"] = True
        penalty += 12
        vib_msg = (
            f"Vibrations modérées ({vib:.1f} m/s²) — équilibrage/paliers à surveiller."
            if lang == "fr"
            else f"Elevated vibration ({vib:.1f} m/s²) — monitor balancing and bearings."
        )
    else:
        vib_status = "OK"
        vib_msg = (
            f"Stabilité mécanique optimale ({vib:.1f} m/s²)."
            if lang == "fr"
            else f"Mechanical stability optimal ({vib:.1f} m/s²)."
        )

    # Energy efficiency check
    if kwh_per_kg >= profile["kwh_per_kg_crit"]:
        energy_status = "CRITICAL"
        flags["energy_issue"] = True
        penalty += 16
        energy_msg = (
            f"Surconsommation énergétique ({kwh:.1f} kWh, {kwh_per_kg:.2f} kWh/kg) — encrassement ou perte thermique."
            if lang == "fr"
            else f"High energy draw ({kwh:.1f} kWh, {kwh_per_kg:.2f} kWh/kg) — scaling or airflow restriction."
        )
    elif kwh_per_kg >= profile["kwh_per_kg_warn"]:
        energy_status = "WARN"
        flags["energy_issue"] = True
        penalty += 8
        energy_msg = (
            f"Rendement énergétique légèrement dégradé ({kwh_per_kg:.2f} kWh/kg)."
            if lang == "fr"
            else f"Slightly degraded energy efficiency ({kwh_per_kg:.2f} kWh/kg)."
        )
    else:
        energy_status = "OK"
        energy_msg = (
            f"Consommation maîtrisée ({kwh:.1f} kWh · {kwh_per_kg:.2f} kWh/kg)."
            if lang == "fr"
            else f"Energy consumption within optimal envelope ({kwh:.1f} kWh · {kwh_per_kg:.2f} kWh/kg)."
        )

    # IoT health check
    if sante < 70 or statut == "Hors service":
        iot_status = "CRITICAL"
        flags["iot_issue"] = True
        penalty += 25
        iot_msg = (
            f"Indice IoT critique ({sante}%) — arrêt préventif et révision requis."
            if lang == "fr"
            else f"Critical IoT health ({sante}%) — preventive shutdown & overhaul required."
        )
    elif sante < 88 or statut == "Maintenance":
        iot_status = "WARN"
        flags["iot_issue"] = True
        penalty += 12
        iot_msg = (
            f"Indice IoT en baisse ({sante}%) — maintenance planifiée recommandée."
            if lang == "fr"
            else f"Degraded IoT health ({sante}%) — scheduled maintenance recommended."
        )
    else:
        iot_status = "OK"
        iot_msg = (
            f"Télémétrie IoT saine ({sante}%) avec signal stable."
            if lang == "fr"
            else f"IoT telemetry healthy ({sante}%) with stable signal."
        )

    diagnostics = [
        {
            "sensor": "Température" if lang == "fr" else "Temperature",
            "value": f"{temp:.1f} °C",
            "nominalRange": (
                f"18 - {temp_warn_threshold:.0f} °C"
                if is_running
                else f"15 - {profile['temp_idle_warn']:.0f} °C"
            ),
            "status": temp_status,
            "analysis": temp_msg,
        },
        {
            "sensor": "Vibrations" if lang == "fr" else "Vibration",
            "value": f"{vib:.1f} m/s²",
            "nominalRange": f"0.0 - {profile['vib_warn']:.1f} m/s²",
            "status": vib_status,
            "analysis": vib_msg,
        },
        {
            "sensor": "Énergie / Rendement" if lang == "fr" else "Energy / Efficiency",
            "value": f"{kwh:.1f} kWh ({kwh_per_kg:.2f}/kg)",
            "nominalRange": f"≤ {profile['kwh_per_kg_warn']:.2f} kWh/kg",
            "status": energy_status,
            "analysis": energy_msg,
        },
        {
            "sensor": "Santé IoT" if lang == "fr" else "IoT Health",
            "value": f"{sante}%",
            "nominalRange": "88 - 100%",
            "status": iot_status,
            "analysis": iot_msg,
        },
    ]

    return diagnostics, flags, penalty


def _analyze_symptoms(symptoms: list[str], notes: str) -> set[str]:
    corpus = " ".join(symptoms + [notes]).lower()
    tags: set[str] = set()
    if any(k in corpus for k in ("vibr", "bruit", "noise", "claqu", "tambour", "drum", "palier", "roulement")):
        tags.add("vibration")
    if any(k in corpus for k in ("chaud", "surchauf", "temp", "heat", "froid", "cold", "thermostat", "vapeur")):
        tags.add("temperature")
    if any(k in corpus for k in ("fuite", "eau", "water", "leak", "joint", "hublot", "door", "porte")):
        tags.add("door")
    if any(k in corpus for k in ("vidange", "drain", "pompe", "bouch", "evacu")):
        tags.add("drain")
    if any(k in corpus for k in ("peluche", "lint", "séchage", "sechage", "humid", "air", "condens", "dry")):
        tags.add("airflow")
    if any(k in corpus for k in ("kwh", "énerg", "energ", "lent", "slow", "calcaire", "power")):
        tags.add("energy")
    if any(k in corpus for k in ("dos", "solvant", "buse", "inject", "odeur", "smell", "pression")):
        tags.add("dosing")
    return tags


def _build_causes_and_checklist(
    canonical_type: str,
    profile: dict[str, Any],
    flags: dict[str, bool],
    symptom_tags: set[str],
    severity: str,
    lang: str,
) -> tuple[list[dict[str, Any]], list[dict[str, Any]], list[str]]:
    causes: list[dict[str, Any]] = []
    checklist: list[dict[str, Any]] = []
    parts: list[str] = []
    catalog = profile["parts_catalog"]

    has_vib = flags["vib_issue"] or "vibration" in symptom_tags
    has_temp = flags["temp_issue"] or "temperature" in symptom_tags
    has_energy = flags["energy_issue"] or "energy" in symptom_tags
    has_iot = flags["iot_issue"] or flags["status_issue"]

    if canonical_type == "Lave-linge":
        if has_vib:
            causes.append({
                "component": "Roulements tambour & amortisseurs",
                "confidencePercent": 88,
                "severity": "HIGH",
                "explanation": (
                    "Usure des paliers ou déséquilibre des amortisseurs entraînant une hausse vibratoire à l'essorage."
                    if lang == "fr"
                    else "Bearing wear or damper fatigue causing spin-cycle vibration spikes."
                ),
            })
            checklist.append({
                "id": "chk-1",
                "priority": "P1",
                "component": "Ensemble tambour / suspension",
                "action": (
                    "Contrôler le jeu axial du tambour, inspecter les 2 amortisseurs et vérifier le serrage des contrepoids."
                    if lang == "fr"
                    else "Inspect drum axial play, check shock absorbers, and verify counterweight torque."
                ),
                "estimatedMinutes": 25,
                "done": False,
            })
            parts.extend(catalog["vibration"][:2])
        if has_temp or has_energy:
            causes.append({
                "component": "Résistance chauffante & sonde NTC",
                "confidencePercent": 84,
                "severity": "MEDIUM",
                "explanation": (
                    "Dépôt de tartre sur le thermoplongeur allongeant la chauffe et augmentant la consommation kWh."
                    if lang == "fr"
                    else "Limescale buildup on heating element slowing warm-up and raising kWh draw."
                ),
            })
            checklist.append({
                "id": "chk-2",
                "priority": "P2",
                "component": "Circuit thermique",
                "action": (
                    "Mesurer la résistance du thermoplongeur (20-30 Ω) et la sonde NTC, puis lancer un cycle détartrant."
                    if lang == "fr"
                    else "Test heater resistance (20-30 Ω) and NTC sensor curve, then run descaling flush."
                ),
                "estimatedMinutes": 20,
                "done": False,
            })
            parts.extend(catalog["temperature"][:2])
        if "drain" in symptom_tags or has_iot:
            causes.append({
                "component": "Pompe de vidange & électrovanne",
                "confidencePercent": 79,
                "severity": "MEDIUM",
                "explanation": (
                    "Obstruction partielle du filtre de pompe ou défaillance du capteur de niveau impactant le cycle."
                    if lang == "fr"
                    else "Partial drain filter obstruction or level sensor drift impacting wash cycles."
                ),
            })
            checklist.append({
                "id": "chk-3",
                "priority": "P1" if severity in ("URGENT", "CRITIQUE") else "P2",
                "component": "Circuit hydraulique",
                "action": (
                    "Nettoyer le piège à objets de la pompe de vidange et vérifier les filtres tamis d'arrivée d'eau."
                    if lang == "fr"
                    else "Clean drain pump trap and rinse water inlet mesh strainers."
                ),
                "estimatedMinutes": 15,
                "done": False,
            })
            parts.extend(catalog["drain"][:1])
        if "door" in symptom_tags:
            checklist.append({
                "id": "chk-4",
                "priority": "P1",
                "component": "Hublot & étanchéité",
                "action": (
                    "Inspecter le joint manchette de hublot et tester le verrouillage électromécanique de porte."
                    if lang == "fr"
                    else "Inspect door boot gasket for tears and test door interlock latch."
                ),
                "estimatedMinutes": 15,
                "done": False,
            })
            parts.extend(catalog["door"])

    elif canonical_type == "Sèche-linge":
        if has_temp or has_energy or "airflow" in symptom_tags or has_iot:
            causes.append({
                "component": "Condenseur & circuit d'extraction d'air",
                "confidencePercent": 91,
                "severity": "HIGH",
                "explanation": (
                    "Accumulation de peluches réduisant le débit d'air chaud, déclenchant une dérive thermique et rallongeant le séchage."
                    if lang == "fr"
                    else "Lint buildup restricting airflow, causing thermal inefficiency and extended drying cycles."
                ),
            })
            checklist.append({
                "id": "chk-1",
                "priority": "P1",
                "component": "Flux d'air & condenseur",
                "action": (
                    "Aspirer en profondeur le logement filtre à peluches, rincer le condenseur et nettoyer le conduit d'air."
                    if lang == "fr"
                    else "Deep-clean lint housing, flush condenser fins, and clear exhaust air duct."
                ),
                "estimatedMinutes": 25,
                "done": False,
            })
            parts.extend(catalog["energy"][:1] + catalog["temperature"][:2])
        if has_vib or has_iot:
            causes.append({
                "component": "Courroie tambour & galet tendeur",
                "confidencePercent": 82,
                "severity": "MEDIUM",
                "explanation": (
                    "Tension irrégulière de la courroie ou usure des paliers/galets de support tambour."
                    if lang == "fr"
                    else "Drive belt tension drift or worn drum support rollers/idler pulley."
                ),
            })
            checklist.append({
                "id": "chk-2",
                "priority": "P2",
                "component": "Transmission tambour",
                "action": (
                    "Vérifier l'alignement de la courroie d'entraînement, lubrifier/remplacer le galet tendeur et inspecter la turbine."
                    if lang == "fr"
                    else "Verify drum belt alignment, inspect idler pulley bearing, and balance blower wheel."
                ),
                "estimatedMinutes": 20,
                "done": False,
            })
            parts.extend(catalog["vibration"][:2])
        checklist.append({
            "id": "chk-3",
            "priority": "P2",
            "component": "Sondes humidité & Klixon",
            "action": (
                "Dégraisser les barres capteurs d'humidité à l'alcool isopropylique et tester le thermostat de sécurité."
                if lang == "fr"
                else "Clean moisture sensor bars with isopropyl alcohol and test high-limit thermostat."
            ),
            "estimatedMinutes": 10,
            "done": False,
        })

    else:  # Nettoyage Écologique
        if has_temp or has_energy or has_iot:
            causes.append({
                "component": "Générateur vapeur & circuit déminéralisé",
                "confidencePercent": 89,
                "severity": "HIGH",
                "explanation": (
                    "Saturation de la résine adoucissante ou entartrage léger de la chaudière altérant le rendement vapeur."
                    if lang == "fr"
                    else "Depleted demineralization resin or boiler scale reducing eco-steam efficiency."
                ),
            })
            checklist.append({
                "id": "chk-1",
                "priority": "P1",
                "component": "Chaudière vapeur & adoucisseur",
                "action": (
                    "Contrôler la conductivité de l'eau (< 20 µS/cm), remplacer la cartouche résine et détartrer la chaudière."
                    if lang == "fr"
                    else "Check water conductivity (< 20 µS/cm), replace resin cartridge, and descale boiler."
                ),
                "estimatedMinutes": 30,
                "done": False,
            })
            parts.extend(catalog["energy"] + catalog["temperature"][:1])
        if "dosing" in symptom_tags or has_vib or has_iot:
            causes.append({
                "component": "Pompes doseuses bio-solvants & buses",
                "confidencePercent": 85,
                "severity": "MEDIUM",
                "explanation": (
                    "Micro-obstruction des buses ou fatigue de membrane sur la pompe péristaltique de dosage écologique."
                    if lang == "fr"
                    else "Micro-nozzle scaling or peristaltic dosing membrane wear."
                ),
            })
            checklist.append({
                "id": "chk-2",
                "priority": "P2",
                "component": "Dosage & pulvérisation",
                "action": (
                    "Calibrer le débit des pompes doseuses, nettoyer les buses aux ultrasons et vérifier le filtre charbon actif."
                    if lang == "fr"
                    else "Calibrate dosing pumps, ultrasonic-clean spray nozzles, and inspect VOC carbon filter."
                ),
                "estimatedMinutes": 20,
                "done": False,
            })
            parts.extend(catalog["dosing"][:2])

    # Always include IoT calibration & final validation step
    if not causes:
        causes.append({
            "component": profile["components"][0],
            "confidencePercent": 94,
            "severity": "LOW",
            "explanation": (
                f"Aucun défaut critique détecté sur ce {canonical_type}. Usure normale conforme au cycle d'exploitation."
                if lang == "fr"
                else f"No critical faults detected on this {canonical_type}. Normal operating wear."
            ),
        })

    if not checklist:
        checklist.append({
            "id": "chk-prev-1",
            "priority": "P3",
            "component": profile["components"][0],
            "action": (
                f"Effectuer le contrôle préventif standard ({profile['components'][0]} & {profile['components'][1]})."
                if lang == "fr"
                else f"Perform standard preventive inspection ({profile['components'][0]} & {profile['components'][1]})."
            ),
            "estimatedMinutes": 15,
            "done": False,
        })

    checklist.append({
        "id": "chk-iot-final",
        "priority": "P3",
        "component": "Passerelle IoT & essai à vide",
        "action": (
            "Lancer un cycle test court de 5 min, vérifier la remontée des capteurs IoT et réinitialiser l'alerte maintenance."
            if lang == "fr"
            else "Run a 5-min diagnostic dry/test cycle, verify IoT telemetry sync, and clear maintenance flag."
        ),
        "estimatedMinutes": 10,
        "done": False,
    })

    if not parts:
        parts.extend(catalog["preventive"])

    # Deduplicate parts while preserving order
    unique_parts = list(dict.fromkeys(parts))[:5]
    return causes, checklist, unique_parts


def _try_external_ai_summary(
    machine: dict[str, Any],
    societe: dict[str, Any],
    canonical_type: str,
    severity: str,
    health_score: int,
    symptoms: list[str],
    notes: str,
    lang: str,
) -> tuple[str | None, str]:
    """Optional LLM enrichment via Pollinations AI (or Gemini/OpenAI if configured)."""
    lang_label = "français" if lang == "fr" else "English"
    prompt = (
        f"Rédige un résumé exécutif technique de maintenance (2 à 3 phrases professionnelles maximum, en {lang_label}) "
        f"pour la machine '{machine.get('nom')}' (type: {canonical_type}, capacité: {machine.get('capaciteKg')} kg, "
        f"statut: {machine.get('statut')}, santé IoT: {health_score}%, temp: {machine.get('temperatureC')}°C, "
        f"vibrations: {machine.get('vibrationLevel')} m/s², énergie: {machine.get('consommationKwh')} kWh) "
        f"appartenant à la société '{societe.get('nom', 'Partenaire ResiDry')}'. "
        f"Criticité calculée: {severity}. "
        f"{'Symptômes: ' + ', '.join(symptoms) + '. ' if symptoms else ''}"
        f"{'Observations: ' + notes + '. ' if notes else ''}"
        f"Donne une recommandation opérationnelle claire sans guillemets ni puces."
    )

    # 1. Optional Gemini API key if provided in environment
    gemini_key = os.environ.get("GEMINI_API_KEY", "").strip()
    if gemini_key:
        try:
            url = (
                "https://generativelanguage.googleapis.com/v1beta/models/"
                f"gemini-2.0-flash:generateContent?key={urllib.parse.quote(gemini_key)}"
            )
            body = json.dumps({
                "contents": [{"parts": [{"text": prompt}]}],
                "generationConfig": {"temperature": 0.4, "maxOutputTokens": 220},
            }).encode("utf-8")
            req = urllib.request.Request(
                url,
                data=body,
                headers={"Content-Type": "application/json"},
                method="POST",
            )
            with urllib.request.urlopen(req, timeout=4.0) as resp:
                data = json.loads(resp.read().decode("utf-8"))
                text = (
                    data.get("candidates", [{}])[0]
                    .get("content", {})
                    .get("parts", [{}])[0]
                    .get("text", "")
                    .strip()
                )
                if text:
                    return text, "Gemini AI + IoT Rules Engine"
        except Exception:
            pass

    # 2. Pollinations AI endpoint (matches existing ResiDry convention)
    try:
        seed = random.randint(100, 9999)
        url = f"https://text.pollinations.ai/{urllib.parse.quote(prompt)}?model=openai&seed={seed}"
        req = urllib.request.Request(url, headers={"User-Agent": "ResiDry-AI/1.0"})
        with urllib.request.urlopen(req, timeout=3.5) as resp:
            if resp.status == 200:
                text = resp.read().decode("utf-8", errors="ignore").strip().strip('"')
                if text and "error" not in text.lower() and len(text) > 30:
                    return text, "Pollinations LLM + IoT Rules Engine"
    except Exception:
        pass

    return None, "ResiDry Predictive IoT Engine"


def generate_maintenance_report(payload: dict[str, Any]) -> dict[str, Any]:
    """Generate a complete machine-tailored maintenance report from request JSON."""
    machine = payload.get("machine") or {}
    societe = payload.get("societe") or {}
    symptoms = [str(s).strip() for s in (payload.get("symptoms") or []) if str(s).strip()]
    notes = str(payload.get("technicianNotes") or "").strip()
    report_type = str(payload.get("reportType") or "Diagnostic complet").strip()
    lang = "en" if str(payload.get("language") or "fr").lower().startswith("en") else "fr"
    use_external_ai = bool(payload.get("useExternalAi", False))

    canonical_type, profile = _resolve_profile(str(machine.get("type") or "Lave-linge"))
    diagnostics, flags, sensor_penalty = _build_sensor_diagnostics(
        machine, profile, canonical_type, lang
    )
    symptom_tags = _analyze_symptoms(symptoms, notes)

    base_iot = max(0, min(100, _safe_int(machine.get("santeIot"), 95)))
    statut = str(machine.get("statut") or "Disponible")
    symptom_penalty = min(24, len(symptoms) * 7 + (6 if notes else 0))

    # Risk score (0 = zero risk, 100 = immediate breakdown)
    raw_risk = (100 - base_iot) * 0.85 + sensor_penalty * 0.65 + symptom_penalty
    if any(d["status"] == "CRITICAL" for d in diagnostics):
        raw_risk = max(raw_risk, 62)
    if statut == "Hors service":
        raw_risk = max(raw_risk, 90)
    elif statut == "Maintenance":
        raw_risk = max(raw_risk, 68)
    risk_score = int(max(5, min(99, round(raw_risk))))
    effective_health = max(5, min(100, round(base_iot - sensor_penalty * 0.25 - symptom_penalty * 0.25)))

    if risk_score >= 80 or statut == "Hors service":
        severity = "CRITIQUE"
        severity_label = "Arrêt & Intervention Immédiate" if lang == "fr" else "Immediate Shutdown & Repair"
        recommended_status = "Hors service"
        next_days = 0
        rul_hours = max(8, int((100 - risk_score) * 2))
    elif risk_score >= 55 or statut == "Maintenance":
        severity = "URGENT"
        severity_label = "Maintenance Prioritaire Requise" if lang == "fr" else "Priority Maintenance Required"
        recommended_status = "Maintenance"
        next_days = 2
        rul_hours = max(40, int((100 - risk_score) * 6))
    elif risk_score >= 30:
        severity = "SURVEILLANCE"
        severity_label = "Contrôle Préventif Conseillé" if lang == "fr" else "Preventive Inspection Advised"
        recommended_status = statut if statut != "Hors service" else "Maintenance"
        next_days = 10
        rul_hours = max(180, int((100 - risk_score) * 12))
    else:
        severity = "NOMINAL"
        severity_label = "Équipement Opérationnel" if lang == "fr" else "Equipment Optimal"
        recommended_status = "En cycle" if statut == "En cycle" else "Disponible"
        next_days = 30
        rul_hours = max(480, int((100 - risk_score) * 18))

    causes, checklist, parts = _build_causes_and_checklist(
        canonical_type, profile, flags, symptom_tags, severity, lang
    )

    downtime_minutes = sum(item["estimatedMinutes"] for item in checklist)
    min_cost, max_cost = profile["base_cost_tnd"]
    if severity == "NOMINAL":
        cost_str = f"{int(min_cost * 0.5)} - {min_cost} TND"
    elif severity == "SURVEILLANCE":
        cost_str = f"{min_cost} - {int((min_cost + max_cost) / 2)} TND"
    else:
        cost_str = f"{int((min_cost + max_cost) / 2)} - {int(max_cost * 1.25)} TND"

    cap = max(1.0, _safe_float(machine.get("capaciteKg"), 15.0))
    kwh = _safe_float(machine.get("consommationKwh"), 0.5)
    kwh_per_kg = round(kwh / cap, 2)
    if kwh_per_kg <= profile["kwh_per_kg_warn"] * 0.7:
        eff_rating = "A+"
    elif kwh_per_kg <= profile["kwh_per_kg_warn"]:
        eff_rating = "A"
    elif kwh_per_kg <= profile["kwh_per_kg_crit"]:
        eff_rating = "B"
    else:
        eff_rating = "C"

    machine_name = str(machine.get("nom") or "Machine ResiDry")
    machine_id = str(machine.get("id") or "MCH-000")
    societe_name = str(societe.get("nom") or "Atelier Partenaire ResiDry")

    fallback_summary = (
        (
            f"L'audit IA de l'équipement « {machine_name} » ({canonical_type}, {cap:.0f} kg) au sein de "
            f"{societe_name} relève un indice de santé IoT de {base_iot}% et un score de risque de {risk_score}/100 ({severity}). "
            f"Axe prioritaire identifié : {causes[0]['component']} ({causes[0]['confidencePercent']}% de confiance). "
            f"Une intervention de ~{downtime_minutes} min est recommandée sous {next_days} jour(s)."
        )
        if lang == "fr"
        else (
            f"AI audit of '{machine_name}' ({canonical_type}, {cap:.0f} kg) at {societe_name} reports an IoT health "
            f"index of {base_iot}% and a risk score of {risk_score}/100 ({severity}). Primary focus: "
            f"{causes[0]['component']} ({causes[0]['confidencePercent']}% confidence). Estimated service time: "
            f"~{downtime_minutes} min within {next_days} day(s)."
        )
    )

    ai_text: str | None = None
    source = "API POST /api/ai/generate-maintenance-report"
    if use_external_ai:
        ai_text, ai_provider = _try_external_ai_summary(
            machine, societe, canonical_type, severity, base_iot, symptoms, notes, lang
        )
        if ai_text:
            source = f"API /api/ai/generate-maintenance-report ({ai_provider})"

    executive_summary = ai_text or fallback_summary
    ai_insights = (
        (
            f"Optimisation {canonical_type} : {'Planifier un arrêt technique avant la prochaine pointe de commandes casiers' if severity in ('URGENT', 'CRITIQUE') else 'Maintenir la rotation sur programmes Éco et surveiller la dérive vibratoire'}."
            if not notes
            else f"Note technicien intégrée (« {notes} ») : diagnostic ciblé sur {', '.join(c['component'] for c in causes[:2])}."
        )
        if lang == "fr"
        else (
            f"{canonical_type} insight: {'Schedule downtime before peak locker turnover' if severity in ('URGENT', 'CRITIQUE') else 'Keep balanced cycle rotation and track vibration trend'}."
        )
    )

    preventive_advice = (
        f"Planifier un contrôle préventif tous les {max(7, next_days)} jours pour préserver le score IoT au-dessus de 90% et limiter les arrêts non planifiés."
        if lang == "fr"
        else f"Schedule preventive inspection every {max(7, next_days)} days to keep IoT health above 90%."
    )

    now = datetime.now(timezone.utc)
    report_id = f"RPT-{now.strftime('%Y%m%d-%H%M%S')}-{machine_id}"

    safety = profile["safety_fr"] if lang == "fr" else profile["safety_en"]

    md_lines = [
        f"# Rapport de Maintenance IA — {machine_name}",
        f"**ID Rapport:** `{report_id}` | **Date:** {now.strftime('%Y-%m-%d %H:%M UTC')}",
        f"**Société:** {societe_name} | **Machine:** {machine_name} (`{machine_id}`) — {canonical_type} ({cap:.0f} kg)",
        f"**Criticité:** `{severity}` ({severity_label}) | **Santé IoT:** {base_iot}% | **Risque:** {risk_score}/100",
        "",
        "## Synthèse IA",
        executive_summary,
        "",
        "## Télémétrie & Capteurs",
        *[f"- **{d['sensor']}:** {d['value']} [{d['status']}] — {d['analysis']}" for d in diagnostics],
        "",
        "## Causes Probables",
        *[f"- **{c['component']}** ({c['confidencePercent']}%) : {c['explanation']}" for c in causes],
        "",
        "## Checklist Technicien",
        *[f"- [ ] **[{a['priority']}]** {a['action']} (~{a['estimatedMinutes']} min)" for a in checklist],
        "",
        f"**Pièces suggérées:** {', '.join(parts)}",
        f"**Durée estimée:** {downtime_minutes} min | **Coût estimé:** {cost_str}",
    ]

    return {
        "reportId": report_id,
        "generatedAt": now.isoformat(),
        "endpoint": "POST /api/ai/generate-maintenance-report",
        "generationSource": source,
        "language": lang,
        "reportType": report_type,
        "societe": {
            "id": str(societe.get("id") or ""),
            "nom": societe_name,
            "adresse": str(societe.get("adresse") or ""),
        },
        "machine": {
            "id": machine_id,
            "societeId": str(machine.get("societeId") or societe.get("id") or ""),
            "nom": machine_name,
            "type": canonical_type,
            "statut": statut,
            "capaciteKg": cap,
            "temperatureC": _safe_float(machine.get("temperatureC"), 25.0),
            "vibrationLevel": _safe_float(machine.get("vibrationLevel"), 0.5),
            "consommationKwh": kwh,
            "santeIot": base_iot,
            "programmeActuel": machine.get("programmeActuel"),
        },
        "symptoms": symptoms,
        "technicianNotes": notes,
        "healthScore": effective_health,
        "riskScore": risk_score,
        "severity": severity,
        "severityLabel": severity_label,
        "recommendedStatus": recommended_status,
        "estimatedRemainingLifeHours": rul_hours,
        "nextInspectionDays": next_days,
        "estimatedDowntimeMinutes": downtime_minutes,
        "estimatedCostTnd": cost_str,
        "energyEfficiencyRating": eff_rating,
        "energyKwhPerKg": kwh_per_kg,
        "executiveSummary": executive_summary,
        "aiInsights": ai_insights,
        "sensorDiagnostics": diagnostics,
        "probableCauses": causes,
        "checklist": checklist,
        "recommendedParts": parts,
        "safetyPrecautions": safety,
        "preventiveAdvice": preventive_advice,
        "markdownReport": "\n".join(md_lines),
    }
