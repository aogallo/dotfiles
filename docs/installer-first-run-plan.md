# Plan: primera instalación completa (Ghostty, zsh, Neovim y herramientas)

> Documento de plan **sin implementación**. Estado del repositorio al momento de escribirlo:
> `HEAD` = `b9a7ce2` (`v2.0.12`) + cambios locales sin commitear para scroll, filtro de fallos y
> resumen en dos secciones de las dependencias de Neovim.
> Idioma de trabajo: español.

## 0. Diagnóstico de causa raíz

El instalador **no instala herramientas nuevas por iniciativa propia**. Su arquitectura (`AGENTS.md`)
es:

- `setup/*.sh` es la **fuente de verdad** del comportamiento de cada módulo.
- `installer/` solo inventaría módulos, previsualiza planes y delega **comandos allowlistados**
  (`installer/internal/installer/action.go` → `approvedCommands()`), siempre con confirmación.
- `Brewfile` es una baseline mínima intencional (`go`, `zsh`, `rust`, `uv`, `ghostty` cask) y no se
  debe expandir; el resto se instala incrementalmente vía manifiestos e installer.

Estado actual de los tres módulos en `installer/internal/installer/plan.go`:

| Módulo | Pasos de `FlowInstall` hoy | Consecuencia |
| --- | --- | --- |
| Neovim | `nvim-validate` → `nvim-bootstrap-dry-run` → `nvim-bootstrap-install` → `nvim-validate-post-install` → `nvim-link-*` | Sí instala lo que esté en `nvim/dependencies.tsv` con `source=homebrew` (`nvim`, `node`, `go`, `shfmt`, `shellcheck`…), pero **no están `gh`, `fzf`, `lazygit`, `opencode`**. |
| Ghostty | `ghostty-validate` → `ghostty-link-*` | **No hay paso de instalación**. Si falta `/Applications/Ghostty.app`, `validate-ghostty-config.sh` devuelve `missing ... [required]` y el flujo sigue igual: configura un app inexistente. |
| zsh | `zsh-validate` → `zsh-link-*` | **No hay paso de instalación**. `fzf` está marcado `optional` en `zsh/dependencies.tsv` aunque `zsh/.zshrc` lo integra y `fzf-lua` lo exige. |

Además, el binario publicado `v2.0.12` usa `installer/internal/source/source.go`: descarga y
verifica `dotfiles-runtime-v2.0.12.tar.gz` en `os.UserCacheDir()/dotfiles-installer/v2.0.12` e
**ignora los archivos locales del checkout**. Para probar cambios locales hay que ejecutar
`cd installer && go run ./cmd/dotfiles-installer`; para distribuirlos hace falta un tag `v*` nuevo.

Observaciones del estado actual de la máquina (diagnóstico, no acción):
- `ghostty`, `lazygit`, `gh`, `fzf`: `MISSING`. `opencode`, `nvim`, `go`, `brew`: presentes.
- No existe `/Applications/Ghostty.app` ni `$HOME/Library/Fonts`.
- `~/.zshrc` y `~/Library/Application Support/com.mitchellh.ghostty/config.ghostty` están
  enlazados al repo (ya gestionados), pero en la máquina del reporte aparecían como no gestionados
  y requieren `--apply --backup` tras confirmación.
- `setup/validate-nvim-deps.sh --post-install`: `33 checked, 0 required missing, 3 pending Mason
  (gopls, sqls, jdtls), 8 optional missing`.

---

## Parte 1 — Detectar e instalar Ghostty, zsh y Neovim antes de configurarlos

**Principio:** el orden de `FlowInstall` para los tres módulos debe ser siempre
`preflight/validate → dry-run de instalación → install (confirmación) → post-install validate → link
(backup si hace falta)`. Neovim ya lo cumple; Ghostty y zsh no.

### 1.1 Ghostty

