"""Builds the ResiDry AI workflow for n8n.

python build_workflow.py <secret> <output.json>

The secret is checked on every call (header X-ResiDry-Key) so only the app
can use the workflow. The repository copy uses the placeholder CHANGE_ME.
"""

import json
import sys

secret = sys.argv[1] if len(sys.argv) > 1 else "CHANGE_ME"
output = sys.argv[2] if len(sys.argv) > 2 else "residry_ai.workflow.json"

CREDENTIAL = {"id": "gxHe9amJDXAUG8M8", "name": "Google Gemini(PaLM) Api account"}

PREPARE = r"""
// ResiDry AI: checks the app's secret and builds the Gemini request for
// the asked task. Only what the AI needs is sent: no names, no ID card.
const SECRET = '__SECRET__';
// Free Gemini models; the first is the default (fast and reliable).
const MODELS = ['gemini-flash-lite-latest', 'gemini-flash-latest'];

const item = $input.first().json;
const headers = item.headers || {};
const body = item.body || {};
// Model: the default, or one of the allowed ones for testing.
const MODEL = MODELS.includes(body.model) ? body.model : MODELS[0];
if (headers['x-residry-key'] !== SECRET) {
  return [{ json: { authorized: false } }];
}

const task = body.task || 'incident';
const TYPES = ['casier_bloque', 'resident_absent', 'linge_endommage',
               'vehicule_panne', 'autre'];

let prompt;
let schema;
const parts = [];

if (task === 'incident') {
  const text = String(body.description || '').slice(0, 1000);
  prompt = [
    "Tu es l'assistant des livreurs de ResiDry, un service de pressing pour",
    "résidences : le livreur collecte le linge sale dans des casiers connectés",
    "et l'apporte à une société de lavage (blanchisserie), puis rapporte le",
    "linge propre. Un livreur signale un incident pendant une mission.",
    "",
    `Type de mission : ${body.mission_type || 'inconnu'}`,
    `Type choisi par le livreur : ${body.type_hint || 'aucun'}`,
    `Description du livreur : "${text}"`,
    body.has_photo ? "Une photo prise par le livreur est jointe." : "Pas de photo.",
    "",
    "Réponds en français, en JSON :",
    "- type : la catégorie la plus juste parmi " + TYPES.join(', ') + ".",
    "- description : la description réécrite, claire et professionnelle,",
    "  2 phrases maximum, sans inventer de faits.",
    "- severity : faible, moyenne, haute ou critique (critique = linge perdu,",
    "  danger, ou mission impossible).",
    "- actions : 2 ou 3 actions concrètes et courtes pour le livreur maintenant.",
    "- photo_summary : ce que montre la photo en une phrase (vide sans photo).",
    "- photo_matches : la photo correspond-elle au problème (true sans photo).",
    "- confidence : ta confiance entre 0 et 1.",
  ].join('\n');
  schema = {
    type: 'OBJECT',
    properties: {
      type: { type: 'STRING', enum: TYPES },
      description: { type: 'STRING' },
      severity: { type: 'STRING', enum: ['faible', 'moyenne', 'haute', 'critique'] },
      actions: { type: 'ARRAY', items: { type: 'STRING' } },
      photo_summary: { type: 'STRING' },
      photo_matches: { type: 'BOOLEAN' },
      confidence: { type: 'NUMBER' },
    },
    required: ['type', 'description', 'severity', 'actions', 'photo_matches',
               'confidence'],
  };
  if (body.photo_base64) {
    parts.push({ inline_data: { mime_type: 'image/jpeg', data: body.photo_base64 } });
  }
} else if (task === 'tour') {
  // Tour of the day: the order is computed in « Optimiser la tournée »
  // from real road times (OSRM); Gemini only explains it.
  const num = (v) => typeof v === 'number' && isFinite(v);
  const start = body.start || {};
  const stops = (Array.isArray(body.stops) ? body.stops : [])
      .filter((s) => s && num(s.lat) && num(s.lng))
      .slice(0, 12)
      .map((s) => ({
        id: String(s.id),
        kind: s.kind === 'livraison' ? 'livraison' : 'collecte',
        step: s.step === 'laundry' ? 'laundry' : 'residence',
        place: String(s.place || '').slice(0, 80),
        priority: ['normale', 'haute', 'urgente'].includes(s.priority)
            ? s.priority : 'normale',
        start: String(s.start || '00:00'),
        end: String(s.end || '23:59'),
        lat: s.lat,
        lng: s.lng,
      }));
  const profile = body.profile === 'bike' ? 'bike' : 'car';
  const points = [start, ...stops];
  const valid = num(start.lat) && num(start.lng) && stops.length > 0;
  return [{
    json: {
      authorized: true,
      task,
      model: MODEL,
      tour: {
        valid,
        profile,
        now: String(body.now || '08:00'),
        start: valid ? { lat: start.lat, lng: start.lng } : null,
        stops,
      },
      table_url: 'https://routing.openstreetmap.de/'
          + (profile === 'bike' ? 'routed-bike' : 'routed-car')
          + '/table/v1/driving/'
          + (valid ? points.map((p) => `${p.lng},${p.lat}`).join(';')
                   : '10.18,36.80;10.19,36.81')
          + '?annotations=duration,distance',
    },
  }];
} else if (task === 'documents') {
  // Pre-check of the carte grise: Gemini only READS the document; the
  // comparison with what the driver typed is done in « Lire la réponse ».
  const images = (Array.isArray(body.photos) ? body.photos : []).slice(0, 2);
  prompt = [
    "Tu vérifies une carte grise tunisienne (certificat d'immatriculation)",
    "pour ResiDry, un service de pressing dont les livreurs transportent du",
    "linge. Les photos jointes sont le recto puis le verso.",
    "",
    "Lis UNIQUEMENT ce qui est écrit, sans rien deviner :",
    "- is_registration : les photos montrent-elles bien une carte grise ?",
    "- readable : les valeurs utiles sont-elles lisibles ?",
    "- quality_issues : problèmes de photo parmi floue, sombre, reflet,",
    "  coupee, photocopie, ecran (photo d'un écran). Liste vide si aucun.",
    "- plate : le numéro d'immatriculation tel qu'écrit (ex. 245 TU 1234),",
    "  ou chaîne vide s'il est illisible.",
    "- ptac_kg : le poids total autorisé en charge (PTAC, « poids total en",
    "  charge », P.T.A.C.) en kg, ou 0 s'il est illisible.",
    "- empty_weight_kg : le poids à vide en kg, ou 0 s'il est illisible.",
    "- vehicle_category : voiture_particuliere, camionnette, camion, moto,",
    "  autre ou inconnu (d'après le genre : VP, CTTE, utilitaire…).",
    "- notes : une phrase en français sur ce qui gêne la lecture (vide sinon).",
    "- confidence : ta confiance entre 0 et 1.",
    "Ne recopie PAS le nom, l'adresse ni le numéro de CIN du propriétaire.",
  ].join('\n');
  schema = {
    type: 'OBJECT',
    properties: {
      is_registration: { type: 'BOOLEAN' },
      readable: { type: 'BOOLEAN' },
      quality_issues: { type: 'ARRAY', items: { type: 'STRING', enum:
          ['floue', 'sombre', 'reflet', 'coupee', 'photocopie', 'ecran'] } },
      plate: { type: 'STRING' },
      ptac_kg: { type: 'NUMBER' },
      empty_weight_kg: { type: 'NUMBER' },
      vehicle_category: { type: 'STRING', enum: ['voiture_particuliere',
          'camionnette', 'camion', 'moto', 'autre', 'inconnu'] },
      notes: { type: 'STRING' },
      confidence: { type: 'NUMBER' },
    },
    required: ['is_registration', 'readable', 'quality_issues', 'plate',
               'ptac_kg', 'empty_weight_kg', 'vehicle_category', 'confidence'],
  };
  for (const photo of images) {
    if (typeof photo === 'string' && photo.length > 0) {
      parts.push({ inline_data: { mime_type: 'image/jpeg', data: photo } });
    }
  }
  if (parts.length === 0) {
    return [{ json: { authorized: true, unknown: 'documents sans photo' } }];
  }
} else if (task === 'ping') {
  prompt = 'Réponds {"ok": true}.';
  schema = { type: 'OBJECT', properties: { ok: { type: 'BOOLEAN' } }, required: ['ok'] };
} else {
  return [{ json: { authorized: true, unknown: task } }];
}

parts.unshift({ text: prompt });
return [{
  json: {
    authorized: true,
    task,
    model: MODEL,
    fallback: MODELS.find((m) => m !== MODEL),
    declared: task === 'documents' ? (body.declared || {}) : undefined,
    request: {
      contents: [{ role: 'user', parts }],
      generationConfig: {
        temperature: 0.2,
        responseMimeType: 'application/json',
        responseSchema: schema,
      },
    },
  },
}];
""".replace("__SECRET__", secret)

