import 'dart:async';
import 'dart:math';
import 'package:http/http.dart' as http;

/// Service IA permettant de générer automatiquement une description
/// commerciale et professionnelle pour une société de lavage/partenaire
/// en se basant sur les champs remplis dans le formulaire.
class AiCompanyDescriptionService {
  AiCompanyDescriptionService._();
  static final AiCompanyDescriptionService instance =
      AiCompanyDescriptionService._();

  /// Génère une description en faisant un appel IA si possible,
  /// avec bascule immédiate sur un moteur génératif contextuel hors-ligne.
  Future<String> generateDescription({
    required String nom,
    String? adresse,
    String? capacite,
    String? statut,
    String? telephone,
    String? email,
  }) async {
    final cleanNom = nom.trim().isEmpty ? 'Notre blanchisserie partenaire' : nom.trim();
    final cleanAdresse = adresse?.trim() ?? '';
    final cleanCapacite = capacite?.trim() ?? '120';
    final cleanStatut = statut?.trim() ?? 'Actif';

    // 1. Essai via un endpoint LLM rapide en ligne (Pollinations AI)
    try {
      final prompt =
          'Rédige une description professionnelle très concise (1 à 2 phrases courtes, en français, maximum 160 caractères) '
          'pour la société de pressing/blanchisserie "$cleanNom"'
          '${cleanAdresse.isNotEmpty ? ', située à "$cleanAdresse"' : ''}'
          ' avec une capacité de traitement de $cleanCapacite kg/jour.'
          ' Mets en valeur la rapidité, l\'éco-responsabilité et la qualité de lavage pour les résidents.'
          ' Réponds uniquement par le texte sans guillemets ni préambule.';

      final uri = Uri.parse(
        'https://text.pollinations.ai/${Uri.encodeComponent(prompt)}?model=openai&seed=${Random().nextInt(10000)}',
      );

      final response = await http
          .get(uri)
          .timeout(const Duration(seconds: 4));

      if (response.statusCode == 200 && response.body.trim().isNotEmpty) {
        String result = response.body.trim();
        if (result.startsWith('"') && result.endsWith('"')) {
          result = result.substring(1, result.length - 1);
        }
        if (result.isNotEmpty && !result.toLowerCase().contains('error')) {
          return result;
        }
      }
    } catch (_) {
      // Si hors-ligne ou timeout, bascule instantanée sur le générateur contextuel
    }

    // 2. Générateur contextuel intelligent (fonctionne toujours hors-ligne)
    return _generateContextualDescription(
      nom: cleanNom,
      adresse: cleanAdresse,
      capacite: cleanCapacite,
      statut: cleanStatut,
    );
  }

  String _generateContextualDescription({
    required String nom,
    required String adresse,
    required String capacite,
    required String statut,
  }) {
    final random = Random();
    final location =
        adresse.isNotEmpty ? ' basée à $adresse' : ' au service du réseau ResiDry';

    final options = [
      'Partenaire certifié ResiDry$location, $nom assure un traitement textile rapide et éco-responsable avec une capacité quotidienne de ${capacite}kg.',
      'Spécialiste de la blanchisserie moderne$location, $nom garantit aux résidents un soin délicat du linge et une prise en charge optimale de ${capacite}kg/jour.',
      '$nom met à profit sa cadence de traitement de ${capacite}kg/jour$location pour offrir un service de lavage et repassage ponctuel et soigné.',
      'Acteur engagé du lavage basse consommation$location, $nom prend en charge jusqu\'à ${capacite}kg de textiles par jour avec un suivi qualité rigoureux.',
      'Avec une capacité active de ${capacite}kg/jour, $nom dessert les casiers connectés$location pour une expérience de conciergerie textile sans faille.',
    ];

    return options[random.nextInt(options.length)];
  }
}