1. Crear `setup/bootstrap-ghostty-deps.sh --dry-run|--install`, siguiendo el mismo contrato que
   `setup/bootstrap-nvim-deps.sh` (dry-run por defecto, salida `ok|dry-run|run|manual|failed`, resumen
   y código de salida).
   - Detectar `/Applications/Ghostty.app` o `$HOME/Applications/Ghostty.app`.
   - Si falta: `brew install --cask ghostty` en macOS; en Linux, guidance manual (no existe cask).
   - Instalar también la fuente requerida por `ghostty/config.ghostty` (ver Parte 3).
   - Opcional: exponer/smoke-test del CLI `ghostty +validate-config --config-file=...` si quedó
     disponible en PATH.
2. Elevar `Ghostty.app` y `IosevkaTerm NF` a `required=yes` en `ghostty/dependencies.tsv`
   (tab-separated, según validador). El CLI `ghostty` permanece `optional`.
3. Ajustar `setup/validate-ghostty-config.sh:has_dependency` para reconocer la fuente instalada por
   Homebrew (`~/Library/Fonts`, `/Library/Fonts`, Font Book) y el path de Ghostty.app.
4. En `installer/internal/installer/plan.go` (`addModuleSteps`, `ModuleGhostty`): añadir
   `ghostty-bootstrap-dry-run` (`StepDryRun`), `ghostty-bootstrap-install` (`StepInstall`,
   `ActionConfirmationRequired`) y `ghostty-validate-post-install` (`StepValidate`) **antes** de
   `addLinkSteps`. La regla `PlanBuilder.AddStep` (toda mutación precedida de preview del mismo
   módulo) queda satisfecha.

### 1.2 zsh

1. Crear `setup/bootstrap-zsh-deps.sh --dry-run|--install` (o un único
   `setup/bootstrap-module-deps.sh --module ghostty|zsh`, decisión de diseño en Parte 7):
   - `zsh` y `fzf` vía `brew install zsh fzf` en macOS (`apt-get install -y zsh fzf` en Linux).
   - `zoxide`, `atuin`, `carapace`, `nvm` siguen opcionales/manuales; no instalar nada que no esté
     en el manifiesto.
2. Promover `fzf` a `required=yes` en `zsh/dependencies.tsv`: `zsh/.zshrc` hace
   `eval "$(fzf --zsh)"` y `fzf-lua` lo necesita (`[Fzf-lua] 'fzf' is not a valid executable`).
3. Añadir en `plan.go` (`ModuleZsh`): `zsh-bootstrap-dry-run` → `zsh-bootstrap-install` →
   `zsh-validate-post-install` → `addLinkSteps`.

### 1.3 Neovim

`setup/bootstrap-nvim-deps.sh` ya instala `source=homebrew` desde `nvim/dependencies.tsv`, así que
basta con completar el inventario (Parte 2) y asegurar el prerrequisito de compilación de blink
(`rust`/`cargo`, Parte 5). Los paquetes `source=mason` siguen delegados a `nvim/plugin/mason.lua`.

### 1.4 Cambios transversales en el installer

- `installer/internal/installer/action.go`: añadir a `approvedCommands()` los argv nuevos
  (`setup/bootstrap-ghostty-deps.sh --dry-run|--install`, `setup/bootstrap-zsh-deps.sh
  --dry-run|--install` o los del script unificado).
- `installer/internal/installer/module.go`: actualizar `SourcePaths` de Ghostty y zsh para incluir
  los nuevos scripts y manifiestos.
- Tests: `installer/internal/installer/plan_test.go` (orden install → validate → link por módulo) y
  `action_test.go` (allowlist).

---

## Parte 2 — lazygit, opencode, gh y fzf en el inventario

Ninguna de estas cuatro herramientas está hoy en `nvim/dependencies.tsv`, que es el inventario que
lee `bootstrap-nvim-deps.sh`. Se añaden filas con el formato existente
`name|executable|required|source|install_hint|used_by`:

