import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../data/ai_assistant_service.dart';

/// Debug: address of the n8n server (it changes with each free tunnel)
/// and its key, with a connection test.
class AiSettingsCard extends StatefulWidget {
  const AiSettingsCard({super.key});

  @override
  State<AiSettingsCard> createState() => _AiSettingsCardState();
}

class _AiSettingsCardState extends State<AiSettingsCard> {
  final _url = TextEditingController();
  final _key = TextEditingController();
  bool _loading = true;
  bool _testing = false;
  String? _result;
  bool _ok = false;

  @override
  void initState() {
    super.initState();
    AiConfig.load().then((config) {
      if (!mounted) return;
      setState(() {
        _url.text = config.url;
        _key.text = config.key;
        _loading = false;
      });
    });
  }

  @override
  void dispose() {
    _url.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _saveAndTest() async {
    final config = AiConfig(url: _url.text.trim(), key: _key.text.trim());
    setState(() {
      _testing = true;
      _result = null;
    });
    await config.save();
    try {
      await AiAssistantService(config: () async => config).ping();
      _ok = true;
      _result = 'Connexion réussie : n8n et Gemini répondent.';
    } on AiUnavailableException catch (error) {
      _ok = false;
      _result = error.message;
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.line),
      ),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Row(
                  children: [
                    Icon(Icons.auto_awesome_rounded, color: Color(0xFF7457E8)),
                    SizedBox(width: 8),
                    Text(
                      'Serveur IA (n8n)',
                      style: TextStyle(
                        color: AppColors.navy,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _url,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'Adresse du tunnel',
                    hintText: 'https://xxxx.trycloudflare.com',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _key,
                  obscureText: true,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'Clé du workflow (X-ResiDry-Key)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: _testing ? null : _saveAndTest,
                  icon: _testing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.wifi_tethering_rounded),
                  label: const Text('Enregistrer et tester'),
                ),
                if (_result != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _result!,
                    style: TextStyle(
                      color: _ok
                          ? const Color(0xFF2E9E6B)
                          : const Color(0xFFE45858),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}
