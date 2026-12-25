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
  Tracker pessoal de séries e filmes em Flutter, inspirado no antigo <strong>TV Time</strong>, com sincronização privada por usuário no próprio <strong>Google Drive</strong>.
</p>

---

## Sobre o Safe Watch

O **Safe Watch** permite acompanhar episódios de séries e filmes que você assistiu, quer assistir ou está assistindo no momento — tudo integrado à API do **TMDB** (pôsteres, banners, sinopses, elenco, trailers, datas de lançamento e provedores de streaming no Brasil) e sem depender de servidor pago: cada usuário autenticado mantém seu próprio backup privado na pasta oculta `appDataFolder` do seu Google Drive.

## Funcionalidades

### Séries e Filmes
- Abas **MINHA LISTA** e **EM BREVE**, com alternância entre **modo Grade** (3 colunas) e **modo Lista** (com check rápido em 1 toque).
- Filmes ainda não lançados exibem **contagem regressiva** (`1 DIA`, `14 DIAS`, `2 MESES`, `1 ANO`, `EM BREVE`) na grade, na lista, na biblioteca e nos detalhes (`ESTREIA EM ...`).
- Em **Filmes → Em breve**, exibe sugestões puras de lançamentos futuros (filtrando filmes já lançados ou já na sua lista), ordenadas do mais próximo ao mais distante, com botão rápido **`+`**.
- Seções organizadas automaticamente: *Assistir a seguir*, *Sem assistir há algum tempo*, *Não iniciados*, *Assistir depois*, *Em dia* e *Concluídas*.
- **Barras de progresso coloridas por estado:**
  - **Ciano (`#00C2E0`)** — assistindo (em andamento)
  - **Âmbar (`#F59E0B`)** — assistida, mas continua (*Em dia / Continua...*)
  - **Verde (`#22C55E`)** — assistida e finalizada (*Concluída / Cancelada*)
- Menu de opções ao segurar um pôster ou tocar em `•••`: personalizar pôster/banner, favoritar, adicionar à lista, assistir depois, *Interromper / arquivar / dropar*, remover e compartilhar.

### Episódios e Lançamentos
- Cálculo real do próximo episódio com base nas temporadas e datas de exibição (`airDate`, `last_episode_to_air` e `next_episode_to_air`) do TMDB — sem episódios fantasmas.
- Banner contextual ao finalizar todos os episódios disponíveis: **`Continua...`** (com data prevista do próximo episódio quando disponível) ou **`Tudo assistido`**.
- Séries e episódios ainda não lançados exibem **contagem regressiva** (`HOJE`, `1 DIA`, `14 DIAS`, `2 MESES`, `1 ANO`, `EM BREVE`) no lugar do botão de confirmar.
- Diálogo **"Marcar todos acima?"** ao marcar um episódio mais abaixo (preservando contagens de rewatch já salvas, como `×2`, `×3`).
- *"Marcar tudo como assistido"* e *"Marcar temporada"* ignoram episódios que ainda não estrearam.

### Explorar, Busca e Recomendações
- Feed de tendências, prateleiras *Descobrir* e busca com debounce integrada ao TMDB.
- Botão **`+` / `✓`** no *Explorar* com remoção rápida ao tocar novamente no `✓` (com opção *DESFAZER* ou confirmação se já houver progresso).
- Barra fixa inferior nos detalhes para **`ADICIONAR À LISTA PARA ASSISTIR`** ou **`REMOVER DA LISTA`** (quando o título está apenas na fila *Assistir a seguir*).
- Seção **"As pessoas também assistiram"** oculta títulos já assistidos/adicionados e traz um botão compacto **`+`** no canto superior direito de cada card.
- Opção de **favorito** disponível para filmes apenas após marcá-los como assistidos.

### Perfil, Estatísticas e Listas
- Estatísticas de tempo assistido, episódios vistos, filmes vistos e rankings.
- Listas personalizadas com colagem de pôsteres e adição/remoção rápida.
- Biblioteca filtrável por ordenação e progresso (em **Filmes favoritos**, exibe apenas ordenação).
- Exportação e importação manual de **backup JSON** em *Configurações*.