| Nueva fila en `nvim/dependencies.tsv` | Motivo en el repo | Instalación |
| --- | --- | --- |
| `GitHub CLI\|gh\|yes\|homebrew\|brew install gh\|nvim/plugin/github.lua` | `octo.nvim` falla al arrancar: `plenary.job.lua:108: gh: Executable not found` (stack trace en `nvim/plugin/github.lua:35` → `octo/gh/init.lua:108`). | `brew install gh` (macOS) / APT `gh` cuando exista. **La autenticación `gh auth login` queda manual** (límite de GitHub account/identity en `AGENTS.md`). Nota: `setup/bootstrap-dotfiles-installer.sh:safe_run` bloquea `gh` solo para el bootstrap del instalador, no para scripts de módulos. |
| `Fuzzy finder\|fzf\|yes\|homebrew\|brew install fzf\|nvim/plugin/fzf-lua.lua,zsh/.zshrc` | `fzf-lua` es el picker y `vim.ui.select`; `zsh/.zshrc` carga `fzf --zsh`. | `brew install fzf` (macOS) / APT `fzf`. Ya existe como `optional` en `zsh/dependencies.tsv`: se promueve a `required=yes` ahí también, para que `validate-zsh-config.sh` lo refleje. |
| `Lazygit\|lazygit\|yes\|homebrew\|brew install lazygit\|nvim/plugin/editor.lua` | `editor.lua:86` habilita `Snacks.lazygit` y `editor.lua:118` mapea `<leader>gg` a `Snacks.lazygit.open`, pero el binario no está instalado. | `brew install lazygit` (macOS) / APT o guidance en Linux. |
| `OpenCode\|opencode\|yes\|homebrew\|brew install opencode\|zsh/.zshrc` | Pedido explícito; hoy está instalado en `/opt/homebrew/bin/opencode` pero **no es gestionado por el instalador**. | `brew install opencode` (formula verificada con `brew info opencode`: 2.5.1, dependencia `ripgrep`, resuelta por Homebrew). **Solo el binario**; sin módulo propio ni gestión de `opencode.json` por ahora. |

**Decisión confirmada sobre `opencode`:** solo el binario dentro del inventario de herramientas,
coherente con `gh`/`fzf`/`lazygit`. No se crea `ModuleOpenCode` ni se gestiona `opencode.json`.

**Criterio de `required`:** `yes` confirmado para las cuatro (`gh`, `fzf`, `lazygit`, `opencode`)
porque forman parte de la instalación base y su ausencia produce errores visibles al abrir Neovim o
al usar `<leader>gg`. `setup/bootstrap-nvim-deps.sh` ya distingue `source=mason` (pending) de
`source=homebrew` (instalable); por tanto estas cuatro entran en la rama de instalación con
confirmación, no en el grupo de Mason.

Paquetes verificados en esta máquina con `brew info`:
`ghostty` (cask 1.4.0), `font-iosevka-term-nerd-font` (cask 3.5.1), `lazygit` (formula 0.69.0),
`gh` (formula 2.108.0), `fzf` (formula 0.77.0), `opencode` (formula 2.5.1, requiere `ripgrep`).

---

## Parte 3 — Iosevka Term Nerd Font para Ghostty

- `ghostty/config.ghostty:3` fija `font-family = IosevkaTerm NF`. Sin esa fuente instalada, Ghostty
  usa fallback y **no se renderizan los iconos Nerd Font** (Niños/Material/D kidney icons de
  `config.icons`, `blink.cmp`, `Snacks`, `fzf-lua`).
- Hoy `ghostty/dependencies.tsv` la declara `no` y `ghostty/README.md:48` sugiere un override local;
  además el `README.md` raíz todavía dice «I use the JetBrains Mono font» y documenta iTerm2.