READ = r"""
// Turns Gemini's answer into { ok, result } for the app.
const r = $input.first().json;
if (r.error) {
  const message = typeof r.error === 'string'
      ? r.error : (r.error.message || JSON.stringify(r.error));
  const busy = /unavailable|overloaded|503|429|quota|exhausted|timed? ?out/i
      .test(message);
  return [{ json: { ok: false, error: busy
      ? 'Gemini est surchargé en ce moment. Réessayez dans quelques secondes.'
      : message.slice(0, 300) } }];
}
const text = (r.candidates?.[0]?.content?.parts || [])
    .map((p) => p.text || '').join('');
let parsed;
try {
  parsed = JSON.parse(text);
} catch (e) {
  return [{ json: { ok: false, error: 'Réponse IA illisible' } }];
}
const prep = $('Préparer la demande').first().json;
if (prep.task !== 'documents') {
  return [{ json: { ok: true, task: prep.task, result: parsed } }];
}

// ---- Carte grise: compare what Gemini read with what the driver typed.
const d = prep.declared || {};
const num = (v) => (typeof v === 'number' && isFinite(v) && v > 0 ? Math.round(v) : null);
const digits = (s) => String(s || '').replace(/\D+/g, ' ').trim();
const ALLOWANCE = num(d.driver_allowance_kg) || 75;
const read = {
  plate: String(parsed.plate || '').trim(),
  ptac_kg: num(parsed.ptac_kg),
  empty_weight_kg: num(parsed.empty_weight_kg),
};
const checks = [];
function weight(field, label, declared, value) {
  if (value == null) {
    checks.push({ field, label, declared, read: null, status: 'illisible',
                  message: `${label} illisible sur la photo.` });
  } else if (declared == null) {
    checks.push({ field, label, declared, read: value, status: 'different',
                  message: `${label} non renseigné (lu : ${value} kg).` });
  } else {
    const ok = Math.abs(declared - value) <= Math.max(10, value * 0.02);
    checks.push({ field, label, declared, read: value,
                  status: ok ? 'ok' : 'different',
                  message: ok ? `${label} conforme (${value} kg).`
                      : `${label} saisi ${declared} kg, lu ${value} kg.` });
  }
}
// Plate: compare the number groups (the « TU » / « تونس » part may differ).
if (!read.plate) {
  checks.push({ field: 'plate', label: 'Immatriculation', declared: d.plate || null,
                read: null, status: 'illisible',
                message: 'Immatriculation illisible sur la photo.' });
} else {
  const ok = digits(read.plate) !== '' && digits(read.plate) === digits(d.plate);
  checks.push({ field: 'plate', label: 'Immatriculation', declared: d.plate || null,
                read: read.plate, status: ok ? 'ok' : 'different',
                message: ok ? 'Immatriculation conforme.'
                    : `Immatriculation saisie « ${d.plate || '—'} », lue « ${read.plate} ».` });
}
weight('ptac', 'PTAC', num(d.ptac_kg), read.ptac_kg);
weight('empty_weight', 'Poids à vide', num(d.empty_weight_kg), read.empty_weight_kg);

// Load allowed by the carte grise as READ, against the declared load.
let payload = null;
if (read.ptac_kg != null && read.empty_weight_kg != null
    && read.ptac_kg > read.empty_weight_kg) {
  payload = read.ptac_kg - read.empty_weight_kg - ALLOWANCE;
}
const capacity = num(d.capacity_kg);
if (payload == null) {
  checks.push({ field: 'capacity', label: 'Charge', declared: capacity, read: null,
                status: 'illisible',
                message: 'Charge autorisée impossible à calculer depuis la photo.' });
} else {
  const ok = capacity != null && capacity <= payload;
  checks.push({ field: 'capacity', label: 'Charge', declared: capacity, read: payload,
                status: ok ? 'ok' : 'different',
                message: ok ? `Charge déclarée ${capacity} kg ≤ ${payload} kg autorisés.`
                    : `Charge déclarée ${capacity ?? '—'} kg > ${Math.max(payload, 0)} kg autorisés par la carte grise.` });
}

// Vehicle type against the « genre » of the carte grise.
const cat = parsed.vehicle_category || 'inconnu';
const expected = d.vehicle === 'van' ? ['camionnette', 'camion'] : ['voiture_particuliere'];
if (cat !== 'inconnu' && cat !== 'autre') {
  const ok = expected.includes(cat);
  const names = { voiture_particuliere: 'voiture particulière', camionnette: 'camionnette',
                  camion: 'camion', moto: 'moto' };
  checks.push({ field: 'vehicle', label: 'Genre', declared: d.vehicle || null,
                read: cat, status: ok ? 'ok' : 'different',
                message: ok ? `Genre conforme (${names[cat]}).`
                    : `La carte grise indique ${names[cat] || cat}, `
                      + `pas ${d.vehicle === 'van' ? 'une camionnette' : 'une voiture'}.` });
}

const issues = Array.isArray(parsed.quality_issues) ? parsed.quality_issues : [];
let verdict;
if (!parsed.is_registration) verdict = 'photo_a_reprendre';
else if (!parsed.readable && checks.every((c) => c.status === 'illisible')) verdict = 'photo_a_reprendre';
else if (checks.some((c) => c.status === 'different')) verdict = 'incoherent';
else if (checks.some((c) => c.status === 'illisible') || issues.length) verdict = 'a_verifier';
else verdict = 'conforme';
const SUMMARY = {
  conforme: 'La carte grise correspond aux informations saisies.',
  a_verifier: 'Lecture partielle : l’administrateur vérifiera les valeurs manquantes.',
  incoherent: 'Des valeurs saisies ne correspondent pas à la carte grise.',
  photo_a_reprendre: parsed.is_registration
      ? 'La carte grise est illisible : reprenez la photo.'
      : 'Les photos ne semblent pas montrer une carte grise.',
};
return [{ json: { ok: true, task: 'documents', result: {
  verdict,
  summary: SUMMARY[verdict],
  is_registration: !!parsed.is_registration,
  readable: !!parsed.readable,
  quality_issues: issues,
  read: { ...read, payload_kg: payload, vehicle_category: cat },
  checks,
  notes: String(parsed.notes || '').slice(0, 300),
  confidence: typeof parsed.confidence === 'number' ? parsed.confidence : null,
  model: prep.model,
} } }];
"""

