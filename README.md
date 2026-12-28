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
  Tracker pessoal de <strong>séries, filmes, mangás e manhwas</strong> construído com <strong>Flutter</strong>, inspirado no antigo <strong>TV Time</strong>, com sincronização privada por usuário no <strong>Google Drive</strong> (com merge seguro sem perda de dados), integração em tempo real com o <strong>TMDB</strong>, leitor nativo multi-fonte e proteção por <strong>PIN/biometria</strong>.
</p>

<p align="center">
  <a href="https://github.com/Joaopcl03/Safe-Watch/actions/workflows/ci.yml">
    <img alt="Flutter CI" src="https://github.com/Joaopcl03/Safe-Watch/actions/workflows/ci.yml/badge.svg" />
  </a>
  <img alt="Flutter" src="https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter&logoColor=white" />
  <img alt="Dart" src="https://img.shields.io/badge/Dart-3.x-0175C2?logo=dart&logoColor=white" />
  <img alt="Riverpod" src="https://img.shields.io/badge/State-Riverpod-00C2E0" />
  <img alt="Tests" src="https://img.shields.io/badge/Tests-75%20passing-22C55E" />
  <a href="LICENSE">
    <img alt="License: MIT" src="https://img.shields.io/badge/License-MIT-F59E0B" />
  </a>
</p>

---

## Contexto e Problema

Após mudanças e limitações no antigo **TV Time**, surgiu a necessidade de um aplicativo rápido, limpo, sem custos recorrentes de servidor e em que **cada usuário fosse dono dos próprios dados**.

O **Safe Watch** resolve esse cenário combinando uma interface inspirada no TV Time com:
- **Catálogo em tempo real via TMDB** (pôsteres, banners, temporadas, episódios, datas de estreia, trailers, elenco e provedores de streaming no Brasil);
- **Aba de Leitura multi-fonte** para acompanhar e ler mangás, manhwas e manhuas em um leitor nativo Webtoon/Paginado;
- **Armazenamento pessoal gratuito** na pasta oculta `appDataFolder` do Google Drive de cada usuário (com modo visitante offline-first como alternativa);
- **Segurança e integridade de dados**, evitando episódios fantasmas, perda de contagens de rewatch e sobrescrita acidental durante a sincronização.

---

## Arquitetura e Decisões de Engenharia

O projeto segue uma arquitetura **feature-first em camadas** (*UI / Templates → Controllers Riverpod → Repositories / Services → Fontes de Dados*), mantendo baixo acoplamento e alta testabilidade:

```mermaid
flowchart LR
  UI["Templates / Widgets"] --> CTRL["Controllers (Riverpod)"]
  CTRL --> REPO["Repositories"]
  REPO --> TMDB["TMDB API v3/v4 (Dio)"]
  REPO --> MANGA["MangaDex / Fontes de Leitura"]
  REPO --> LOCAL["SharedPreferences (JSON Local)"]
  CTRL --> SEC["SecureStorage / PIN & Biometria"]
  CTRL --> MERGE["BackupMerger"]
  MERGE --> DRIVE["Google Drive appDataFolder"]
```