- Plan:
  1. `IosevkaTerm NF` → `required=yes` en `ghostty/dependencies.tsv`, `source=Nerd Fonts`.
  2. **Decisión confirmada: Homebrew.** Instalación en `setup/bootstrap-ghostty-deps.sh` mediante
     `brew install --cask font-iosevka-term-nerd-font` (cask 3.5.1 verificado con `brew info`),
     sin fallback de descarga manual. Registrar la fuente como instalada en el reporte del paso.
  3. El cask instala `IosevkaTermNerdFont-Regular.ttf`, `IosevkaTermNerdFont-Bold.ttf`, etc., que
     **ya coincide** con los archivos que comprueba `validate-ghostty-config.sh:has_dependency`;
     basta con mantener/verificar esa detección tras la instalación (y la alternativa vía Font Book).
  4. Actualizar `ghostty/README.md` (de «optional» a «required, instalado por el bootstrap») y
     `README.md` raíz (sección `Font` y `Ghosty`, actualizar a IosevkaTerm NF + Ghostty).

---

## Parte 4 — Mason vs. no-Mason: clasificación y salida compacta

Los cambios ya presentes en el árbol de trabajo resuelven el ruido del log:

- `installer/internal/installer/report.go`: `Report.NeovimDependencies` con `Detected` /
  `NotDetected`, un único `ReportItem` por script y deduplicación entre pasos; el stdout completo
  sigue en `RawLogs`.
- `installer/internal/tui/view.go`: dos secciones comprimidas («Already detected (N)» /
  «Not detected (M)») en vez de una línea por paquete; `…` azul para `Pending`; filtro `f` de
  solo fallos (`Failed`/`Missing`/`Cancelled`); `NeedsReview` separado de `Failed`.
- `installer/internal/tui/update.go`: `progressResultFromStep` usa el mismo resumen durante la
  ejecución.

**Falta completar** para cerrar el pedido «analiza las dependencias de Neovim y las que no sean
instaladas por Mason y que deban instalarse manualmente»:

Clasificar cada fila del manifiesto en tres cubetas explícitas, tanto en el validador/bootstrap como
en el reporte:

1. **Mason** (`source=mason` o `mason/*`, p. ej. `gopls`, `sqls`, `jdtls`, `vtsls`, `stylua`):
   `Pending first Neovim startup`, instaladas por `nvim/plugin/mason.lua:ensure_installed` al abrir
   Neovim de forma interactiva. **Nunca cuentan como fallo.**
2. **Instalables por el installer** (`homebrew`, `go`, `pnpm`, `npm` con receta implementada en
   `setup/bootstrap-nvim-deps.sh`: `nvim`, `node`, `go`, `gh`, `fzf`, `lazygit`, `opencode`,
   `shfmt`, `shellcheck`, `gotestsum`, `tsgo`, `stylelint-lsp`, `bash-language-server`):
   se instalan tras confirmación y se verifican en `--post-install`; solo si siguen faltando tras
   el intento son `Failed`/`Missing`.
3. **Manuales / externas** (`curl`, `external`, `plugin`, `manual`, p. ej. `ty`,
   `cfn-lsp-server-standalone.js`, `gh auth login`, nvm): se listan en una sección
   `Manual / external` con la instrucción exacta de `install_hint` y **no se cuentan como fallo**
   salvo que sean `required=yes` y no tengán automatización (en cuyo caso se marcan `Manual action
   needed`, no `Failed`).

Implementación sugerida: añadir una función `classifyDependency` en `setup/validate-nvim-deps.sh` y
`setup/bootstrap-nvim-deps.sh` (o un único script compartido fuente) y reflejar la misma categoría
en `installer/internal/installer/report.go` + tests en `setup/validate-nvim-deps_test.sh`,
`setup/bootstrap-nvim-deps_test.sh` y `report_test.go`.

---

## Parte 5 — blink.cmp: compilación del matcher nativo Rust

**Causa del error:** `blink.cmp` V2 necesita compilar su librería nativa (`require('blink.cmp')
.build():pwait()`). Hoy `nvim/plugin/blink.lua:26` lo hace únicamente desde
`on_plugin_update('blink.cmp', ...)`, que es un autocmd `PackChanged` disparado **solo** cuando el
plugin se instala o actualiza. Si el plugin ya estaba en disco, o el evento ocurre antes de que el
módulo sea utilizable, no hay binario nativo y aparece:
`Rust fuzzy matcher not available, falling back to Lua implementation` +
`V2 uses a new build/download system ...`.

