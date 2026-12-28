import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';
import 'package:safe_watch/core/api/api_config.dart';
import 'package:safe_watch/core/config/env_config.dart';
import 'package:safe_watch/core/routes/app_route.dart';
import 'package:safe_watch/core/services/secure_storage_service.dart';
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
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ============================================================================
// Safe Watch — Configurações (API Key TMDB segura, Sync em lote, Backup arquivo)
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
    final secureStorage = ref.read(secureStorageServiceProvider);
    final prefs = await SharedPreferences.getInstance();
    // Garante que nenhuma cópia antiga em texto puro fique no SharedPreferences.
    await prefs.remove(kPrefsTmdbApiKey);

    if (trimmed.isEmpty) {
      await secureStorage.delete(kPrefsTmdbApiKey);
      ApiConfig.runtimeTmdbApiKey = null;
    } else {
      await secureStorage.write(kPrefsTmdbApiKey, trimmed);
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
                : 'Chave TMDB salva com criptografia!',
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

  Future<void> _reloadAll() async {
    await ref.read(customListsControllerProvider.notifier).reload();
    await ref.read(userProfileControllerProvider.notifier).reload();
    await ref.read(readingLibraryControllerProvider.notifier).reload();
    await ref.read(customMangaSourcesProvider.notifier).reload();
    await ref.read(readingSettingsProvider.notifier).reload();
  }

  Future<void> _exportBackup() async {
    try {
      final json = await ref
          .read(watchedListControllerProvider.notifier)
          .exportBackupJson();
      final now = DateTime.now();
      final stamp =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_'
          '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
      final tempDir = await getTemporaryDirectory();
      final file = File('${tempDir.path}/safewatch_backup_$stamp.json');
      await file.writeAsString(json, encoding: utf8, flush: true);

      if (!mounted) return;
      final box = context.findRenderObject() as RenderBox?;
      final Rect shareOrigin = (box != null && box.hasSize)
          ? box.localToGlobal(Offset.zero) & box.size
          : Rect.fromCenter(
              center: MediaQuery.sizeOf(context).center(Offset.zero),
              width: 1,
              height: 1,
            );

      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'application/json')],
          subject: 'Backup Safe Watch',
          sharePositionOrigin: shareOrigin,
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao exportar backup: $e')),
        );
      }
    }
  }

  Future<void> _importBackup() async {
    final sourceChoice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Importar backup JSON'),
        content: const Text(
          'Escolha um arquivo .json salvo anteriormente (recomendado) '
          'ou cole o conteúdo manualmente.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('CANCELAR'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'paste'),
            child: const Text('COLAR JSON'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, 'file'),
            child: const Text('ESCOLHER ARQUIVO'),
          ),
        ],
      ),
    );
    if (sourceChoice == null) return;

    String? raw;
    if (sourceChoice == 'file') {
      try {
        final picked = await FilePicker.pickFile(
          type: FileType.custom,
          allowedExtensions: const ['json'],
        );
        if (picked == null) return;
        final bytes = await picked.readAsBytes();
        raw = utf8.decode(bytes);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Erro ao ler arquivo: $e')),
          );
        }
        return;
      }
    } else {
      if (!mounted) return;
      final ctrl = TextEditingController();
      raw = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Colar backup JSON'),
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
              child: const Text('CONTINUAR'),
            ),
          ],
        ),
      );
      ctrl.dispose();
    }

    if (raw == null || raw.trim().isEmpty || !mounted) return;

    final mode = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Como importar?'),
        content: const Text(
          'Mesclar preserva o que já está neste aparelho e adiciona o que falta. '
          'Substituir troca toda a biblioteca local pelo conteúdo do backup.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('CANCELAR'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'replace'),
            child: const Text('SUBSTITUIR'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, 'merge'),
            child: const Text('MESCLAR (RECOMENDADO)'),
          ),
        ],
      ),
    );
    if (mode == null) return;

    try {
      final notifier = ref.read(watchedListControllerProvider.notifier);
      if (mode == 'merge') {
        await notifier.importMergedBackupJson(raw);
      } else {
        await notifier.importBackupJson(raw);
      }
      await _reloadAll();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              mode == 'merge'
                  ? 'Backup mesclado com sucesso!'
                  : 'Backup importado com sucesso!',
            ),
          ),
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
          'O auto-sync será pausado para proteger seu backup no Google Drive.',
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
      await ref
          .read(googleDriveSyncControllerProvider.notifier)
          .onLocalDataCleared();
      await _reloadAll();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Dados locais limpos! Auto-sync pausado para proteger seu backup na nuvem.',
            ),
          ),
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
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'replace'),
              child: const Text('SUBSTITUIR'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, 'merge'),
              child: const Text('MESCLAR'),
            ),
          ],
        ),
      );
      if (choice == 'merge') {
        final ok = await notifier.restoreFromDrive(mergeWithLocal: true);
        if (ok) await notifier.uploadNow();
        if (mounted && ok) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Dados mesclados com o Google Drive!')),
          );
        }
      } else if (choice == 'replace') {
        final ok = await notifier.restoreFromDrive(mergeWithLocal: false);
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

  Future<void> _handleRestoreFromDrive() async {
    final notifier = ref.read(googleDriveSyncControllerProvider.notifier);
    final watchedCount =
        (ref.read(watchedListControllerProvider).valueOrNull ?? const []).length;
    final readingCount =
        (ref.read(readingLibraryControllerProvider).valueOrNull ?? const [])
            .length;
    final hasLocal = watchedCount > 0 || readingCount > 0;

    bool mergeWithLocal = false;
    if (hasLocal) {
      final choice = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Restaurar do Google Drive'),
          content: const Text(
            'Você já tem itens salvos neste aparelho. '
            'Deseja mesclar com o backup da nuvem ou substituir os dados locais?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('CANCELAR'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'replace'),
              child: const Text('SUBSTITUIR LOCAIS'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, 'merge'),
              child: const Text('MESCLAR (RECOMENDADO)'),
            ),
          ],
        ),
      );
      if (choice == null) return;
      mergeWithLocal = choice == 'merge';
    }

    final ok = await notifier.restoreFromDrive(mergeWithLocal: mergeWithLocal);
    if (mounted && ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            mergeWithLocal
                ? 'Backup mesclado com o Google Drive!'
                : 'Backup restaurado do Google Drive!',
          ),
        ),
      );
    }
  }

  Future<void> _handleSignOut() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sair da conta?'),
        content: const Text(
          'Antes de limpar os dados locais deste aparelho, tentaremos enviar '
          'suas alterações pendentes para o Google Drive.',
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
    if (ok != true) return;
    final notifier = ref.read(googleDriveSyncControllerProvider.notifier);
    final signedOut = await notifier.signOutAndClearLocal();
    if (!mounted) return;
    if (signedOut) {
      context.go(SwRoutes.login);
      return;
    }
    final force = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Falha ao sincronizar'),
        content: const Text(
          'Não foi possível enviar suas alterações ao Google Drive. '
          'Se sair agora, alterações não sincronizadas serão perdidas.',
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
            child: const Text('SAIR SEM SINCRONIZAR'),
          ),
        ],
      ),
    );
    if (force == true) {
      await notifier.signOutAndClearLocal(forceOffline: true);
      if (mounted) context.go(SwRoutes.login);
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
                color: drive.autoSyncPaused
                    ? SwBrandColors.upToDateAmber.withValues(alpha: 0.7)
                    : drive.isSignedIn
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
                      drive.autoSyncPaused
                          ? Icons.pause_circle_outline
                          : Icons.cloud_done_outlined,
                      color: drive.autoSyncPaused
                          ? SwBrandColors.upToDateAmber
                          : drive.isSignedIn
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
                  if (drive.autoSyncPaused) ...[
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: SwBrandColors.upToDateAmber.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: SwBrandColors.upToDateAmber.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Auto-sync pausado após limpar os dados locais. '
                            'Seu backup na nuvem está protegido contra sobrescrita.',
                            style: TextStyle(
                              color: SwNeutralColors.white,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              ElevatedButton(
                                onPressed: drive.isSyncing
                                    ? null
                                    : () => ref
                                        .read(googleDriveSyncControllerProvider
                                            .notifier)
                                        .restoreFromDrive(),
                                child: const Text('RESTAURAR DA NUVEM'),
                              ),
                              OutlinedButton(
                                onPressed: drive.isSyncing
                                    ? null
                                    : () => ref
                                        .read(googleDriveSyncControllerProvider
                                            .notifier)
                                        .uploadNow(allowEmptyOverwrite: true),
                                child: const Text('RETOMAR E ENVIAR'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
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
                    drive.autoSyncPaused
                        ? 'Sincronização automática pausada manualmente.'
                        : drive.lastSyncedAt != null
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
                        onPressed:
                            drive.isSyncing ? null : _handleRestoreFromDrive,
                        icon: const Icon(Icons.cloud_download_outlined, size: 18),
                        label: const Text('RESTAURAR'),
                      ),
                      TextButton(
                        onPressed: drive.isSyncing ? null : _handleSignOut,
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
            'Salva no armazenamento criptografado do aparelho (Keystore/Keychain).',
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
                  _obscure
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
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
                  ? 'Configurado via variáveis de ambiente (PKCE)'
                  : 'Não configurado (modo local ativo)',
              style: const TextStyle(color: SwNeutralColors.gray400),
            ),
          ),
          const Divider(height: 1),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.upload_file_outlined),
            title: const Text('Exportar backup (.json)'),
            subtitle: const Text(
              'Gera e compartilha arquivo JSON sem expor na área de transferência',
              style: TextStyle(color: SwNeutralColors.gray400),
            ),
            onTap: _exportBackup,
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.file_open_outlined),
            title: const Text('Importar backup (.json)'),
            subtitle: const Text(
              'Mescla ou restaura a partir de um arquivo JSON',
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
              'Remove séries, filmes, listas e perfil deste aparelho (pausa auto-sync)',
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
            title: const Text('Traduzir sinopses automaticamente (PT-BR)'),
            subtitle: const Text(
              'Envia sinopses em inglês de obras não privadas para o serviço externo MyMemory',
              style: TextStyle(color: SwNeutralColors.gray400, fontSize: 12),
            ),
            value: readingSettings.autoTranslateSynopsis,
            onChanged: notifier.setAutoTranslateSynopsis,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Área privada em Leitura'),
            subtitle: const Text(
              'Permite acessar obras de classificação madura protegidas por PIN/biometria',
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
              'Nenhuma fonte adicionada. Apenas URLs HTTPS públicas são permitidas e salvas somente no seu aparelho e backup privado.',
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
