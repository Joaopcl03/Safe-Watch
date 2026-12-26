import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:safe_watch/core/api/api_config.dart';
import 'package:safe_watch/core/config/env_config.dart';
import 'package:safe_watch/core/routes/app_route.dart';
import 'package:safe_watch/core/theme/theme.dart';
import 'package:safe_watch/features/profile/controllers/custom_lists_controller.dart';
import 'package:safe_watch/features/profile/controllers/google_drive_sync_controller.dart';
import 'package:safe_watch/features/profile/controllers/user_profile_controller.dart';
import 'package:safe_watch/features/reading/controllers/reading_library_controller.dart';
import 'package:safe_watch/features/reading/templates/reading_template.dart';
import 'package:safe_watch/features/search/controllers/search_controller.dart';
import 'package:safe_watch/features/watched_list/controllers/watched_list_controller.dart';
import 'package:safe_watch/main.dart' show kPrefsTmdbApiKey;
import 'package:safe_watch/shared/widgets/sw_brand_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ============================================================================
// Safe Watch — Configurações (API Key TMDB, Sync em lote, Backup JSON)
// ============================================================================

class SettingsTemplate extends ConsumerStatefulWidget {
  const SettingsTemplate({super.key});

  @override
  ConsumerState<SettingsTemplate> createState() => _SettingsTemplateState();
}

class _SettingsTemplateState extends ConsumerState<SettingsTemplate> {
  final _keyCtrl = TextEditingController();
  bool _obscure = true;
  bool _enriching = false;
  String _enrichStatus = '';

  @override
  void initState() {
    super.initState();
    _keyCtrl.text = ApiConfig.tmdbApiKey;
  }