**Por qué falló el intento del usuario:**
```lua
vim.pack.add({ 'https://github.com/saghen/blink.lib', 'https://github.com/saghen/blink.cmp' })
local cmp = require('blink.cmp')
cmp.build():pwait()
cmp.setup()
```
1. `vim.pack.add` no garantiza que el plugin esté cargado en la línea siguiente; hace falta esperar
   a que `vim.pack` termine (`PackChanged` / hook posterior al `add`) antes de `require`.
2. `nvim/lua/vim-pack.lua:configure` ya llama `mod.setup(opts)` con toda la configuración de
   `blink.lua`; un `cmp.setup()` sin argumentos la sobrescribe.

**Implementación (sin hooks nuevos en `vim-pack.lua`):**
1. Limpieza del contrato `PluginSpec`: `setup = false` → `auto_setup = false` (boolean explícito,
   default `true`), `on_setup` documentado como hook de configuración que corre con o sin
   `auto_setup`, y eliminación del campo muerto `run`. No se añaden `post_add`/`on_ready`:
   `opts = function()` ya se evalúa justo antes de `mod.setup(opts)`.
2. En `nvim/plugin/blink.lua`, `ensure_blink_native()` comprueba `cmp.library_available()` y, si
   falta, llama `cmp.build():pwait(300000)` una sola vez por sesión desde `opts = function()` del
   spec de `blink.cmp` y desde `on_plugin_update('blink.cmp', ...)`. Si `cargo` falta o el build
   falla, `vim.notify` con instrucción clara en vez de degradación silenciosa. **No** llama
   `cmp.setup()` de nuevo.
3. `Rust toolchain|cargo|yes|homebrew|brew install rust|nvim/plugin/blink.lua` en
   `nvim/dependencies.tsv` para que el build nativo tenga compilador.
4. Validación: `nvim --headless -u nvim/init.lua '+quitall'` y tests offline
   `vim_pack_auto_setup_smoke.lua` + `blink_native_smoke.lua`.

---

## Parte 6 — `:TSInstallConfigured` / `:TSUpdateConfigured` automáticos en instalación nueva

**Situación actual:** `nvim/plugin/treesitter.lua` define la lista `parses` (34 parsers) y crea los
comandos `:TSInstallConfigured` y `:TSUpdateConfigured` en `on_setup`, además de
`on_plugin_update('nvim-treesitter', update_parsers)`. `nvim/README.md:391-397` pide al usuario
ejecutarlos manualmente. En una instalación nueva eso significa **cero parsers** hasta que el
usuario interviene, afectando resaltado, folding (`config/autocmds.lua` →
`vim.treesitter.foldexpr()`), incremental selection y textobjects.

**Plan:**
1. Reutilizar el patrón ya presente en `nvim/lua/vim-pack.lua` (`applied_marker` en
   `stdpath('state')`): marker `nvim-treesitter-parsers-initialized` que registra el hash de
   `parses` o el estado de instalación.
2. En `on_setup` de `nvim-treesitter`:
   - Si `#vim.api.nvim_list_uis() > 0` (misma guardia que `nvim/plugin/mason.lua` para no romper
     `--headless` ni tests offline) y falta el marker o falta algún parser de `parses`,
     lanzar `install_parsers()` de forma **asíncrona** (`vim.schedule` / `vim.system` o job con
     timeout) para no bloquear el primer arranque, y escribir el marker al terminar.
   - Notificar una sola vez el inicio/fin con `vim.notify`.
3. Conservar `:TSInstallConfigured` y `:TSUpdateConfigured` como comandos de mantenimiento manual y
   `on_plugin_update('nvim-treesitter', update_parsers)` para actualizaciones de plugins.