OPTIMIZE = r'''// Best order for the day's stops: real road times from OSRM, the time
// windows and the priorities. Up to 8 stops every order is tried; above,
// nearest stop first then improved by swapping pairs (2-opt).
const prep = $('Préparer la demande').first().json;
const tour = prep.tour;
if (!tour.valid) {
  return [{ json: { plan: null, error: 'Aucune mission avec une position à organiser.' } }];
}
const osrm = $input.first().json;
const pts = [tour.start, ...tour.stops];
const n = tour.stops.length;
const speed = tour.profile === 'bike' ? 14 : 24; // km/h, when OSRM is down

function haversineKm(a, b) {
  const R = 6371, r = Math.PI / 180;
  const dLat = (b.lat - a.lat) * r, dLng = (b.lng - a.lng) * r;
  const x = Math.sin(dLat / 2) ** 2
      + Math.cos(a.lat * r) * Math.cos(b.lat * r) * Math.sin(dLng / 2) ** 2;
  return 2 * R * Math.asin(Math.sqrt(x));
}

const fromOsrm = osrm && osrm.code === 'Ok' && Array.isArray(osrm.durations);
const minutes = [], km = [];
for (let i = 0; i <= n; i++) {
  minutes.push([]); km.push([]);
  for (let j = 0; j <= n; j++) {
    const d = fromOsrm ? osrm.durations[i]?.[j] : null;
    const l = fromOsrm ? osrm.distances?.[i]?.[j] : null;
    const crow = haversineKm(pts[i], pts[j]) * 1.35;
    km[i][j] = typeof l === 'number' ? l / 1000 : crow;
    minutes[i][j] = typeof d === 'number' ? d / 60 : crow / speed * 60;
  }
}

const toMin = (hm) => {
  const [h, m] = String(hm).split(':').map(Number);
  return (h || 0) * 60 + (m || 0);
};
const hm = (t) => {
  const v = Math.round(t) % 1440;
  return `${String(Math.floor(v / 60)).padStart(2, '0')}:${String(v % 60).padStart(2, '0')}`;
};
const WEIGHT = { normale: 1, haute: 2, urgente: 4 };
const SERVICE = 5; // minutes at each stop
const now = toMin(tour.now);

function simulate(order) {
  let time = now, prev = 0, travel = 0, dist = 0, wait = 0, penalty = 0;
  let lateCount = 0, lateTotal = 0;
  const legs = [];
  for (const i of order) {
    const s = tour.stops[i];
    const leg = minutes[prev][i + 1];
    time += leg; travel += leg; dist += km[prev][i + 1];
    let w = 0;
    const open = toMin(s.start), close = toMin(s.end);
    if (time < open) { w = open - time; time = open; }
    wait += w;
    const late = Math.max(0, time - close);
    if (late > 0.5) { lateCount++; lateTotal += late; }
    penalty += late * (WEIGHT[s.priority] || 1);
    legs.push({ id: s.id, eta: time, late, wait: w, leg_min: leg, leg_km: km[prev][i + 1] });
    time += SERVICE;
    prev = i + 1;
  }
  // Finish as early as possible, drive little, and above all no late
  // stop (weighted by priority).
  return { cost: (time - now) + travel * 0.5 + penalty * 10, travel, dist,
           wait, lateCount, lateTotal, end: time, legs, order: order.slice() };
}

let best;
const idx = [...Array(n).keys()];
if (n <= 8) {
  // Every order (Heap's algorithm).
  const a = idx.slice(), c = new Array(n).fill(0);
  best = simulate(a);
  let i = 0;
  while (i < n) {
    if (c[i] < i) {
      if (i % 2 === 0) [a[0], a[i]] = [a[i], a[0]];
      else [a[c[i]], a[i]] = [a[i], a[c[i]]];
      const r = simulate(a);
      if (r.cost < best.cost) best = r;
      c[i]++; i = 0;
    } else { c[i] = 0; i++; }
  }
} else {
  const left = new Set(idx), order = [];
  let prev = 0;
  while (left.size) {
    let pick = null, score = Infinity;
    for (const j of left) {
      const sc = minutes[prev][j + 1] + Math.max(0, toMin(tour.stops[j].start) - now) * 0.5;
      if (sc < score) { score = sc; pick = j; }
    }
    order.push(pick); left.delete(pick); prev = pick + 1;
  }
  best = simulate(order);
  let improved = true;
  while (improved) {
    improved = false;
    for (let i = 0; i < n - 1; i++) {
      for (let k = i + 1; k < n; k++) {
        const o = best.order.slice();
        o.splice(i, k - i + 1, ...o.slice(i, k + 1).reverse());
        const r = simulate(o);
        if (r.cost + 1e-6 < best.cost) { best = r; improved = true; }
      }
    }
  }
}

// The usual order: by time window.
const usual = simulate(idx.slice().sort(
  (x, y) => toMin(tour.stops[x].start) - toMin(tour.stops[y].start)));

const plan = {
  order: best.order.map((i) => tour.stops[i].id),
  stops: best.legs.map((l, r) => ({
    id: l.id,
    rank: r + 1,
    eta: hm(l.eta),
    late_min: Math.round(l.late),
    wait_min: Math.round(l.wait),
    leg_km: Math.round(l.leg_km * 10) / 10,
    leg_min: Math.round(l.leg_min),
  })),
  total_km: Math.round(best.dist * 10) / 10,
  drive_min: Math.round(best.travel),
  end: hm(best.end),
  late_count: best.lateCount,
  late_min: Math.round(best.lateTotal),
  usual: {
    order: usual.order.map((i) => tour.stops[i].id),
    end: hm(usual.end),
    total_km: Math.round(usual.dist * 10) / 10,
    late_count: usual.lateCount,
    late_min: Math.round(usual.lateTotal),
  },
  gain_min: Math.max(0, Math.round(usual.end - best.end)),
  gain_km: Math.max(0, Math.round((usual.dist - best.dist) * 10) / 10),
  source: fromOsrm ? 'osrm' : 'estimation',
};

// Gemini explains the plan (no names, only places and times).
const lines = best.legs.map((l, r) => {
  const s = tour.stops.find((x) => x.id === l.id);
  return `${r + 1}. id=${s.id} · ${s.kind} · ${s.step === 'laundry' ? 'société de lavage' : 'casier de la résidence'}`
    + `${s.place ? ' « ' + s.place + ' »' : ''} · créneau ${s.start}-${s.end}`
    + ` · priorité ${s.priority} · arrivée prévue ${hm(l.eta)}`
    + (l.late > 0.5 ? ` · RETARD ${Math.round(l.late)} min` : '')
    + (l.wait > 0.5 ? ` · attente ${Math.round(l.wait)} min` : '')
    + ` · trajet ${Math.round(l.leg_min)} min / ${(Math.round(l.leg_km * 10) / 10)} km`;
});
const prompt = [
  "Tu es le copilote d'un livreur ResiDry (pressing pour résidences : collecte",
  "du linge sale dans des casiers, dépôt à la société de lavage, puis livraison",
  "du linge propre). Un algorithme a calculé l'ordre optimal de sa tournée",
  `(${tour.profile === 'bike' ? 'à vélo' : 'en véhicule'}, il est ${tour.now}).`,
  '',
  'Tournée optimisée :',
  ...lines,
  '',
  `Fin prévue ${plan.end}, ${plan.total_km} km, ${plan.late_count} retard(s).`,
  `Ordre habituel (par créneau) : fin ${plan.usual.end}, ${plan.usual.total_km} km,`
    + ` ${plan.usual.late_count} retard(s).`,
  '',
  'Réponds en français, en JSON :',
  "- summary : 2 phrases simples qui expliquent pourquoi cet ordre est le bon",
  "  (créneaux, priorités, distances) et ce qu'il fait gagner. Tutoie pas : vouvoie.",
  '- tips : pour chaque arrêt, un conseil court et concret (id + tip),',
  "  par exemple prévenir d'un retard ou partir tôt pour un créneau urgent.",
].join('\n');

return [{
  json: {
    plan,
    model: prep.model,
    request: {
      contents: [{ role: 'user', parts: [{ text: prompt }] }],
      generationConfig: {
        temperature: 0.3,
        responseMimeType: 'application/json',
        responseSchema: {
          type: 'OBJECT',
          properties: {
            summary: { type: 'STRING' },
            tips: {
              type: 'ARRAY',
              items: {
                type: 'OBJECT',
                properties: { id: { type: 'STRING' }, tip: { type: 'STRING' } },
                required: ['id', 'tip'],
              },
            },
          },
          required: ['summary', 'tips'],
        },
      },
    },
  },
}];'''
ASSEMBLE = r'''// The plan, with Gemini's explanation when it answered.
const optimized = $('Optimiser la tournée').first().json;
if (!optimized.plan) {
  return [{ json: { ok: false, error: optimized.error || 'Tournée impossible.' } }];
}
const g = $input.first().json;
let explanation = null;
let explainError = null;
if (g.error) {
  explainError = typeof g.error === 'string' ? g.error
      : (g.error.message || JSON.stringify(g.error)).slice(0, 200);
} else {
  try {
    const text = (g.candidates?.[0]?.content?.parts || [])
        .map((p) => p.text || '').join('');
    explanation = JSON.parse(text);
  } catch (e) {
    explanation = null;
  }
}
const plan = optimized.plan;
const gains = [
  plan.gain_min > 0 ? `${plan.gain_min} min` : null,
  plan.gain_km > 0 ? `${plan.gain_km} km` : null,
].filter(Boolean).join(' et ');
const fallback = gains
  ? `Cet ordre respecte les créneaux et les priorités et vous fait gagner ${gains} par rapport à l'ordre des créneaux ; fin prévue vers ${plan.end}.`
  : `Cet ordre respecte au mieux les créneaux et les priorités ; fin prévue vers ${plan.end}.`;
return [{
  json: {
    ok: true,
    task: 'tour',
    result: {
      ...plan,
      summary: explanation?.summary || fallback,
      tips: Array.isArray(explanation?.tips) ? explanation.tips : [],
      explained: !!explanation,
      explain_error: explainError,
    },
  },
}];'''

