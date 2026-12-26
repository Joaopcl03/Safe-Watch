<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/images/app_icon_dark.png" />
    <source media="(prefers-color-scheme: light)" srcset="assets/images/app_icon.png" />
    <img alt="Safe Watch Icon" src="assets/images/app_icon.png" width="110" />
  </picture>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/images/safe_watch_wordmark_dark.png" />
    <source media="(prefers-color-scheme: light)" srcset="assets/images/safe_watch_wordmark.png" />
    <img alt="Safe Watch" src="assets/images/safe_watch_wordmark.png" height="44" />
  </picture>
</p>

<p align="center">
  Tracker pessoal de séries e filmes construído com <strong>Flutter</strong>, inspirado no antigo <strong>TV Time</strong>, com sincronização privada por usuário no <strong>Google Drive</strong> e integração em tempo real com o <strong>TMDB</strong>.
</p>

<p align="center">
  <a href="https://github.com/Joaopcl03/Safe-Watch/actions/workflows/ci.yml">
    <img alt="Flutter CI" src="https://github.com/Joaopcl03/Safe-Watch/actions/workflows/ci.yml/badge.svg" />
  </a>
  <img alt="Flutter" src="https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter&logoColor=white" />
  <img alt="Dart" src="https://img.shields.io/badge/Dart-3.x-0175C2?logo=dart&logoColor=white" />
  <img alt="Riverpod" src="https://img.shields.io/badge/State-Riverpod-00C2E0" />
  <img alt="Tests" src="https://img.shields.io/badge/Tests-30%20passing-22C55E" />
  <a href="LICENSE">
    <img alt="License: MIT" src="https://img.shields.io/badge/License-MIT-F59E0B" />
  </a>
</p>

---

## Contexto e Problema

Após mudanças e limitações no antigo **TV Time**, surgiu a necessidade de um aplicativo rápido, limpo, sem custos recorrentes de servidor e em que **cada usuário fosse dono dos próprios dados**.

O **Safe Watch** resolve esse cenário combinando uma interface inspirada no TV Time com:
- **Catálogo em tempo real via TMDB** (pôsteres, banners, temporadas, episódios, datas de estreia, trailers, elenco e provedores de streaming no Brasil);
- **Armazenamento pessoal gratuito** na pasta oculta `appDataFolder` do Google Drive de cada usuário (com modo visitante offline-first como alternativa);
- **Regras reais de tracking**, evitando episódios fantasmas, marcações acidentais de lançamentos futuros e perda de contagens de rewatch.

---

## Arquitetura e Decisões de Engenharia

O projeto segue uma arquitetura **feature-first em camadas** (*UI / Templates → Controllers Riverpod → Repositories → Fontes de Dados*), mantendo baixo acoplamento e alta testabilidade:

```mermaid
flowchart LR
  UI["Templates / Widgets"] --> CTRL["Controllers (Riverpod)"]
  CTRL --> REPO["Repositories"]
  REPO --> TMDB["TMDB API v3/v4 (Dio)"]
  REPO --> LOCAL["SharedPreferences (JSON Local)"]
  CTRL --> SYNC["GoogleDriveSyncController"]
  SYNC --> DRIVE["Google Drive appDataFolder"]
```

Principais decisões técnicas:
- **Persistência privada sem backend pago:** cada conta Google sincroniza automaticamente (`debounce` de 3s) um backup JSON (`safewatch_backup.json`) dentro do próprio `appDataFolder`, com resolução de conflito por timestamp **UTC** e limpeza local ao sair da conta (*logout*).
- **Motor real de episódios e lançamentos:** cruza temporadas, `airDate`, `last_episode_to_air`, `next_episode_to_air` e `status` do TMDB para avançar corretamente entre temporadas (ex.: `T01E12 → T02E01`), exibir contagem regressiva para lançamentos futuros e evitar marcações inválidas.
- **Separação automática de temporadas (`episode_groups` + fallback por hiato):** séries listadas pelo TMDB em uma única temporada contínua (ex.: animes *split-cour*) são divididas automaticamente em *Temporada 1, 2, 3…* usando `episode_groups` (`Seasons`) ou hiatos ≥ 90 dias, preservando as chaves canônicas do histórico e do Google Drive.
- **Cliente HTTP resiliente:** `Dio` com interceptor dinâmico para Bearer Token do TMDB (injetado via `--dart-define-from-file` ou configurado em *runtime* dentro do app) — nenhuma credencial ou dado pessoal é versionado no repositório.
- **Qualidade contínua:** **30 testes unitários e de widget** executados automaticamente via **GitHub Actions** (`flutter analyze` + `flutter test`).

