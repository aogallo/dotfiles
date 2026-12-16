# Análisis de la toolchain de TypeScript/JavaScript en Neovim

- **Fecha del análisis**: 15 de diciembre de 2026.
- **Neovim de referencia**: 0.12.1 (`nvim --version` en la máquina de análisis).
- **LazyVim de referencia**: `v16.0.3` (la versión citada en `docs/nvim-lazyvim-analysis.md`, 8 de diciembre de 2026). Se usa solo como arena de comparación, no se adopta: la decisión de fondo sigue siendo la recomendación híbrida de ese informe (mantener `vim.pack` y copiar recetas de los extras).
- **Alcance**: comparar Biome, oxc, tsc y vtsls en cuatro roles (servidor LSP, formateador, linter, chequeo de tipos), recomendar la combinación mínima por rol y migrar la configuración de TS/JS en `nvim/`.
- **Verificación del documento**: las afirmaciones sobre cada herramienta se apoyan en las fuentes de la §6 con la versión consultada. Lo que no se pudo verificar está marcado explícitamente en la §4.

## 1. Qué es cada opción y qué roles cubre

| Herramienta | Versión citada | Qué es | LSP | Formateador | Linter | Chequeo de tipos |
|---|---|---|---|---|---|---|
| **Biome** | `2.6.11` (`npm view @biomejs/biome version`) | Toolchain única para la web: CLI de formato y lint, más servidor LSP propio (`biome lsp-proxy`). | ✅ `lsp-proxy` | ✅ `biome format` | ✅ `biome lint` / `biome check` | ❌ |
| **oxc** | `oxlint 1.98.0`, `oxfmt 0.83.0` (`npm view`) | Suite Rust: `oxlint` (linter), `oxfmt` (formateador), parser/resolver. No es un servidor de lenguaje TypeScript. | ❌ como LSP de TS | ✅ `oxfmt` | ✅ `oxlint` | ⚠️ parcial y opcional (`--type-check`, integración `oxlint-tsgolint`) |
| **tsc** | `7.0.2` (`npm view typescript version`) | Compilador de TypeScript. Con `noEmit` se usa como chequeador de tipos; no formatea ni lintea. | ❌ | ❌ | ❌ | ✅ `tsc --noEmit` |
| **vtsls** | `0.3.0` (`npm view @vtsls/language-server version`) | Servidor LSP que envuelve el `tsserver` incluido con la extensión de TypeScript de VSCode, con parches mínimos. | ✅ `vtsls --stdio` | ⚠️ format básico vía LSP | ❌ | ✅ diagnósticos en editor |

Las celdas ❌ significan «la herramienta no cubre ese rol», no «se puede forzar con un truco». La distinción importa porque la recomendación de la §5 es por rol y no busca una única herramienta que lo haga todo.

## 2. Diferencias entre las cuatro opciones

### 2.1 Roles y capacidades

- **Biome** cubre dos roles con un solo binario: formato y lint. `biome check --write` hace las tres cosas que nombra su documentación (formatear, lintear y ordenar imports); `biome ci` es la variante para CI. Su LSP expone esas mismas capacidades al editor. **No chequea tipos**: un archivo con un error de tipo no produce un diagnóstico de Biome.
- **oxc** separa el linter (`oxlint`) del formateador (`oxfmt`). `oxlint` tiene más de 660 reglas y puede hacer análisis type-aware, pero ese modo **no está activo por defecto**: hay que pedirlo con `--type-aware` / `--type-check` / `--type-check-only` y depende de la integración opcional `oxlint-tsgolint`. `oxfmt` tiene modos `--check`, `--list-different` y escritura por defecto, y la variante JS/Rust (napi) agrega LSP y formato de lenguajes embebidos; la variante Rust pura es solo CLI. Es decir: oxc puede *verificar* tipos desde la CLI, pero no ofrece un LSP de TypeScript con el que Neovim pueda dar diagnósticos mientras se escribe.
- **tsc** es el chequeador de tipos por excelencia. `noEmit` lo convierte en herramienta de chequeo sin generar JavaScript, y desde TypeScript 5.6 `--noCheck` permite separar emisión de chequeo. No tiene formateador ni linter propios, y no es el servidor que Neovim conecta para completado y navegación.
- **vtsls** es el servidor: completion, definición, hover, rename, code actions, organize imports, selección de versión de TypeScript del workspace y diagnósticos de tipos vía `tsserver`. Tiene `documentFormatting`, pero su formato es el del servidor de TypeScript, no una herramienta de formato opinionada. **No trae reglas de lint**: no reemplaza a ESLint en proyecto que dependa de reglas ESLint.

### 2.2 Integración con Neovim

