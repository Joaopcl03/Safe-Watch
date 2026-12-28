import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:safe_watch/core/theme/theme.dart';
import 'package:safe_watch/core/utils/url_security.dart';
import 'package:safe_watch/features/profile/controllers/user_profile_controller.dart';
import 'package:safe_watch/features/profile/models/user_profile_model.dart';

// ============================================================================
// Safe Watch — Editar Perfil (screenshot #13)
// ============================================================================

class EditProfileTemplate extends ConsumerStatefulWidget {
  const EditProfileTemplate({super.key});

  @override
  ConsumerState<EditProfileTemplate> createState() =>
      _EditProfileTemplateState();
}

class _EditProfileTemplateState extends ConsumerState<EditProfileTemplate> {
  late TextEditingController _nameCtrl;
  late TextEditingController _birthYearCtrl;
  late TextEditingController _genderCtrl;
  late TextEditingController _countryCtrl;
  late TextEditingController _avatarCtrl;
  late TextEditingController _coverCtrl;
  bool _initialized = false;

  void _init(UserProfileModel profile) {
    if (_initialized) return;
    _nameCtrl = TextEditingController(text: profile.displayName);
    _birthYearCtrl = TextEditingController(text: '${profile.birthYear}');
    _genderCtrl = TextEditingController(text: profile.gender);
    _countryCtrl = TextEditingController(text: profile.country);
    _avatarCtrl = TextEditingController(text: profile.avatarUrl);
    _coverCtrl = TextEditingController(text: profile.coverUrl);
    _initialized = true;
  }

  @override
  void dispose() {
    if (_initialized) {
      _nameCtrl.dispose();
      _birthYearCtrl.dispose();
      _genderCtrl.dispose();
      _countryCtrl.dispose();
      _avatarCtrl.dispose();
      _coverCtrl.dispose();
    }
    super.dispose();
  }

  Future<void> _save(UserProfileModel current) async {
    final avatar = _avatarCtrl.text.trim();
    final cover = _coverCtrl.text.trim();
    if ((avatar.isNotEmpty && !isSafePublicHttpsUrl(avatar)) ||
        (cover.isNotEmpty && !isSafePublicHttpsUrl(cover))) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Informe apenas URLs HTTPS públicas válidas para as imagens.'),
        ),
      );
      return;
    }

    final updated = current.copyWith(
      displayName: _nameCtrl.text.trim().isNotEmpty
          ? _nameCtrl.text.trim()
          : current.displayName,
      birthYear: int.tryParse(_birthYearCtrl.text.trim()) ?? current.birthYear,
      gender: _genderCtrl.text.trim(),
      country: _countryCtrl.text.trim(),
      avatarUrl: avatar,
      coverUrl: cover,
    );
    await ref.read(userProfileControllerProvider.notifier).updateProfile(updated);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Perfil atualizado!')),
      );
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile =
        ref.watch(userProfileControllerProvider).valueOrNull ?? const UserProfileModel();
    _init(profile);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text('Editar perfil'),
        actions: [
          TextButton(
            onPressed: () => _save(profile),
            child: const Text(
              'SALVAR',
              style: TextStyle(
                color: SwBrandColors.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(SwSpacing.md),
        children: [
          _EditField(
            label: 'Nome de exibição',
            controller: _nameCtrl,
          ),
          _EditField(
            label: 'URL da foto do perfil',
            controller: _avatarCtrl,
            hint: 'https://...',
          ),
          _EditField(
            label: 'URL da foto de capa',
            controller: _coverCtrl,
            hint: 'https://...',
          ),
          const SizedBox(height: SwSpacing.md),
          const Divider(height: 1),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: SwSpacing.md),
            child: Text(
              'Informações pessoais',
              style: TextStyle(
                color: SwNeutralColors.white,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          _EditField(
            label: 'Ano de nascimento',
            controller: _birthYearCtrl,
            keyboardType: TextInputType.number,
          ),
          _EditField(
            label: 'Gênero',
            controller: _genderCtrl,
          ),
          _EditField(
            label: 'País',
            controller: _countryCtrl,
          ),
        ],
      ),
    );
  }
}

class _EditField extends StatelessWidget {
  const _EditField({
    required this.label,
    required this.controller,
    this.hint,
    this.keyboardType,
  });

  final String label;
  final TextEditingController controller;
  final String? hint;
  final TextInputType? keyboardType;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: SwSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: SwNeutralColors.white,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: controller,
            keyboardType: keyboardType,
            style: const TextStyle(
              color: SwBrandColors.actionBlue,
              fontSize: 16,
              fontWeight: FontWeight.w500,
            ),
            decoration: InputDecoration(
              hintText: hint,
              fillColor: SwSurfaceColors.cardElevated,
            ),
          ),
        ],
      ),
    );
  }
}
