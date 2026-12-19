import 'package:flutter/material.dart';
import '../../../../core/services/ai_company_description_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../domain/models/societe_lavage.dart';

class SocieteFormDialog extends StatefulWidget {
  const SocieteFormDialog({
    super.key,
    this.societe,
    required this.onSave,
  });

  final SocieteLavage? societe;
  final ValueChanged<SocieteLavage> onSave;

  @override
  State<SocieteFormDialog> createState() => _SocieteFormDialogState();
}

class _SocieteFormDialogState extends State<SocieteFormDialog> {
  static const _aiColor = Color(0xFF7C3AED);
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nomController;
  late final TextEditingController _adresseController;
  late final TextEditingController _telephoneController;
  late final TextEditingController _emailController;
  late final TextEditingController _capaciteController;
  late final TextEditingController _descriptionController;
  late String _statut;
  bool _isGeneratingAi = false;

  @override
  void initState() {
    super.initState();
    final s = widget.societe;
    _nomController = TextEditingController(text: s?.nom ?? '');
    _adresseController = TextEditingController(text: s?.adresse ?? '');
    _telephoneController = TextEditingController(text: s?.telephone ?? '');
    _emailController = TextEditingController(text: s?.email ?? '');
    _capaciteController =
        TextEditingController(text: (s?.capaciteMaxKg ?? 120).toString());
    _descriptionController = TextEditingController(text: s?.description ?? '');
    _statut = s?.statut ?? 'Actif';
  }