Principais decisões técnicas:
- **Persistência privada sem backend pago:** cada conta Google sincroniza automaticamente (`debounce` de 3s) um backup JSON (`safewatch_backup.json`) dentro do próprio `appDataFolder`, com resolução de conflito via `BackupMerger` e limpeza local ao sair da conta (*logout*).
- **Leitura multi-fonte e leitor nativo:** abstração `MangaSourceInterface` integrando `MangaDex API`, `MangaLivre`, `WeebCentral` e conector genérico extensível **WordPress / Madara** configurável pelo usuário, com deduplicação entre fontes, fallback automático em lacunas DMCA, tradução de sinopse com cache local e leitor nativo Webtoon/Paginado resiliente (altura fixa de placeholder e tratamento de páginas indisponíveis sem pulo de rolagem).
- **Segurança e integridade de dados:** `flutter_secure_storage` (Keychain no iOS / `EncryptedSharedPreferences` no Android), bloqueio opcional por **PIN/biometria** (`local_auth`) na Área Privada, validação defensiva de URLs (`url_security.dart`) e `BackupMerger` que mescla dados locais e da nuvem sem perda de progresso (preservando maior contagem de rewatch, capítulos lidos, listas e configurações).
- **Motor real de episódios e lançamentos:** cruza temporadas, `airDate`, `last_episode_to_air`, `next_episode_to_air` e `status` do TMDB para avançar corretamente entre temporadas (ex.: `T01E12 → T02E01`), dividir temporadas agrupadas via `episode_groups` ou hiatos ≥ 90 dias, exibir contagem regressiva para lançamentos futuros e evitar marcações inválidas.
- **Cliente HTTP resiliente:** `Dio` com interceptor dinâmico para Bearer Token do TMDB (injetado via `--dart-define-from-file` ou configurado em *runtime* dentro do app) — nenhuma credencial ou dado pessoal é versionado no repositório.
- **CI/CD multiplataforma:** **75 testes unitários e de widget** executados automaticamente via **GitHub Actions** (`ci.yml`) + workflow automatizado `build-ios-ipa.yml` em `macos-latest` para geração de `.ipa` sem assinatura (SideStore/AltStore/Sideloadly).

---

## Funcionalidades

### Séries e Filmes
- Abas **MINHA LISTA** e **EM BREVE**, com alternância entre **Grade** (3 colunas) e **Lista** (check rápido em 1 toque).
- Seções organizadas automaticamente (*Assistir a seguir*, *Sem assistir há algum tempo*, *Não iniciados*, *Assistir depois*, *Em dia* e *Concluídas*) com **botão flutuante `Seções`** para pular direto para cada bloco em *Séries*.
- **Barras de progresso coloridas por estado:**
  - **Ciano (`#00C2E0`)** — assistindo (em andamento)
  - **Âmbar (`#F59E0B`)** — assistida, mas continua (*Em dia / Continua...*)
  - **Verde (`#22C55E`)** — assistida e finalizada (*Concluída / Cancelada*)
- **Contagem regressiva em filmes futuros:** exibe quanto tempo falta para lançar (`1 DIA`, `14 DIAS`, `2 MESES`, `1 ANO`, `EM BREVE`) na grade, lista, biblioteca, listas personalizadas e nos detalhes (`ESTREIA EM ...`).
- **Filmes → Em breve:** sugestões puras de lançamentos futuros (filtrando já lançados e já adicionados), ordenadas do mais próximo ao mais distante, com botão rápido **`+`**.

### Leitura (Mangás & Manhwas)
- **Biblioteca separada por idioma:** obras agrupadas em *Em Português (PT-BR)* e *Outros idiomas*, com deduplicação inteligente por título/aliases entre fontes.
- **Descobrir multi-fonte:** oculta automaticamente obras já adicionadas na biblioteca, oferecendo busca e catálogos em `MangaDex`, `MangaLivre (PT-BR)` e `WeebCentral (EN)`.
- **Leitor nativo Webtoon e Paginado (RTL/LTR):** modo economia de dados (`dataSaver`), barra de progresso por capítulo e proteção contra loops de erro ou saltos de rolagem quando imagens estão indisponíveis na fonte externa.
- **Área Privada discreta:** acesso pelo ícone de cadeado no topo, com suporte opcional a **PIN/biometria** e cadastro de fontes personalizadas compatíveis com **WordPress / Madara** salvas apenas localmente e no backup privado do Google Drive.