| Herramienta | Forma de conexión en esta configuración | Esfuerzo |
|---|---|---|
| Biome | CLI por `conform` (`formatters_by_ft`) + LSP por `nvim/lsp/biome.lua` con `cmd = { 'biome', 'lsp-proxy' }`. `conform` ya trae definición built-in del formateador `biome`. | Bajo: dos archivos de config y una fila de inventario. |
| oxc | Requiere dos binarios y dos cables: `oxfmt` en `conform`, `oxlint` como proveedor de diagnósticos (esta config no tiene `null-ls`/`lint` que lo haga). | Medio-alto: hoy no hay un slot natural para un linter CLI con diagnósticos. |
| tsc | Comando explícito (`tsc --noEmit`) documentado; no se cablea como LSP. | Mínimo: documentación + instalación. |
| vtsls | Archivo en `nvim/lsp/` con `cmd = { 'vtsls', '--stdio' }`; el cargador ya hace `vim.lsp.enable` sobre `lsp/*.lua`. Reemplaza directamente a `nvim/lsp/tsgo.lua`. | Bajo: un archivo nuevo y bajar el viejo. |

### 2.3 Dependencias y portabilidad

- Biome se instala con `pnpm add -g @biomejs/biome` o con Mason (paquete `biome` confirmado en `mason-org/mason-registry`). Un binario, sin Node en runtime. Mason lo symlinka al `bin/` que ya está en el `PATH` de Neovim, y el registry publica paquetes para macOS y Windows.
- vtsls se instala con `pnpm add -g @vtsls/language-server` o con Mason (paquete `vtsls` confirmado en el registry). Requiere Node (>= 16 según el README del proyecto), mismo requisito que ya impone `tsgo` y `eslint-lsp` en la configuración actual.
- tsc llega con `pnpm add -g typescript`; la versión citada es la estable `7.0.2`, no el preview `@typescript/native-preview` que hoy provee `tsgo`.
- oxc son dos paquetes (`oxlint`, `oxfmt`) y, si se quiere type-aware, un tercer componente opcional. Ninguno de los dos primeros resuelve el rol de servidor.

## 3. Matriz rol × herramienta

| Rol | Biome | oxc | tsc | vtsls |
|---|---|---|---|---|
| Servidor LSP | ✅ (lsp-proxy, sin semántica TS) | ❌ | ❌ | ✅ (**elegido**) |
| Formateador TS/JS | ✅ (**elegido**) | ✅ | ❌ | ⚠️ básico |
| Linter TS/JS | ✅ (**elegido**) | ✅ | ❌ | ❌ |
| Chequeo de tipos | ❌ | ⚠️ opcional por CLI | ✅ (**elegido**) | ✅ en editor |

La recomendación no elige una columna: elige una celda por fila. Esa es la combinación mínima que cubre los cuatro roles con dos herramientas nuevas (Biome y vtsls) más el compilador que ya existía como lenguaje.

## 4. Limitaciones, riesgos y lo no verificado

| Riesgo o límite | Impacto concreto |
|---|---|
| Biome no chequea tipos. | Si se eliminara vtsls y `tsc`, el editor dejaría de mostrar errores de tipo. Por eso la recomendación conserva ambos. |
| El linter de Biome no es ESLint. | Un proyecto con reglas ESLint propias no las hereda. Por eso `nvim/lsp/eslint.lua` se conserva con `astro` y `graphql`; esos filetypes no migran en esta entrega. **No verificado**: compatibilidad de reglas con el ESLint concreto de cada proyecto del usuario. |
| `vtsls` envuelve el `tsserver` de VSCode; versiones nuevas de TypeScript pueden cambiar la extensión. | El riesgo es de upgraded de dependencia, no de configuración: basta con actualizar el paquete. LazyVim `v16.0.3` usa vtsls en su extra de TypeScript, así que la receta es una referencia mantenida. |
| oxc type-aware depende de `oxlint-tsgolint`, que no está activo por defecto. | Descartado para el rol de chequeo de tipos: `tsc` hace lo mismo sin flag experimental. |
| El formato de Biome es opinionado y no tiene exactamente la misma salida que Prettier en todos los casos. | Cambia el formato de archivos TS/JS existentes la primera vez que se guarden. No se verificó un diff sobre el código real del usuario. |
| **No verificado** en esta entrega: qué servidor gana si el usuario llama a `vim.lsp.buf.format()` directamente con vtsls y Biome adjuntos. | En el flujo de guardado no hay ambigüedad: `conform` ejecuta el CLI de Biome con `lsp_format = 'fallback'`, así que el LSP solo formatea cuando no hay formateador CLI. El llamado directo a `vim.lsp.buf.format()` queda fuera del alcance de esta entrega. |
| **No verificado** en esta entrega: ejecución real de los binarios en Windows. | Las recetas de instalación son las de los projects upstream y son multiplataforma; no hay una máquina Windows en el análisis. |

## 5. Recomendación por rol