nodes = [
    {
        "parameters": {
            "httpMethod": "POST",
            "path": "residry-ai",
            "responseMode": "responseNode",
            "options": {},
        },
        "id": "a1b2c3d4-0001-4000-8000-000000000001",
        "name": "Appel de l'app",
        "type": "n8n-nodes-base.webhook",
        "typeVersion": 2,
        "position": [0, 0],
        "webhookId": "ce9b11fc-5fab-40bb-83f3-8fc0e6f786ac",
    },
    {
        "parameters": {"jsCode": PREPARE.strip()},
        "id": "a1b2c3d4-0001-4000-8000-000000000002",
        "name": "Préparer la demande",
        "type": "n8n-nodes-base.code",
        "typeVersion": 2,
        "position": [220, 0],
    },
    {
        "parameters": {
            "conditions": {
                "options": {
                    "caseSensitive": True,
                    "leftValue": "",
                    "typeValidation": "loose",
                    "version": 2,
                },
                "conditions": [
                    {
                        "id": "c0ffee00-0000-4000-8000-000000000001",
                        "leftValue": "={{ $json.authorized && !$json.unknown }}",
                        "rightValue": "",
                        "operator": {
                            "type": "boolean",
                            "operation": "true",
                            "singleValue": True,
                        },
                    }
                ],
                "combinator": "and",
            },
            "looseTypeValidation": True,
            "options": {},
        },
        "id": "a1b2c3d4-0001-4000-8000-000000000003",
        "name": "Clé valide ?",
        "type": "n8n-nodes-base.if",
        "typeVersion": 2.2,
        "position": [440, 0],
    },
    {
        "parameters": {
            "method": "POST",
            "url": "=https://generativelanguage.googleapis.com/v1beta/models/{{ $json.model }}:generateContent",
            "authentication": "predefinedCredentialType",
            "nodeCredentialType": "googlePalmApi",
            "sendBody": True,
            "specifyBody": "json",
            "jsonBody": "={{ JSON.stringify($json.request) }}",
            "options": {"timeout": 45000},
        },
        "id": "a1b2c3d4-0001-4000-8000-000000000004",
        "name": "Gemini",
        "type": "n8n-nodes-base.httpRequest",
        "typeVersion": 4.2,
        "position": [660, -100],
        "credentials": {"googlePalmApi": CREDENTIAL},
        "onError": "continueRegularOutput",
        "retryOnFail": True,
        "maxTries": 3,
        "waitBetweenTries": 2000,
    },
    {
        "parameters": {
            "conditions": {
                "options": {
                    "caseSensitive": True,
                    "leftValue": "",
                    "typeValidation": "loose",
                    "version": 2,
                },
                "conditions": [
                    {
                        "id": "c0ffee00-0000-4000-8000-000000000002",
                        "leftValue": "={{ !!$json.error && !!$('Préparer la demande').first().json.fallback }}",
                        "rightValue": "",
                        "operator": {
                            "type": "boolean",
                            "operation": "true",
                            "singleValue": True,
                        },
                    }
                ],
                "combinator": "and",
            },
            "looseTypeValidation": True,
            "options": {},
        },
        "id": "a1b2c3d4-0001-4000-8000-000000000008",
        "name": "Gemini surchargé ?",
        "type": "n8n-nodes-base.if",
        "typeVersion": 2.2,
        "position": [880, -100],
    },
    {
        "parameters": {
            "method": "POST",
            "url": "=https://generativelanguage.googleapis.com/v1beta/models/{{ $('Préparer la demande').first().json.fallback }}:generateContent",
            "authentication": "predefinedCredentialType",
            "nodeCredentialType": "googlePalmApi",
            "sendBody": True,
            "specifyBody": "json",
            "jsonBody": "={{ JSON.stringify($('Préparer la demande').first().json.request) }}",
            "options": {"timeout": 45000},
        },
        "id": "a1b2c3d4-0001-4000-8000-000000000009",
        "name": "Gemini (modèle de secours)",
        "type": "n8n-nodes-base.httpRequest",
        "typeVersion": 4.2,
        "position": [1100, -220],
        "credentials": {"googlePalmApi": CREDENTIAL},
        "onError": "continueRegularOutput",
        "retryOnFail": True,
        "maxTries": 3,
        "waitBetweenTries": 2000,
    },
    {
        "parameters": {"jsCode": READ.strip()},
        "id": "a1b2c3d4-0001-4000-8000-000000000005",
        "name": "Lire la réponse",
        "type": "n8n-nodes-base.code",
        "typeVersion": 2,
        "position": [1320, -100],
    },
    {
        "parameters": {
            "respondWith": "json",
            "responseBody": "={{ JSON.stringify($json) }}",
            "options": {"responseCode": 200},
        },
        "id": "a1b2c3d4-0001-4000-8000-000000000006",
        "name": "Répondre à l'app",
        "type": "n8n-nodes-base.respondToWebhook",
        "typeVersion": 1.1,
        "position": [1540, -100],
    },
    {
        "parameters": {
            "respondWith": "json",
            "responseBody": '={"ok": false, "error": "Accès refusé"}',
            "options": {"responseCode": 401},
        },
        "id": "a1b2c3d4-0001-4000-8000-000000000007",
        "name": "Refuser",
        "type": "n8n-nodes-base.respondToWebhook",
        "typeVersion": 1.1,
        "position": [660, 120],
    },

    {
        "parameters": {
            "conditions": {
                "options": {
                    "caseSensitive": True,
                    "leftValue": "",
                    "typeValidation": "loose",
                    "version": 2,
                },
                "conditions": [
                    {
                        "id": "c0ffee00-0000-4000-8000-000000000003",
                        "leftValue": "={{ $json.task === 'tour' }}",
                        "rightValue": "",
                        "operator": {
                            "type": "boolean",
                            "operation": "true",
                            "singleValue": True,
                        },
                    }
                ],
                "combinator": "and",
            },
            "looseTypeValidation": True,
            "options": {},
        },
        "id": "a1b2c3d4-0001-4000-8000-000000000010",
        "name": "Tournée ?",
        "type": "n8n-nodes-base.if",
        "typeVersion": 2.2,
        "position": [560, -40],
    },
    {
        "parameters": {
            "url": "={{ $json.table_url }}",
            "sendHeaders": True,
            "headerParameters": {
                "parameters": [
                    {"name": "User-Agent", "value": "ResiDry/1.0 (com.residry.app)"}
                ]
            },
            "options": {"timeout": 20000},
        },
        "id": "a1b2c3d4-0001-4000-8000-000000000011",
        "name": "OSRM (temps de trajet)",
        "type": "n8n-nodes-base.httpRequest",
        "typeVersion": 4.2,
        "position": [780, -420],
        "onError": "continueRegularOutput",
        "retryOnFail": True,
        "maxTries": 2,
        "waitBetweenTries": 1500,
    },
    {
        "parameters": {"jsCode": OPTIMIZE},
        "id": "a1b2c3d4-0001-4000-8000-000000000012",
        "name": "Optimiser la tournée",
        "type": "n8n-nodes-base.code",
        "typeVersion": 2,
        "position": [1000, -420],
    },
    {
        "parameters": {
            "method": "POST",
            "url": "=https://generativelanguage.googleapis.com/v1beta/models/{{ $json.model }}:generateContent",
            "authentication": "predefinedCredentialType",
            "nodeCredentialType": "googlePalmApi",
            "sendBody": True,
            "specifyBody": "json",
            "jsonBody": "={{ JSON.stringify($json.request) }}",
            "options": {"timeout": 45000},
        },
        "id": "a1b2c3d4-0001-4000-8000-000000000013",
        "name": "Gemini (explication)",
        "type": "n8n-nodes-base.httpRequest",
        "typeVersion": 4.2,
        "position": [1220, -420],
        "credentials": {"googlePalmApi": CREDENTIAL},
        "onError": "continueRegularOutput",
        "retryOnFail": True,
        "maxTries": 3,
        "waitBetweenTries": 2000,
    },
    {
        "parameters": {"jsCode": ASSEMBLE},
        "id": "a1b2c3d4-0001-4000-8000-000000000014",
        "name": "Assembler la tournée",
        "type": "n8n-nodes-base.code",
        "typeVersion": 2,
        "position": [1440, -420],
    },
]