### Sincronização no Google Drive e Privacidade
- **Login com Google** com auto-sync bidirecional via `drive.appdata` (`safewatch_backup.json` privado por usuário).
- **Modo visitante** (*Continuar sem conta*), salvando os dados apenas localmente no aparelho.
- Botão **Sair da conta** limpa os dados locais para evitar mistura entre contas no mesmo aparelho.
- Navegação Android intuitiva: o botão *Voltar* em *Filmes*, *Explorar* ou *Perfil* retorna para *Séries* (quando não está em uma sub-tela).

## Paleta de Cores

| Uso | Cor | Hex |
|---|---|---|
| Fundo principal (Midnight-Navy) | Azul-marinho profundo | `#070D14` |
| Superfícies e cards | Navy escuro | `#111E2D` / `#152536` |
| Destaque / Assistindo | Ciano elétrico | `#00C2E0` |
| Em dia / Continua... / Em breve | Âmbar | `#F59E0B` |
| Concluída / Assistida | Verde | `#22C55E` |

## Tecnologias

- **Flutter** & **Dart** (SDK `^3.8.0`)
- **Riverpod** (`flutter_riverpod`) para gerenciamento de estado
- **GoRouter** (`go_router`) para navegação declarativa
- **Dio** (`dio`) para requisições HTTP
- **SharedPreferences** (`shared_preferences`) para persistência local
- **Google Sign-In** (`google_sign_in`) + Google Drive API (`drive.appdata`)
- **URL Launcher** (`url_launcher`) para trailers e links externos

## Estrutura do Projeto

```text
assets/
  images/                  # Ícone e wordmark oficiais (variantes claro/escuro)
lib/
  core/                    # API clients (TMDB/Trakt/TVDB/Watchmode), rotas, tema, sync Drive
  features/
    auth/                  # Tela de login (Google / visitante)
    profile/               # Perfil, edição, estatísticas, listas, biblioteca e configurações
    search/                # Explorar, busca e tela de detalhes de séries/filmes
    watched_list/          # Listas de séries/filmes, modelo de progresso e resolução de episódios
  shared/
    widgets/               # Bottom nav, pôsteres, check, countdown e componentes de marca
test/                      # Testes unitários e de widget
tool/
  import_tvtime_gdpr.dart  # Utilitário opcional para importar backup GDPR do TV Time
```

## Como Executar Localmente

### 1. Instalar dependências

```bash
flutter pub get
```

### 2. Configurar a chave da API do TMDB

Crie um arquivo `.env.local.json` na raiz do projeto (ele já está no `.gitignore`):

```json
{
  "TMDB_API_KEY": "SEU_TOKEN_V4_BEARER_DO_TMDB"
}
```

> Você também pode informar/atualizar o token diretamente dentro do app em **Perfil → `•••` → Configurações → Chave API do TMDB**.

### 3. Executar ou gerar APK

No Windows, prefira `--dart-define-from-file` para garantir que o token seja repassado corretamente ao build:

```bash
flutter run --dart-define-from-file=.env.local.json
```

Para gerar um APK debug para testes em Android:

```bash
flutter build apk --debug --dart-define-from-file=.env.local.json
```

### 4. Sincronização com Google Drive (opcional)

Para habilitar o login com Google e backup na pasta privada `appDataFolder` no seu próprio projeto do Google Cloud (sem custos):
1. Ative a **Google Drive API**.
2. Em **Google Auth Platform**, adicione o escopo `https://www.googleapis.com/auth/drive.appdata` e cadastre os e-mails em *Usuários de teste* (enquanto o app estiver em modo *Teste*).
3. Crie um cliente OAuth **Android** com o pacote `com.safewatch.safe_watch` e o **SHA-1** da sua keystore de build.

## Testes e Análise Estática

```bash
flutter analyze
flutter test
```

A suíte atual conta com **27 testes** unitários e de widget cobrindo persistência, cálculo de estatísticas, marcação em lote, resolução de episódios/lançamentos, filmes futuros ordenados, cores de progresso, filtros de favoritos, recomendações, barra fixa de adicionar/remover e navegação.

## Importação Opcional do TV Time (GDPR)

Se você possui a exportação GDPR do antigo TV Time extraída em uma pasta local, pode gerar um JSON compatível com o backup do Safe Watch:

```bash
dart run tool/import_tvtime_gdpr.dart <pasta_gdpr_extraida> [arquivo_saida.json]
```

*(O script lê `TMDB_API_KEY` de `.env.local.json` para enriquecer pôsteres, temporadas e metadados.)*