  @override
  void dispose() {
    _nomController.dispose();
    _adresseController.dispose();
    _telephoneController.dispose();
    _emailController.dispose();
    _capaciteController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _generateAiDescription() async {
    final nom = _nomController.text.trim();
    if (nom.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Veuillez d\'abord saisir le nom de la société.'),
          backgroundColor: Colors.orangeAccent,
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    setState(() => _isGeneratingAi = true);

    try {
      final generated =
          await AiCompanyDescriptionService.instance.generateDescription(
        nom: nom,
        adresse: _adresseController.text.trim(),
        capacite: _capaciteController.text.trim(),
        statut: _statut,
        telephone: _telephoneController.text.trim(),
        email: _emailController.text.trim(),
      );

      if (mounted) {
        setState(() {
          _descriptionController.text = generated;
        });

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Row(
              children: [
                Icon(Icons.auto_awesome, color: Colors.amber, size: 20),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Description générée par l\'IA avec succès !',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            backgroundColor: AppColors.navy,
            behavior: SnackBarBehavior.floating,
            duration: Duration(seconds: 2),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Impossible de générer la description pour le moment.'),
            backgroundColor: Colors.redAccent,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isGeneratingAi = false);
      }
    }
  }

  void _submit() {
    if (_formKey.currentState?.validate() ?? false) {
      final isEdit = widget.societe != null;
      final updated = SocieteLavage(
        id: isEdit ? widget.societe!.id : 'SOC-${DateTime.now().millisecondsSinceEpoch % 10000}',
        nom: _nomController.text.trim(),
        adresse: _adresseController.text.trim(),
        telephone: _telephoneController.text.trim(),
        email: _emailController.text.trim(),
        statut: _statut,
        datePartenariat: isEdit ? widget.societe!.datePartenariat : DateTime.now(),
        noteEvaluation: isEdit ? widget.societe!.noteEvaluation : 4.5,
        capaciteMaxKg: int.tryParse(_capaciteController.text.trim()) ?? 120,
        iotHealthScore: isEdit ? widget.societe!.iotHealthScore : 95,
        description: _descriptionController.text.trim(),
        machines: isEdit ? widget.societe!.machines : [],
      );

      widget.onSave(updated);
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.societe != null;
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.navy.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      isEdit ? Icons.edit_rounded : Icons.add_business_rounded,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      isEdit ? 'Modifier la Société' : 'Ajouter une Société',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: AppColors.navy,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              const Divider(height: 1, color: AppColors.line),
              const SizedBox(height: 18),

              // Nom de la société
              TextFormField(
                controller: _nomController,
                decoration: _buildInputDecoration(
                  label: 'Nom de la Société *',
                  icon: Icons.business_rounded,
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Le nom de la société est obligatoire.';
                  }
                  if (value.trim().length < 3) {
                    return 'Le nom doit contenir au moins 3 caractères.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),

              // Adresse
              TextFormField(
                controller: _adresseController,
                decoration: _buildInputDecoration(
                  label: 'Adresse complète *',
                  icon: Icons.location_on_rounded,
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'L’adresse est obligatoire.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),

              // Row Telephone & Email
              if (MediaQuery.sizeOf(context).width < 440) ...[
                TextFormField(
                      controller: _telephoneController,
                      keyboardType: TextInputType.phone,
                      decoration: _buildInputDecoration(
                        label: 'Téléphone *',
                        icon: Icons.phone_rounded,
                      ),
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return 'Téléphone requis.';
                        }
                        if (value.trim().length < 8) {
                          return 'Au moins 8 chiffres.';
                        }
                        return null;
                      },
                    ),
                const SizedBox(height: 14),
                TextFormField(
                      controller: _emailController,
                      keyboardType: TextInputType.emailAddress,
                      decoration: _buildInputDecoration(
                        label: 'Email *',
                        icon: Icons.email_rounded,
                      ),
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return 'Email requis.';
                        }
                        final emailRegex = RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$');
                        if (!emailRegex.hasMatch(value.trim())) {
                          return 'Email non valide.';
                        }
                        return null;
                      },
                    ),
              ] else
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _telephoneController,
                        keyboardType: TextInputType.phone,
                        decoration: _buildInputDecoration(
                          label: 'Téléphone *',
                          icon: Icons.phone_rounded,
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Téléphone requis.';
                          }
                          if (value.trim().length < 8) {
                            return 'Au moins 8 chiffres.';
                          }
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _emailController,
                        keyboardType: TextInputType.emailAddress,
                        decoration: _buildInputDecoration(
                          label: 'Email *',
                          icon: Icons.email_rounded,
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Email requis.';
                          }
                          final emailRegex = RegExp(
                            r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$',
                          );
                          if (!emailRegex.hasMatch(value.trim())) {
                            return 'Email non valide.';
                          }
                          return null;
                        },
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 14),

              // Row Statut & Capacité
              if (MediaQuery.sizeOf(context).width < 440) ...[
                DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _statut,
                      decoration: _buildInputDecoration(
                        label: 'Statut',
                        icon: Icons.verified_user_rounded,
                      ),
                      items: const [
                        DropdownMenuItem(value: 'Actif', child: Text('Actif')),
                        DropdownMenuItem(
                          value: 'Sous Maintenance',
                          child: Text('Sous Maintenance'),
                        ),
                        DropdownMenuItem(value: 'Inactif', child: Text('Inactif')),
                      ],
                      onChanged: (val) {
                        if (val != null) setState(() => _statut = val);
                      },
                    ),
                const SizedBox(height: 14),
                TextFormField(
                      controller: _capaciteController,
                      keyboardType: TextInputType.number,
                      decoration: _buildInputDecoration(
                        label: 'Capacité (Kg) *',
                        icon: Icons.fitness_center_rounded,
                      ),
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return 'Capacité requise.';
                        }
                        final cap = int.tryParse(value.trim());
                        if (cap == null || cap <= 0) {
                          return 'Valeur invalide (>0).';
                        }
                        return null;
                      },
                    ),
              ] else
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _statut,
                        decoration: _buildInputDecoration(
                          label: 'Statut',
                          icon: Icons.verified_user_rounded,
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'Actif',
                            child: Text('Actif'),
                          ),
                          DropdownMenuItem(
                            value: 'Sous Maintenance',
                            child: Text('Sous Maintenance'),
                          ),
                          DropdownMenuItem(
                            value: 'Inactif',
                            child: Text('Inactif'),
                          ),
                        ],
                        onChanged: (val) {
                          if (val != null) setState(() => _statut = val);
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _capaciteController,
                        keyboardType: TextInputType.number,
                        decoration: _buildInputDecoration(
                          label: 'Capacité (Kg) *',
                          icon: Icons.fitness_center_rounded,
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Capacité requise.';
                          }
                          final cap = int.tryParse(value.trim());
                          if (cap == null || cap <= 0) {
                            return 'Valeur invalide (>0).';
                          }
                          return null;
                        },
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 14),

              // Description avec Assistant IA
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      const Text(
                        'Description / Notes',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.navy,
                        ),
                      ),
                      InkWell(
                        onTap: _isGeneratingAi ? null : _generateAiDescription,
                        borderRadius: BorderRadius.circular(20),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 250),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: _isGeneratingAi
                                ? _aiColor.withValues(alpha: 0.15)
                                : _aiColor.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: _isGeneratingAi
                                  ? _aiColor
                                  : _aiColor.withValues(alpha: 0.3),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_isGeneratingAi)
                                const SizedBox(
                                  width: 12,
                                  height: 12,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: _aiColor,
                                  ),
                                )
                              else
                                const Icon(
                                  Icons.auto_awesome_rounded,
                                  size: 14,
                                  color: _aiColor,
                                ),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  _isGeneratingAi
                                      ? 'Génération...'
                                      : 'Générer avec l\'IA',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: _aiColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _descriptionController,
                    maxLines: 3,
                    decoration: _buildInputDecoration(
                      label: 'Description de la société',
                      icon: Icons.description_rounded,
                      suffixIcon: Tooltip(
                        message: 'Générer le texte par IA selon le formulaire',
                        child: IconButton(
                          icon: _isGeneratingAi
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: _aiColor,
                                  ),
                                )
                              : const Icon(
                                  Icons.auto_awesome_rounded,
                                  color: _aiColor,
                                  size: 20,
                                ),
                          onPressed:
                              _isGeneratingAi ? null : _generateAiDescription,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),

              // Action buttons
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 4,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Annuler', style: TextStyle(color: AppColors.muted)),
                  ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.navy,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: _submit,
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: Text(isEdit ? 'Enregistrer' : 'Ajouter'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  InputDecoration _buildInputDecoration({
    required String label,
    required IconData icon,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(fontSize: 13, color: AppColors.muted),
      prefixIcon: Icon(icon, size: 20, color: AppColors.navy),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: AppColors.cream.withValues(alpha: 0.5),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.navy, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.redAccent),
      ),
    );
  }
}