---

## Funcionalidades

### Séries e Filmes
- Abas **MINHA LISTA** e **EM BREVE**, com alternância entre **Grade** (3 colunas) e **Lista** (check rápido em 1 toque).
- Seções organizadas automaticamente: *Assistir a seguir*, *Sem assistir há algum tempo*, *Não iniciados*, *Assistir depois*, *Em dia* e *Concluídas*.
- **Barras de progresso coloridas por estado:**
  - **Ciano (`#00C2E0`)** — assistindo (em andamento)
  - **Âmbar (`#F59E0B`)** — assistida, mas continua (*Em dia / Continua...*)
  - **Verde (`#22C55E`)** — assistida e finalizada (*Concluída / Cancelada*)
- **Contagem regressiva em filmes futuros:** exibe quanto tempo falta para lançar (`1 DIA`, `14 DIAS`, `2 MESES`, `1 ANO`, `EM BREVE`) na grade, lista, biblioteca, listas personalizadas e nos detalhes (`ESTREIA EM ...`).
- **Filmes → Em breve:** sugestões puras de lançamentos futuros (filtrando já lançados e já adicionados), ordenadas do mais próximo ao mais distante, com botão rápido **`+`**.

### Episódios e Detalhes
- Banner contextual ao concluir todos os episódios disponíveis: **`Continua...`** (com data prevista quando disponível) ou **`Tudo assistido`**.
- **Separação automática de temporadas** para séries que vêm agrupadas em temporada única no TMDB (via `episode_groups` ou hiato ≥ 90 dias), mantendo o progresso salvo 100% compatível.
- Episódios e temporadas ainda não lançados mostram **contagem regressiva** no lugar do botão de confirmar e são ignorados em *"Marcar tudo como assistido"* / *"Marcar todos acima?"*.
- Diálogo **"Marcar todos acima?"** preservando contagens de rewatch já registradas (`×2`, `×3`…).
- Barra fixa inferior inteligente: **`ADICIONAR À LISTA PARA ASSISTIR`** ↔ **`REMOVER DA LISTA`** (quando está apenas na fila *Assistir a seguir*).
- Seção **"As pessoas também assistiram"** oculta títulos já assistidos/adicionados e traz um botão compacto **`+`** no canto superior direito.
- Opção de **favorito** liberada para filmes apenas após marcá-los como assistidos.

### Explorar, Perfil e Sincronização
- Tendências, prateleiras *Descobrir* e busca com *debounce* via TMDB; tocar novamente no **`✓`** no *Explorar* remove o item (com `DESFAZER` ou confirmação se houver progresso).
- **Perfil, Estatísticas e Listas personalizadas** com colagem de pôsteres, tempo assistido, rankings e filtros de biblioteca (em *Filmes favoritos*, exibe apenas ordenação).
- **Google Sign-In + `drive.appdata`** com auto-sync, modo visitante local e exportação/importação manual de backup JSON.
- Navegação Android ajustada via `PopScope`: o botão *Voltar* em *Filmes*, *Explorar* ou *Perfil* retorna para *Séries* (quando não está em uma sub-tela).

---

## Paleta de Cores