4. Actualizar `nvim/README.md` (sección Treesitter): dejar claro que la primera instalación instala
   los parsers automáticamente y que los comandos quedan para reparación/actualización.
5. Validación: `nvim --headless -u nvim/init.lua '+quitall'` sigue limpio; comprobar en arranque
   interactivo simulado que el marker se escribe y que `require('nvim-treesitter').install` se
   invoca una sola vez.

---

## Parte 7 — Unificación de manifiestos, tests, documentación y release

### 7.1 Fuente de verdad y propiedad de cada fila

Hoy hay tres manifiestos con formatos distintos (`|` en `nvim/` y `zsh/`, tabs en `ghostty/`;
documentado en `AGENTS.md`) y `readDependencyManifest` en `module.go` ya soporta ambos.

- No duplicar lógica de instalación: cada herramienta tiene **un dueño de instalación**:
  - `nvim/dependencies.tsv` → `nvim`, `node`, `cargo`, `gh`, `fzf`, `lazygit`, `opencode` y el resto
    de herramientas usadas por Neovim; lo instala `setup/bootstrap-nvim-deps.sh`.
  - `zsh/dependencies.tsv` → `zsh` y `fzf` como dependencia de shell (`fzf` `required=yes`,
    `used_by` cruzado; la instalación real la hace el bootstrap de Neovim o un único bootstrap
    compartido, pero la validación de zsh la reporta).
  - `ghostty/dependencies.tsv` → `Ghostty.app`, `ghostty` CLI y `IosevkaTerm NF`; lo instala
    `setup/bootstrap-ghostty-deps.sh`.
  - `browsers/dependencies.tsv` → Google Chrome y Brave Browser (`required=yes`); los instala
    `setup/bootstrap-browsers-deps.sh` vía casks en macOS, con guía manual en Linux.
- Alternativa a evaluar en implementación: extraer un helper común
  `setup/lib/brew-install.sh` (o `setup/bootstrap-module-deps.sh --module ...`) para no repetir
  `install_homebrew_dependency`/`install_linux_dependency` en tres scripts. Mantener `setup/*.sh`
  como única fuente de verdad y atualizar `AGENTS.md` si aparece un helper bajo `setup/lib/`.

### 7.2 Tests (espejo de `.github/workflows/installer-ci.yml`)

Nuevos/actualizados:
- `setup/validate-nvim-deps_test.sh`: cubrir `gh`, `fzf`, `lazygit`, `opencode`, `cargo` y las tres
  cubetas (Mason / instalable / manual) sin requerir Brew en CI.
- `setup/bootstrap-nvim-deps_test.sh`:dry-run con PATH aislado para las nuevas filas homebrew y
  verificar que Mason sigue en `pending`.
- `setup/validate-ghostty-config_test.sh` y `setup/validate-zsh-config_test.sh` (nuevos):
  detección de Ghostty.app, fuente IosevkaTerm NF y `fzf` required; sintaxis ysource idempotente.
- `setup/bootstrap-ghostty-deps_test.sh` y `setup/bootstrap-zsh-deps_test.sh` (o los del script
  unificado): dry-run en macOS/Linux sin ejecutar brew real.
- `installer/internal/installer/plan_test.go`, `action_test.go`, `report_test.go`;
  `installer/internal/tui/view_test.go`, `update_test.go`.
- Comprobación completa:
  ```sh
  (cd installer && test -z "$(gofmt -l .)" && go test ./...)
  bash setup/bootstrap-dotfiles-installer_test.sh
  bash setup/validate-nvim-deps_test.sh
  bash setup/bootstrap-nvim-deps_test.sh
  bash setup/generate-homebrew-formula_test.sh
  bash -n setup/*.sh
  stylua --check nvim
  nvim --headless -u nvim/init.lua '+quitall'
  ```
  Incluye los 11 scripts `setup/*_test.sh` y los tests offline de `nvim/tests/`.

### 7.3 Documentación

- `AGENTS.md`: reflejar los nuevos scripts/manifiestos y la política de instalación detectar →
  instalar → configurar.