### Episódios e Detalhes
- Banner contextual ao concluir todos os episódios disponíveis: **`Continua...`** (com data prevista quando disponível) ou **`Tudo assistido`**.
- **Separação automática de temporadas** para séries que vêm agrupadas em temporada única no TMDB (via `episode_groups` ou hiato ≥ 90 dias), mantendo o progresso salvo 100% compatível.
- Episódios e temporadas ainda não lançados mostram **contagem regressiva** no lugar do botão de confirmar e são ignorados em *"Marcar tudo como assistido"* / *"Marcar todos acima?"*.
- Diálogo **"Marcar todos acima?"** preservando contagens de rewatch já registradas (`×2`, `×3`…).
- Barra fixa inferior inteligente: **`ADICIONAR À LISTA PARA ASSISTIR`** ↔ **`REMOVER DA LISTA`** (quando está apenas na fila *Assistir a seguir*).
- Seção **"As pessoas também assistiram"** oculta títulos já assistidos/adicionados e traz um botão compacto **`+`** no canto superior direito.
- Opção de **favorito** liberada para filmes apenas após marcá-los como assistidos.

### Explorar, Perfil e Sincronização
- **Explorar** oculta banners já adicionados nas abas *Feed*, *Descobrir*, *Séries* e *Filmes* (mantendo a busca livre); tocar novamente no **`✓`** remove o item (com `DESFAZER` ou confirmação se houver progresso).
- **Perfil, Estatísticas e Listas personalizadas** com 3 abas em Estatísticas (**Séries**, **Filmes** e **Leitura**), excluindo obras interrompidas/arquivadas da contagem restante, além de **filtros multi-seleção** em *Perfil → Séries → Filtros*.
- **Google Sign-In + `drive.appdata`** com `BackupMerger`, modo visitante local e exportação/importação manual de arquivo JSON (`share_plus` / `file_picker`).
- Navegação Android ajustada via `PopScope`: o botão *Voltar* em *Filmes*, *Leitura*, *Explorar* ou *Perfil* retorna para *Séries* (quando não está em uma sub-tela).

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
- **SharedPreferences** (`shared_preferences`) & **Flutter Secure Storage** (`flutter_secure_storage`) — persistência local e segura
- **Local Auth** (`local_auth`) & **Crypto** (`crypto`) — bloqueio opcional por biometria/PIN
- **Google Sign-In** (`google_sign_in`) + **Google Drive API** (`drive.appdata`) — sincronização privada por usuário
- **Path Provider / Share Plus / File Picker** — exportação e importação local de backups JSON
- **URL Launcher** (`url_launcher`) — trailers e links externos
- **GitHub Actions** — CI (`flutter analyze` + `flutter test`) e build iOS `.ipa` sem assinatura

---

## Estrutura do Projeto

```text
.github/
  workflows/
    ci.yml                     # Pipeline CI (analyze + test)
    build-ios-ipa.yml          # Build macOS para gerar IPA unsigned (sideload)
android/
  key.properties.example       # Modelo para configurar keystore de release
assets/
  images/                      # Ícone e wordmark oficiais (variantes claro/escuro)
lib/
  core/
    api/                       # API clients (TMDB/Trakt/TVDB/Watchmode) e interceptors
    config/                    # Variáveis de ambiente (--dart-define)
    routes/                    # Rotas GoRouter
    services/                  # Google Drive sync, BackupMerger e SecureStorageService
    theme/                     # Paleta e tema Midnight-Navy
    utils/                     # Validação defensiva de URLs (url_security.dart)
  features/
    auth/                      # Login (Google / visitante)
    profile/                   # Perfil, edição, estatísticas, listas, biblioteca e configurações
    reading/                   # Leitura multi-fonte, leitor Webtoon/Paginado e Área Privada
    search/                    # Explorar, busca e tela de detalhes de séries/filmes
    watched_list/              # Séries/filmes, progresso e motor de resolução de episódios
  shared/
    widgets/                   # Bottom nav, pôsteres, check, countdown e componentes de marca
test/
  episodes_and_sheet_test.dart       # Motor de episódios, temporadas e UX de séries/filmes
  reading_feature_test.dart          # Fontes de leitura, Madara, Área Privada e leitor
  security_and_data_safety_test.dart # BackupMerger, PIN/biometria, SecureStorage e URLs
  stats_calculator_test.dart         # Estatísticas dinâmicas (séries, filmes e leitura)
  widget_test.dart                   # Smoke test do app
tool/
  import_tvtime_gdpr.dart      # Utilitário opcional para importar backup GDPR do TV Time
```

