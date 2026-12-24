import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:safe_watch/core/routes/app_route.dart';
import 'package:safe_watch/core/theme/theme.dart';
import 'package:safe_watch/features/profile/controllers/google_drive_sync_controller.dart';

// ============================================================================
// Safe Watch — Tela de Login (estilo TV Time, Google Drive por usuário)
// ============================================================================

class LoginTemplate extends ConsumerWidget {
  const LoginTemplate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final drive = ref.watch(googleDriveSyncControllerProvider);

    return Scaffold(
      backgroundColor: SwSurfaceColors.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: SwSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(flex: 2),
              Center(
                child: Container(
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(
                    color: SwBrandColors.primary.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: SwBrandColors.primary,
                      width: 2.5,
                    ),
                  ),
                  child: const Icon(
                    Icons.live_tv_rounded,
                    size: 50,
                    color: SwBrandColors.primary,
                  ),
                ),
              ),
              const SizedBox(height: SwSpacing.lg),
              const Text(
                'Safe Watch',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: SwNeutralColors.white,
                  fontSize: 34,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: SwSpacing.xs),
              const Text(
                'Acompanhe suas séries e filmes favoritos.\n'
                'Seus dados ficam salvos com segurança no seu Google Drive.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: SwNeutralColors.gray400,
                  fontSize: 15,
                  height: 1.4,
                ),
              ),
              const Spacer(flex: 2),

              if (drive.errorMessage != null) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: SwSpacing.md),
                  padding: const EdgeInsets.all(SwSpacing.sm),
                  decoration: BoxDecoration(
                    color: SwSupportColors.error.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: SwSupportColors.error.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Text(
                    drive.errorMessage!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: SwNeutralColors.white,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],

              SizedBox(
                height: 52,
                child: ElevatedButton.icon(
                  onPressed: drive.isSyncing
                      ? null
                      : () async {
                          final ok = await ref
                              .read(googleDriveSyncControllerProvider.notifier)
                              .signInFromLoginScreen();
                          if (ok && context.mounted) {
                            context.go(SwRoutes.series);
                          }
                        },
                  icon: drive.isSyncing
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: SwNeutralColors.black,
                          ),
                        )
                      : const Icon(Icons.login_rounded, size: 22),
                  label: Text(
                    drive.isSyncing ? 'CONECTANDO...' : 'ENTRAR COM GOOGLE',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: SwSpacing.sm),
              SizedBox(
                height: 48,
                child: OutlinedButton(
                  onPressed: drive.isSyncing
                      ? null
                      : () async {
                          await ref
                              .read(googleDriveSyncControllerProvider.notifier)
                              .continueAsGuest();
                          if (context.mounted) {
                            context.go(SwRoutes.series);
                          }
                        },
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: SwSurfaceColors.cardBorder),
                  ),
                  child: const Text(
                    'CONTINUAR SEM CONTA',
                    style: TextStyle(
                      color: SwNeutralColors.gray200,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: SwSpacing.md),
              const Text(
                'Cada usuário tem seu próprio backup privado no Google Drive.\n'
                'Sem conta, os dados ficam salvos apenas neste aparelho.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: SwNeutralColors.gray600,
                  fontSize: 11,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: SwSpacing.lg),
            ],
          ),
        ),
      ),
    );
  }
}