| Uso | Cor | Hex |
|---|---|---|
| Fundo principal (Midnight-Navy) | Azul-marinho profundo | `#070D14` |
| Superfícies e cards | Navy escuro | `#111E2D` / `#152536` |
| Destaque / Assistindo | Ciano elétrico | `#00C2E0` |
| Em dia / Continua... / Em breve | Âmbar | `#F59E0B` |
| Concluída / Assistida | Verde | `#22C55E` |

---

## Tecnologias

- **Flutter** & **Dart 3** (`sdk: ^3.8.0`)
- **Riverpod** (`flutter_riverpod`) — gerenciamento de estado
- **GoRouter** (`go_router`) — roteamento declarativo
- **Dio** (`dio`) — cliente HTTP e interceptors
- **SharedPreferences** (`shared_preferences`) — persistência local
- **Google Sign-In** (`google_sign_in`) + **Google Drive API** (`drive.appdata`)
- **URL Launcher** (`url_launcher`) — trailers e links externos
- **GitHub Actions** — CI (`flutter analyze` + `flutter test`)

---

## Estrutura do Projeto

```text
.github/
  workflows/ci.yml         # Pipeline CI (analyze + test)
assets/
  images/                  # Ícone e wordmark oficiais (variantes claro/escuro)
lib/
  core/                    # API clients (TMDB/Trakt/TVDB/Watchmode), rotas, tema, sync Drive
  features/
    auth/                  # Login (Google / visitante)
    profile/               # Perfil, edição, estatísticas, listas, biblioteca e configurações
    search/                # Explorar, busca e tela de detalhes de séries/filmes
    watched_list/          # Séries/filmes, progresso e motor de resolução de episódios
  shared/
    widgets/               # Bottom nav, pôsteres, check, countdown e componentes de marca
test/                      # 30 testes unitários e de widget
tool/
  import_tvtime_gdpr.dart  # Utilitário opcional para importar backup GDPR do TV Time
```

---

## Como Executar Localmente

### 1. Instalar dependências

```bash
flutter pub get
```

### 2. Configurar a chave da API do TMDB

Copie o arquivo de exemplo `.env.local.json.example` para `.env.local.json` (ignorado pelo Git) e informe seu token v4 do TMDB:

```json
{
  "TMDB_API_KEY": "SEU_TOKEN_V4_BEARER_DO_TMDB"
}
```

> Também é possível configurar ou atualizar o token dentro do app em **Perfil → `•••` → Configurações → Chave API do TMDB**.

### 3. Executar ou gerar APK

No Windows, utilize `--dart-define-from-file` para garantir a injeção correta da variável no build:

```bash
flutter run --dart-define-from-file=.env.local.json
```

```bash
flutter build apk --debug --dart-define-from-file=.env.local.json
```

### 4. Sincronização com Google Drive (opcional)

Para habilitar o backup privado (`appDataFolder`) no seu próprio projeto do Google Cloud (sem custos):
1. Ative a **Google Drive API**.
2. Em **Google Auth Platform**, adicione o escopo `https://www.googleapis.com/auth/drive.appdata` e cadastre os e-mails em *Usuários de teste* (enquanto o app estiver em modo *Teste*).
3. Crie um cliente OAuth **Android** com pacote `com.safewatch.safe_watch` e o **SHA-1** da sua keystore.

---

## Testes e Análise Estática

```bash
flutter analyze
flutter test
```

A suíte conta com **30 testes** unitários e de widget cobrindo persistência, cálculo de estatísticas, marcação em lote, resolução de episódios e lançamentos, separação automática de temporadas (`episode_groups` e hiato), filmes futuros ordenados, cores de progresso, filtros de favoritos, recomendações, barra fixa adicionar/remover e navegação.

---

## Importação Opcional do TV Time (GDPR)

```bash
dart run tool/import_tvtime_gdpr.dart <pasta_gdpr_extraida> [arquivo_saida.json]
```

*(Lê `TMDB_API_KEY` de `.env.local.json` para enriquecer pôsteres, temporadas e metadados.)*

---

## Licença

Distribuído sob a licença **MIT**. Veja o arquivo [LICENSE](LICENSE) para mais detalhes.