---

## Como Executar Localmente

### 1. Instalar dependências

```bash
flutter pub get
```

### 2. Configurar as chaves de ambiente

Copie `.env.local.json.example` para `.env.local.json` (ignorado pelo Git) e informe seu token v4 do TMDB (e, opcionalmente, o Client ID OAuth do iOS):

```json
{
  "TMDB_API_KEY": "SEU_TOKEN_V4_BEARER_DO_TMDB",
  "IOS_GOOGLE_CLIENT_ID": "OPCIONAL_CLIENT_ID_IOS.apps.googleusercontent.com"
}
```

> Também é possível configurar ou atualizar o token do TMDB dentro do app em **Perfil → `•••` → Configurações → Chave API do TMDB**.

### 3. Executar ou gerar APK Android

No Windows, utilize `--dart-define-from-file` para garantir a injeção correta das variáveis no build:

```bash
flutter run --dart-define-from-file=.env.local.json
```

```bash
flutter build apk --release --dart-define-from-file=.env.local.json
```

> Para assinar builds de release no Android, copie `android/key.properties.example` para `android/key.properties` (ignorado pelo Git) e preencha os dados da sua keystore.

### 4. Sincronização com Google Drive (opcional)

Para habilitar o backup privado (`appDataFolder`) no seu próprio projeto do Google Cloud (sem custos):
1. Ative a **Google Drive API**.
2. Em **Google Auth Platform**, adicione o escopo `https://www.googleapis.com/auth/drive.appdata` e cadastre os e-mails em *Usuários de teste* (enquanto o app estiver em modo *Teste*).
3. Para **Android**, crie um cliente OAuth **Android** com pacote `com.safewatch.safe_watch` e o **SHA-1** da sua keystore.
4. Para **iOS**, crie um cliente OAuth **iOS** com Bundle ID `com.safewatch.safeWatch` e informe o Client ID gerado em `IOS_GOOGLE_CLIENT_ID` (local ou nos *GitHub Secrets*).

### 5. Build iOS (`.ipa` gratuito via GitHub Actions)

Para gerar um arquivo `.ipa` sem assinatura (compatível com **SideStore**, **AltStore** ou **Sideloadly**) sem precisar de Mac:
1. Em **Settings → Secrets and variables → Actions**, cadastre `TMDB_API_KEY` e (opcionalmente) `IOS_GOOGLE_CLIENT_ID`.
2. Execute o workflow **`Build iOS IPA (Unsigned)`** pela aba **Actions** (ou envie uma tag `ios-*`).
3. Baixe o artefato **`SafeWatch-iOS-unsigned-ipa`** ao final da execução.

---

## Testes e Análise Estática

```bash
flutter analyze
flutter test
```

A suíte conta com **75 testes** unitários e de widget cobrindo persistência, cálculo de estatísticas (séries, filmes e leitura), marcação em lote, resolução de episódios e lançamentos, separação automática de temporadas (`episode_groups` e hiato), filmes futuros ordenados, aba de leitura multi-fonte, leitor Webtoon resiliente, conector genérico WordPress/Madara, bloqueio por PIN/biometria, validação de URLs e `BackupMerger` sem perda de dados.

---

## Importação Opcional do TV Time (GDPR)

```bash
dart run tool/import_tvtime_gdpr.dart <pasta_gdpr_extraida> [arquivo_saida.json]
```

*(Lê `TMDB_API_KEY` de `.env.local.json` para enriquecer pôsteres, temporadas e metadados.)*

---

## Licença

Distribuído sob a licença **MIT**. Veja o arquivo [LICENSE](LICENSE) para mais detalhes.