connections = {
    "Appel de l'app": {"main": [[{"node": "Préparer la demande", "type": "main", "index": 0}]]},
    "Préparer la demande": {"main": [[{"node": "Clé valide ?", "type": "main", "index": 0}]]},
    "Clé valide ?": {
        "main": [
            [{"node": "Tournée ?", "type": "main", "index": 0}],
            [{"node": "Refuser", "type": "main", "index": 0}],
        ]
    },
    "Tournée ?": {
        "main": [
            [{"node": "OSRM (temps de trajet)", "type": "main", "index": 0}],
            [{"node": "Gemini", "type": "main", "index": 0}],
        ]
    },
    "Gemini": {"main": [[{"node": "Gemini surchargé ?", "type": "main", "index": 0}]]},
    "Gemini surchargé ?": {
        "main": [
            [{"node": "Gemini (modèle de secours)", "type": "main", "index": 0}],
            [{"node": "Lire la réponse", "type": "main", "index": 0}],
        ]
    },
    "Gemini (modèle de secours)": {"main": [[{"node": "Lire la réponse", "type": "main", "index": 0}]]},
    "Lire la réponse": {"main": [[{"node": "Répondre à l'app", "type": "main", "index": 0}]]},
    "OSRM (temps de trajet)": {"main": [[{"node": "Optimiser la tournée", "type": "main", "index": 0}]]},
    "Optimiser la tournée": {"main": [[{"node": "Gemini (explication)", "type": "main", "index": 0}]]},
    "Gemini (explication)": {"main": [[{"node": "Assembler la tournée", "type": "main", "index": 0}]]},
    "Assembler la tournée": {"main": [[{"node": "Répondre à l'app", "type": "main", "index": 0}]]},
}

workflow = {
    "id": "ResiDryAI0000001",
    "name": "ResiDry IA – livreurs",
    "nodes": nodes,
    "connections": connections,
    "settings": {"executionOrder": "v1"},
    "active": False,
    "pinData": {},
}

with open(output, "w", encoding="utf-8") as f:
    json.dump(workflow, f, ensure_ascii=False, indent=2)
print("written", output)