  @override
  void dispose() {
    _keyCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveTmdbKey() async {
    final trimmed = _keyCtrl.text.trim();
    final prefs = await SharedPreferences.getInstance();
    if (trimmed.isEmpty) {
      await prefs.remove(kPrefsTmdbApiKey);
      ApiConfig.runtimeTmdbApiKey = null;
    } else {
      await prefs.setString(kPrefsTmdbApiKey, trimmed);
      ApiConfig.runtimeTmdbApiKey = trimmed;
    }
    ref.invalidate(trendingMediaProvider);
    ref.invalidate(upcomingMediaProvider);
    ref.invalidate(popularMediaProvider);
    ref.invalidate(searchMediaControllerProvider);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            trimmed.isEmpty
                ? 'Override de chave removido.'
                : 'Chave TMDB salva com sucesso!',
          ),
        ),
      );
      setState(() {});
    }
  }

  Future<void> _runBatchEnrich() async {
    if (!ApiConfig.hasTmdbApiKey) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Configure uma chave válida do TMDB primeiro.'),
        ),
      );
      return;
    }
    setState(() {
      _enriching = true;
      _enrichStatus = 'Buscando metadados e pôsteres...';
    });
    final updated = await ref
        .read(watchedListControllerProvider.notifier)
        .enrichBatchFromTmdb(
          tmdbClient: ref.read(tmdbClientProvider),
          maxItems: 100,
          onProgress: (done, total, ok) {
            if (mounted) {
              setState(() {
                _enrichStatus = '$done/$total processados ($ok atualizados)';
              });
            }
          },
        );
    if (mounted) {
      setState(() {
        _enriching = false;
        _enrichStatus = updated > 0
            ? 'Concluído! $updated itens atualizados.'
            : 'Nenhum item atualizado (verifique se a chave TMDB é válida).';
      });
    }
  }

  Future<void> _exportBackup() async {
    final json = await ref
        .read(watchedListControllerProvider.notifier)
        .exportBackupJson();
    await Clipboard.setData(ClipboardData(text: json));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Backup JSON copiado (${(json.length / 1024).toStringAsFixed(0)} KB)!',
          ),
        ),
      );
    }
  }

  Future<void> _importBackup() async {
    final ctrl = TextEditingController();
    final raw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Importar backup JSON'),
        content: TextField(
          controller: ctrl,
          maxLines: 6,
          decoration: const InputDecoration(
            hintText: 'Cole aqui o conteúdo do backup JSON...',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('CANCELAR'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('IMPORTAR'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (raw == null || raw.isEmpty) return;
    try {
      await ref
          .read(watchedListControllerProvider.notifier)
          .importBackupJson(raw);
      await ref.read(customListsControllerProvider.notifier).reload();
      await ref.read(userProfileControllerProvider.notifier).reload();
      await ref.read(readingLibraryControllerProvider.notifier).reload();
      await ref.read(customMangaSourcesProvider.notifier).reload();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Backup importado com sucesso!')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao importar backup: $e')),
        );
      }
    }
  }

  Future<void> _confirmClearLocal() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Limpar dados locais?'),
        content: const Text(
          'Isso apagará séries, filmes, listas e perfil salvos neste aparelho. '
          'Se você usa Google Drive, seu backup na nuvem não será apagado.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('CANCELAR'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: SwSupportColors.error,
              foregroundColor: SwNeutralColors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('LIMPAR'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await ref.read(watchedListControllerProvider.notifier).clearAllLocalData();
      await ref.read(customListsControllerProvider.notifier).reload();
      await ref.read(userProfileControllerProvider.notifier).reload();
      await ref.read(readingLibraryControllerProvider.notifier).reload();
      await ref.read(customMangaSourcesProvider.notifier).reload();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Dados locais limpos!')),
        );
      }
    }
  }

  Future<void> _connectGoogleDrive() async {
    final notifier = ref.read(googleDriveSyncControllerProvider.notifier);
    final foundBackup = await notifier.signInAndCheckBackup();
    if (!mounted) return;
    if (foundBackup == true) {
      final choice = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Backup encontrado no Drive'),
          content: const Text(
            'Já existe um backup do SafeWatch nesta conta Google.\n'
            'O que você deseja fazer?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'upload'),
              child: const Text('ENVIAR LOCAIS'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, 'restore'),
              child: const Text('RESTAURAR DA NUVEM'),
            ),
          ],
        ),
      );
      if (choice == 'restore') {
        final ok = await notifier.restoreFromDrive();
        if (mounted && ok) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Dados restaurados do Google Drive!')),
          );
        }
      } else if (choice == 'upload') {
        final ok = await notifier.uploadNow();
        if (mounted && ok) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Dados enviados para o Google Drive!')),
          );
        }
      }
    } else if (foundBackup == false) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Conectado! Primeiro backup salvo no seu Google Drive.'),
        ),
      );
    }
  }

  String _formatSyncTime(DateTime dt) {
    final dd = dt.day.toString().padLeft(2, '0');
    final mm = dt.month.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$dd/$mm às $hh:$min';
  }

  @override
  Widget build(BuildContext context) {
    final items =
        ref.watch(watchedListControllerProvider).valueOrNull ?? const [];
    final withoutPoster =
        items.where((i) => i.effectivePosterUrl.isEmpty).length;
    final drive = ref.watch(googleDriveSyncControllerProvider);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.chevron_left, size: 32),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text('Configurações'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(SwSpacing.md),
        children: [
          // ── Backup na Nuvem (Google Drive por usuário) ─────────────
          Container(
            padding: const EdgeInsets.all(SwSpacing.md),
            decoration: BoxDecoration(
              color: SwSurfaceColors.cardElevated,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: drive.isSignedIn
                    ? SwBrandColors.watchedGreen.withValues(alpha: 0.5)
                    : SwSurfaceColors.cardBorder,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.cloud_done_outlined,
                      color: drive.isSignedIn
                          ? SwBrandColors.watchedGreen
                          : SwBrandColors.primary,
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Backup na Nuvem (Google Drive)',
                        style: TextStyle(
                          color: SwNeutralColors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (drive.isSyncing)
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                if (drive.isSignedIn) ...[
                  Row(
                    children: [
                      if (drive.photoUrl != null && drive.photoUrl!.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(right: 10),
                          child: CircleAvatar(
                            radius: 16,
                            backgroundImage: NetworkImage(drive.photoUrl!),
                          ),
                        ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              drive.displayName ?? drive.email ?? 'Conta Google',
                              style: const TextStyle(
                                color: SwNeutralColors.white,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (drive.email != null)
                              Text(
                                drive.email!,
                                style: const TextStyle(
                                  color: SwNeutralColors.gray400,
                                  fontSize: 12,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    drive.lastSyncedAt != null
                        ? 'Último backup: ${_formatSyncTime(drive.lastSyncedAt!)} • Pasta privada appDataFolder'
                        : 'Auto-sync ativo na pasta privada do seu Google Drive.',
                    style: const TextStyle(
                      color: SwNeutralColors.gray400,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ElevatedButton.icon(
                        onPressed: drive.isSyncing
                            ? null
                            : () async {
                                final ok = await ref
                                    .read(googleDriveSyncControllerProvider
                                        .notifier)
                                    .uploadNow();
                                if (context.mounted && ok) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Backup salvo no Google Drive!',
                                      ),
                                    ),
                                  );
                                }
                              },
                        icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                        label: const Text('SINCRONIZAR AGORA'),
                      ),
                      OutlinedButton.icon(
                        onPressed: drive.isSyncing
                            ? null
                            : () async {
                                final ok = await ref
                                    .read(googleDriveSyncControllerProvider
                                        .notifier)
                                    .restoreFromDrive();
                                if (context.mounted && ok) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Backup restaurado do Google Drive!',
                                      ),
                                    ),
                                  );
                                }
                              },
                        icon: const Icon(Icons.cloud_download_outlined, size: 18),
                        label: const Text('RESTAURAR'),
                      ),
                      TextButton(
                        onPressed: drive.isSyncing
                            ? null
                            : () async {
                                final ok = await showDialog<bool>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    title: const Text('Sair da conta?'),
                                    content: const Text(
                                      'Seu backup no Google Drive será mantido. '
                                      'Os dados locais deste aparelho serão limpos.',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () => Navigator.pop(ctx, false),
                                        child: const Text('CANCELAR'),
                                      ),
                                      ElevatedButton(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: SwSupportColors.error,
                                          foregroundColor: SwNeutralColors.white,
                                        ),
                                        onPressed: () => Navigator.pop(ctx, true),
                                        child: const Text('SAIR'),
                                      ),
                                    ],
                                  ),
                                );
                                if (ok == true) {
                                  await ref
                                      .read(googleDriveSyncControllerProvider
                                          .notifier)
                                      .signOutAndClearLocal();
                                  if (context.mounted) {
                                    context.go(SwRoutes.login);
                                  }
                                }
                              },
                        child: const Text(
                          'SAIR DA CONTA',
                          style: TextStyle(color: SwSupportColors.error),
                        ),
                      ),
                    ],
                  ),
                ] else ...[
                  const Text(
                    'Salve automaticamente suas séries, episódios, filmes, listas e perfil '
                    'na pasta oculta (appDataFolder) do seu próprio Google Drive.',
                    style: TextStyle(
                      color: SwNeutralColors.gray400,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: drive.isSyncing ? null : _connectGoogleDrive,
                      icon: const Icon(Icons.login, size: 18),
                      label: const Text('CONECTAR GOOGLE DRIVE'),
                    ),
                  ),
                ],
                if (drive.errorMessage != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    drive.errorMessage!,
                    style: const TextStyle(
                      color: SwSupportColors.error,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: SwSpacing.lg),

          const Text(
            'Chave API do TMDB (v4 Bearer Token)',
            style: TextStyle(
              color: SwNeutralColors.white,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Necessária para Explorar, Busca, detalhes de episódios e pôsteres completos.\n'
            'Obtenha gratuitamente em themoviedb.org/settings/api → "Token de acesso de leitura da API".',
            style: TextStyle(color: SwNeutralColors.gray400, fontSize: 12),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _keyCtrl,
            obscureText: _obscure,
            decoration: InputDecoration(
              hintText: 'eyJhbGciOiJIUzI1NiJ9...',
              suffixIcon: IconButton(
                icon: Icon(
                  _obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                ),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: ElevatedButton(
                  onPressed: _saveTmdbKey,
                  child: const Text('SALVAR CHAVE'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 12),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(
              Icons.auto_fix_high,
              color: SwBrandColors.primary,
            ),
            title: const Text('Atualizar metadados e pôsteres via TMDB'),
            subtitle: Text(
              _enrichStatus.isNotEmpty
                  ? _enrichStatus
                  : '$withoutPoster de ${items.length} itens ainda sem pôster local',
              style: const TextStyle(color: SwNeutralColors.gray400),
            ),
            trailing: _enriching
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : TextButton(
                    onPressed: _runBatchEnrich,
                    child: const Text('ATUALIZAR'),
                  ),
          ),
          const Divider(height: 1),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.link_outlined),
            title: const Text('Trakt.tv'),
            subtitle: Text(
              EnvConfig.isTraktConfigured
                  ? 'Configurado via variáveis de ambiente'
                  : 'Não configurado (modo local ativo)',
              style: const TextStyle(color: SwNeutralColors.gray400),
            ),
          ),
          const Divider(height: 1),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.upload_outlined),
            title: const Text('Exportar backup JSON'),
            subtitle: const Text(
              'Copia toda a biblioteca, listas e perfil',
              style: TextStyle(color: SwNeutralColors.gray400),
            ),
            onTap: _exportBackup,
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.download_outlined),
            title: const Text('Importar backup JSON'),
            subtitle: const Text(
              'Restaura a partir de um JSON colado',
              style: TextStyle(color: SwNeutralColors.gray400),
            ),
            onTap: _importBackup,
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(
              Icons.delete_sweep_outlined,
              color: SwSupportColors.error,
            ),
            title: const Text('Limpar dados locais'),
            subtitle: const Text(
              'Remove séries, filmes, listas e perfil deste aparelho',
              style: TextStyle(color: SwNeutralColors.gray400),
            ),
            onTap: _confirmClearLocal,
          ),
          const Divider(height: 1),
          _buildReadingSettingsCard(),
          const Divider(height: 1),
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: SwBrandIcon(size: 32),
            title: Align(
              alignment: Alignment.centerLeft,
              child: SwBrandWordmark(height: 18),
            ),
            subtitle: Text(
              'Versão 1.0.0 — Tracker pessoal inspirado no TV Time',
              style: TextStyle(color: SwNeutralColors.gray400),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReadingSettingsCard() {
    final readingSettings = ref.watch(readingSettingsProvider);
    final notifier = ref.read(readingSettingsProvider.notifier);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: SwSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 6),
            child: Text(
              'Leitura (Mangás & Manhwas)',
              style: TextStyle(
                color: SwNeutralColors.white,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Economia de dados no leitor'),
            subtitle: const Text(
              'Carrega imagens mais leves (dataSaver) do MangaDex',
              style: TextStyle(color: SwNeutralColors.gray400, fontSize: 12),
            ),
            value: readingSettings.dataSaver,
            onChanged: notifier.setDataSaver,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Área privada em Leitura'),
            subtitle: const Text(
              'Permite acessar obras de classificação madura separadas da biblioteca principal',
              style: TextStyle(color: SwNeutralColors.gray400, fontSize: 12),
            ),
            value: readingSettings.allowErotica,
            onChanged: notifier.setAllowErotica,
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Idioma preferido dos capítulos'),
            trailing: DropdownButton<String>(
              value: readingSettings.preferredLanguage,
              dropdownColor: SwSurfaceColors.card,
              underline: const SizedBox.shrink(),
              items: const [
                DropdownMenuItem(value: 'both', child: Text('PT-BR + EN')),
                DropdownMenuItem(value: 'pt-br', child: Text('Só PT-BR')),
                DropdownMenuItem(value: 'en', child: Text('Só EN')),
              ],
              onChanged: (v) {
                if (v != null) notifier.setPreferredLanguage(v);
              },
            ),
          ),
          const SizedBox(height: 6),
          _buildCustomSourcesSection(),
        ],
      ),
    );
  }

  Widget _buildCustomSourcesSection() {
    final customSources = ref.watch(customMangaSourcesProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Fontes personalizadas (WordPress / Madara)',
                style: TextStyle(
                  color: SwNeutralColors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: () => showAddCustomMangaSourceDialog(context, ref),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Adicionar'),
            ),
          ],
        ),
        if (customSources.isEmpty)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text(
              'Nenhuma fonte adicionada. Você pode cadastrar URLs compatíveis com WordPress/Madara salvas apenas no seu aparelho e backup privado.',
              style: TextStyle(color: SwNeutralColors.gray400, fontSize: 12),
            ),
          )
        else
          for (final src in customSources)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Icon(
                src.isPrivate
                    ? Icons.lock_outline_rounded
                    : Icons.public_rounded,
                size: 18,
                color: SwNeutralColors.gray400,
              ),
              title: Text(src.name),
              subtitle: Text(
                '${src.normalizedBaseUrl} • ${src.isPtBr ? 'PT-BR' : 'EN/Outro'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: SwNeutralColors.gray400,
                  fontSize: 11,
                ),
              ),
              trailing: IconButton(
                tooltip: 'Remover fonte',
                icon: const Icon(
                  Icons.delete_outline,
                  size: 18,
                  color: SwSupportColors.error,
                ),
                onPressed: () => ref
                    .read(customMangaSourcesProvider.notifier)
                    .removeSource(src.id),
              ),
            ),
      ],
    );
  }
}