| Rol | Elección | Reemplaza | Queda sin cambios |
|---|---|---|---|
| Servidor LSP | **vtsls 0.3.0** | `nvim/lsp/tsgo.lua` para los cuatro filetypes TS/JS | `nvim/lsp/eslint.lua` y sus filetypes `astro`, `graphql`; el resto de servidores |
| Formateador TS/JS | **Biome 2.6.11** vía `conform` | `prettier` y `dprint` en `javascript`, `javascriptreact`, `typescript`, `typescriptreact` | `prettier` en `markdown`, `yaml`, `less`, `scss`, `json`, `jsonc`; `dprint` en `json`, `jsonc`, `graphql`, `markdown` |
| Linter TS/JS | **Biome 2.6.11** vía `biome lsp-proxy` | Los diagnósticos de ESLint en TS/JS | ESLint en `astro` y `graphql`, con su configuración actual |
| Chequeo de tipos | **tsc 7.0.2** (`tsc --noEmit`) + diagnósticos de vtsls | `tsgo` como única fuente de diagnósticos de tipos | Nada: es un rol que antes no tenía comando explícito |

**Por qué esta combinación y no otra:**

1. **vtsls antes que tsgo.** tsgo es el preview nativo del compilador y hoy solo da el LSP básico. vtsls da, además, organize imports, rename fiable, selección de versión del workspace y code actions de TypeScript, que son las capacidades que LazyVim ya entrega en su extra y que motivaron el análisis inicial.
2. **Biome para formato y lint, no oxc.** Biome cubre ambos roles con un binario y encaja en el patrón existente (`conform` para formato, `nvim/lsp/*.lua` para LSP). oxc dejaría el linter fuera del editor sin un proveedor de diagnósticos, y su modo type-aware es una opción experimental de CLI.
3. **tsc para el chequeo explícito.** `tsc --noEmit` es la forma documentada de usar el compilador como chequeador. No se le pide que formatee ni que lintee; vtsls ya muestra los mismos diagnósticos mientras se escribe.
4. **Nada de lo ajeno a TS/JS se toca.** El flujo de base de datos, `vim.pack`, las 13 suites y `stylua` quedan como están.

## 6. Fuentes

| Fuente | Versión / fecha | Uso en este documento |
|---|---|---|
| `npm view @biomejs/biome version` | `2.6.11`, consultado el 15 de dic. de 2026 | Versión de Biome |
| Biome — Language server (`https://biomejs.dev/reference/language-server`) | docs vigentes | `lsp-proxy`, soporte LSP de primera clase, integración con Neovim vía `nvim-lspconfig` |
| Biome — CLI (`https://biomejs.dev/reference/cli`) | docs vigentes | `biome check --write`, `biome lint`, `biome ci`, `biome lsp-proxy` |
| Biome — Configure Biome (`https://biomejs.dev/guides/configure-biome/`) | docs vigentes | `formatter.enabled`, `linter.enabled`, `assist.enabled` e inline config del editor |
| `npm view oxlint version` / `npm view oxfmt version` | `1.98.0` / `0.83.0`, consultado el 15 de dic. de 2026 | Versiones de oxc |
| oxc — `apps/oxlint/src/command/lint.rs` y `apps/oxfmt/src/cli/command.rs` (`https://github.com/oxc-project/oxc`) | rama `main` | Flags `--type-aware`, `--type-check`, `--type-check-only`; modos `--check`/`--list-different`; alcance de la build napi vs Rust pura |
| `npm view typescript version` | `7.0.2`, consultado el 15 de dic. de 2026 | Versión de tsc |
| TypeScript — `noEmit` y `--noCheck` (`https://www.typescriptlang.org/tsconfig/`) | docs vigentes | Chequeo de tipos sin emisión y separación de fases |
| `npm view @vtsls/language-server version` | `0.3.0`, consultado el 15 de dic. de 2026 | Versión de vtsls |
| vtsls — README (`https://github.com/yioneko/vtsls`) | rama `main` | `npm install -g @vtsls/language-server`, `vtsls --stdio`, comandos `organizeImports`, `selectTypeScriptVersion`, handlers de formato |
| LazyVim — extra VTSLS (`https://lazyvim.org/extras/lang/typescript/vtsls`) | `v16.0.3` | vtsls como opción mantenida en el ecosistema LazyVim |
| `mason-org/mason-registry` — `packages/biome`, `packages/vtsls` | rama `main`, consultado el 15 de dic. de 2026 | Los dos paquetes existen en Mason |
| `conform.nvim` — `lua/conform/formatters/biome.lua` | rama `master`, consultado el 15 de dic. de 2026 | Formateador `biome` built-in: `format --stdin-file-path $FILENAME` y detección de `biome.json*` |
| `docs/nvim-lazyvim-analysis.md` | 8 de dic. de 2026 | Decisión híbrida y versión de referencia de LazyVim |

## 7. Trazabilidad

| Requisito | Sección de este documento |
|---|---|
| FR1.1, FR1.2, FR1.3, FR1.4 | §1, §2, §3, §4 |
| FR2.1, FR2.2 | §5 |
| NFR1 | §4 y §6 |
| NFR3 (fecha y versiones) | Encabezado y §6 |
| A2 (versiones vigentes a dic. de 2026) | §1 y §6 |