- `README.md`: actualizar secciones `Font` (JetBrains Mono → IosevkaTerm NF) y `Ghosty`, y listing
  de herramientas instaladas por el installer (`gh`, `fzf`, `lazygit`, `opencode`).
- `ghostty/README.md`, `zsh/README.md`, `nvim/README.md`, `installer/README.md`: prerrequisitos,
  uso, validación, recuperación y límites manuales. Todo módulo mantiene su `README.md` como manual
  operativo.

### 7.4 Límites manuales (no automatizar)

`gh auth login`, SSH/identidad de Git, aprobaciones de seguridad de macOS, importación VIA del
teclado, TPM (`prefix + I`), reparación del bundle standalone de AWS cfn-lsp y la configuración
`opencode.json` si se decide que es privada.

### 7.5 Prueba y distribución

1. Probar localmente con `cd installer && go run ./cmd/dotfiles-installer` (el binario `v2.0.12`
   usa el runtime archive cacheado y no verá estos cambios).
2. Trabajar en rama feature con commits convencionales y abrir PR; **no** commitear/pushear/mergear
   directamente a `main`.
3. Tras revisión y merge, publicar un tag `v*` nuevo para que
   `.github/workflows/release-installer.yml` regenere `dotfiles-runtime-<tag>.tar.gz`, los binarios
   darwin/linux y la formula de Homebrew.

---

## Secuencia de implementación propuesta

| Fase | Alcance | Salida verificable |
| --- | --- | --- |
| 0 | Consolidar en rama feature los cambios locales actuales: scroll, filtro `f`, resumen de dos secciones, `AGENTS.md`, `.gitignore`, `.aidlc/`, `.gitattributes`, `opencode.json` | Tests verdes actuales |
| 1 | Manifiestos + scripts de bootstrap/validación de Ghostty (app + fuente), zsh (`fzf`) y Neovim (`gh`, `fzf`, `lazygit`, `opencode`, `cargo`) | Dry-runs y tests de scripts verdes |
| 2 | `plan.go`, `action.go`, `module.go`: orden detectar → instalar → validar → enlazar; módulo `browsers` (Chrome/Brave); reporte de 3 cubetas | `go test ./...` + tests de scripts + plan de install completo |
| 3 | Neovim first-run: contrato `auto_setup`/`on_setup`, `blink.lua` build nativo y `treesitter.lua` parsers automáticos | `stylua --check`, `nvim --headless`, 3 tests offline nuevos |
| 4 | Tests, READMEs, `AGENTS.md`, PR y tag de release | CI verde + binario/runtime nuevos |

## Decisiones confirmadas (2026-12-28)

1. **`opencode`**: solo el binario (`brew install opencode`, formula), sin módulo propio ni gestión
   de `opencode.json` por ahora.
2. **IosevkaTerm NF**: instalación vía Homebrew (`brew install --cask font-iosevka-term-nerd-font`),
   sin descarga manual.
3. **`fzf` y `lazygit`**: `required=yes` (junto con `gh` y `opencode`), sin opción de exclusión.
4. **Árbol de trabajo**: los cambios locales sin commitear (`AGENTS.md`, `.gitignore`, `.aidlc/`,
   `.gitattributes`, `opencode.json`) se incluyen en la misma rama feature del PR; no se descartan.
5. **Chrome y Brave Browser** (petición adicional para Fase 2): módulo gestionado `browsers/` con
   `browsers/dependencies.tsv`, `setup/validate-browsers.sh` y
   `setup/bootstrap-browsers-deps.sh`. Ambos son `required=yes`; en macOS se instalan con los casks
   `google-chrome` y `brave-browser` tras confirmación, y en Linux quedan como guía manual. No hay
   configuración ni perfil gestionado por el repo.

No quedan preguntas abiertas. Fases 1, 2 y 3 están implementadas y verificadas; queda Fase 4
(documentación final, PR y tag de release).
