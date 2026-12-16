# Informe de análisis — LazyVim frente a la configuración propia de Neovim

- **Fecha del análisis**: 8 de diciembre de 2026.
- **Neovim de referencia**: 0.12 (la versión que exige la configuración analizada: `vim.pack`, `vim.lsp.enable` y `vim._core.ui2`).
- **LazyVim de referencia**: `v16.0.3`, publicada el 8 de diciembre de 2026 (tag `v16.0.3` del repositorio `LazyVim/LazyVim`).
- **Alcance**: decide si conviene adoptar LazyVim como base, mantener la configuración propia o una forma híbrida. No implementa nada: `nvim/` no se modifica.
- **Verificación del documento**: `bash docs/nvim-lazyvim-analysis-check.sh docs/nvim-lazyvim-analysis.md`.

## Contenido

1. [Veredicto de adopción](#1-veredicto-de-adopción)
2. [Matriz por lenguaje](#2-matriz-por-lenguaje)
3. [Mejoras priorizadas](#3-mejoras-priorizadas)
4. [Restricciones, supuestos y trazabilidad](#4-restricciones-supuestos-y-trazabilidad)

## 1. Veredicto de adopción

**Recomendación: híbrida.** Se mantiene la configuración propia y su gestor `vim.pack`, y se incorpora de LazyVim el enfoque por lenguaje —sus extras como plano de obra— en lugar de instalar LazyVim como base. En una frase: **LazyVim se usa como referencia de ingeniería, no como reemplazo de la configuración.**

### 1.1 Qué significa «híbrida» y qué no

Significa que cada pieza que hoy falta (el servidor de Java, el de Rust, los adaptadores de test, el depurador) se agrega a la configuración actual copiando la receta del extra correspondiente de LazyVim, con los mismos plugins que ese extra instala y la misma forma de conectarlos. No significa mezclar `lazy.nvim` con `vim.pack` dentro del mismo árbol: eso no es una opción soportada por ninguno de los dos.

### 1.2 La relación con `vim.pack`, dicha sin rodeos

LazyVim es una distribución sobre `lazy.nvim` (README de LazyVim, `v16.0.3`), y su instalación oficial clona el starter sobre `~/.config/nvim` con un bootstrap propio en `lua/config/lazy.lua` (página de instalación de LazyVim, consultada el 8 de diciembre de 2026). Adoptarla como base no es «agregar un plugin»: es **reemplazar el gestor**. Concretamente, dejarían de aplicar `nvim/lua/vim-pack.lua`, el comando `:PackSync`, el comando `:PackClean` y el lockfile `nvim/nvim-pack-lock.json`, y el arranque pasaría a depender de `lazy.nvim` y su propio lockfile.

La restricción C5 prohíbe **asumir** esa migración: la recomendación de este informe no la asume. El compromiso es el contrario: se mantiene `vim.pack` y se cierra la brecha de lenguajes con plugins sueltos, que `vim.pack` ya sabe instalar. Si en el futuro se quisiera adoptar LazyVim de verdad, eso sería un proyecto aparte, con decisión explícita y con las 13 suites de humo re-escritas; este informe deja ese costo dimensionado en §1.4 para que la decisión se tome con números, no con entusiasmo.

### 1.3 Por qué híbrida y no las otras dos opciones, en términos del trabajo diario

- **Adoptar LazyVim como base** resolvería Java y Rust de un golpe, pero cobra el precio en lo que hoy sí funciona y se usa todos los días: el flujo de base de datos con `nvim-sybase`, la guarda de buffers y las 13 suites. Cambiar de gestor obliga a re-cablear el plugin de base de datos a specs de `lazy.nvim` y a reescribir el arnés de pruebas; el riesgo se paga en el trabajo diario, no en la teoría.
- **Mantener la configuración tal cual, sin copiar nada**, deja el problema intacto: Java sigue sin servidor, Rust arranca sin servidor y cada lenguaje nuevo vuelve a costar lo mismo. Es la opción que la intención descarta con evidencia: configurar Java a mano no funcionó.
- **Híbrida** toma lo único que LazyVim tiene y la configuración no —extras oficiales por lenguaje, ya resueltos y mantenidos— sin tocar lo que la configuración tiene y LazyVim no: el flujo Sybase, `pack-clean`, la guarda de buffers y las suites.

El flujo diario manda: editar TypeScript, Go y Python ya está cubierto y no gana nada con migrar; Java está bloqueado; Rust está por empezar; la base de datos se usa a diario y no tiene equivalente en LazyVim. La opción que mejora el trabajo diario sin degradar lo que ya funciona es la híbrida.

### 1.4 Riesgos de adoptar LazyVim como base

| Riesgo                                                                                                                                                         | Impacto concreto en el trabajo diario                                                                                                                                                                                                 |
| -------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Se pierden `:PackSync`, `:PackClean` y el lockfile propio                                                                                                      | Actualizaciones y limpieza de plugins pasan a depender de otra herramienta; el aviso de «pin movido» al arrancar desaparece. Los dos residuos actuales del lockfile (`vim-test`, rose-pine) dejarían de ser el problema menor que son |
| Las 13 suites de humo usan dobles en `package.loaded` y arrancan con `-u NORC`                                                                                 | Cambia el punto de carga de cada plugin: hay que reescribir 2143 líneas de pruebas o quedarse sin red de seguridad (contradice C3)                                                                                                    |
| `nvim-sybase`, `nvim/lua/config/db_exec.lua`, `nvim/after/ftplugin/sql.lua`, el gate de `nvim/plugin/blink.lua` y el componente de lualine son cableado propio | Hay que re-expresarlos como specs de `lazy.nvim`. Si algo falla, el flujo de base de datos —el de uso más diario— se cae (contradice C1)                                                                                              |
| La UI usa `vim._core.ui2`, experimental                                                                                                                        | LazyVim trae su propia UI basada en Snacks (por ejemplo `Snacks.picker` en su configuración LSP); la capa de `nvim/lua/config/ui.lua` no se traslada, se reescribe                                                                    |
| LazyVim define sus propios keymaps por defecto (`gd`, `gr`, `K`, grupos `<leader>…`)                                                                           | Conflicto con los 83 keymaps propios; la memoria muscular del día a día se rompe hasta reaprender                                                                                                                                     |
| Windows y macOS tienen que quedar iguales (C2)                                                                                                                 | Un cambio de gestor se valida dos veces, en dos equipos, con dos toolchains de base de datos                                                                                                                                          |
| LazyVim exige Neovim >= 0.11.2 con LuaJIT                                                                                                                      | No es un bloqueo (0.12 lo cumple), pero fija un piso que hoy la configuración no tiene declarado                                                                                                                                      |

### 1.5 Riesgos de no adoptar LazyVim

| Riesgo                                                                 | Impacto concreto en el trabajo diario                                                                                                                              |
| ---------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Cada lenguaje nuevo cuesta lo mismo que costó Java                     | Rust repetiría el fracaso de Java: se empieza sin servidor y sin red                                                                                               |
| La capa LSP propia (16 servidores en `nvim/lsp/`) no instala nada sola | El inventario de herramientas se desalinea otra vez: `nvim/plugin/mason.lua` ya instala 18 paquetes mientras `nvim/dependencies.tsv` declara 27                    |
| Las correcciones upstream no llegan                                    | LazyVim `v16.0.3` es, entre otras cosas, un arreglo de LSP para la API de URI nueva de Neovim; mantener a mano significa descubrir y aplicar eso por cuenta propia |
| El desorden acumulado sigue creciendo                                  | Es el disparador declarado de la intención: cada cambio nuevo cuesta más que el anterior                                                                           |
| La deuda de pruebas se profundiza                                      | Una suite que se auto-omite y no corre en CI no puede servir de línea base para medir nada                                                                         |

### 1.6 Qué pasa con las piezas propias que LazyVim no tiene

| Pieza propia                                                                  | Qué hace                                                               | En la opción híbrida                                               | En una eventual adopción total                                           |
| ----------------------------------------------------------------------------- | ---------------------------------------------------------------------- | ------------------------------------------------------------------ | ------------------------------------------------------------------------ |
| `nvim-sybase` + `nvim/lua/config/db_exec.lua` + `nvim/after/ftplugin/sql.lua` | Ejecución de SQL fuera de DBUI, picker de conexiones, `b:db` de sesión | Queda intacta; ninguna mejora de §3 la toca (C1)                   | Portable como spec + módulo, pero es trabajo manual y el de mayor riesgo |
| `nvim/lua/pack-clean.lua`                                                     | Limpieza con lista blanca dentro de los roots de `vim.pack`            | Queda intacto; sigue siendo la herramienta de higiene del lockfile | Se vuelve innecesario: `lazy.nvim` limpia por su cuenta                  |
| `nvim/lua/config/buffers.lua`                                                 | Guarda aditiva de visibilidad de buffers                               | Queda intacta                                                      | Portable tal cual: no depende del gestor                                 |
| `nvim/lua/config/formatter_chains.lua`                                        | Selección de cadena de formateo verificable sin plugins                | Queda intacta                                                      | Portable; es la pieza que permite probar sin instalar nada               |
| `nvim/lua/tests/` (13 suites)                                                 | Contratos de editor verificables en headless                           | Quedan intactas y verdes (C3)                                      | Reescritura del arnés de carga                                           |
| `:TSInstallConfigured` / `:TSUpdateConfigured`                                | Instalación de parsers alineada al manifiesto                          | Quedan intactos                                                    | Se reemplaza por el mecanismo de Treesitter de LazyVim                   |

## 2. Matriz por lenguaje

Piezas que se comparan en los cinco casos: servidor LSP, formateador, ejecutor de tests y depurador. La columna «Cobertura» responde a FR2.4: **extra oficial**, **plugin del ecosistema** o **no lo cubre**. Todos los extras de LazyVim se activan con `:LazyExtras` (documentación de extras, `v16.0.3`).

| Lenguaje       | Piezas que necesita                                                | Qué hay hoy en la configuración                                                                                                                                           | Qué aporta LazyVim                                                                                                                                                                       | Brecha                                                     | Cobertura de LazyVim                                           |
| -------------- | ------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------- | -------------------------------------------------------------- |
| **TypeScript** | LSP, formateador (prettier/dprint), ejecutor de tests, depurador   | `nvim/lsp/tsgo.lua`, `nvim/lsp/eslint.lua` y `nvim/lsp/dprint.lua`; prettier y dprint por `nvim/plugin/conform.lua`; sin depurador y sin adaptador de tests de JavaScript | Extra oficial `lang.typescript`: elige el servidor (`vtsls` por defecto, o `tsgo`/`tsc`), instala `js-debug-adapter` con Mason y configura dap                                           | Adaptador de tests y depurador                             | Extra oficial                                                  |
| **Java**       | LSP `jdtls`, formateador, ejecutor de tests, depurador             | Solo `palantir-java-format` en `nvim/plugin/conform.lua` y el parser `java` en `nvim/plugin/treesitter.lua`; **ningún servidor** en `nvim/lsp/`                           | Extra oficial `lang.java`: `jdtls` instalado por Mason, `nvim-jdtls` para adjuntarlo, `java-debug-adapter` + `java-test` para depurar y correr tests, parser `java`                      | 3 de 4 piezas (LSP, tests, depurador); el formateo ya está | Extra oficial                                                  |
| **Go**         | LSP `gopls`, formateador, ejecutor de tests, depurador             | Completo salvo depurador: `nvim/lsp/gopls.lua`, cadena goimports/golines en `nvim/plugin/conform.lua`, `neotest-golang` en `nvim/lua/config/testing.lua`                  | Extra oficial `lang.go`: `gopls` con ajustes, goimports/gofumpt/gomodifytags/impl/golangci-lint/delve por Mason, `nvim-dap-go` y adaptador `neotest-golang`                              | Solo el depurador                                          | Extra oficial                                                  |
| **Python**     | LSP (`ty`/ruff/pyright), formateador, ejecutor de tests, depurador | `nvim/lsp/ty.lua` y ruff por `nvim/plugin/conform.lua`; sin adaptador de tests y sin depurador                                                                            | Extra oficial `lang.python`: ruff como LSP y `pyright`/`basedpyright` según opción, `neotest-python`, `nvim-dap-python` y `venv-selector`                                                | Tests, depurador y selección de entorno virtual            | Extra oficial                                                  |
| **Rust**       | LSP `rust-analyzer`, formateador, ejecutor de tests, depurador     | `conform` con `lsp_format = 'prefer'` en `nvim/plugin/conform.lua` —preferencia sin servidor al que preferir— y el parser `rust`; sin servidor, tests ni depurador        | Extra oficial `lang.rust`: `crates.nvim` para Cargo.toml, `rustaceanvim` como dueño de `rust-analyzer` (clippy, macros, `:RustLsp`), `codelldb` opcional y adaptador de neotest opcional | Prácticamente todo el soporte de lenguaje                  | Extra oficial, sobre un plugin del ecosistema (`rustaceanvim`) |

**Cómo leer la matriz**: los cinco lenguajes están cubiertos por un extra oficial; ninguno queda sin cobertura. La diferencia no está en lo que LazyVim ofrece, sino en lo que falta de este lado: Java y Rust están en cero, Go y TypeScript están completos salvo depuración, y Python está a mitad de camino. El flujo de base de datos (SQL y `nvim-sybase`) queda fuera de esta comparación por estar fuera de alcance, y no tiene equivalente en LazyVim.

### 2.1 Java en detalle (FR2.2)

**Por qué la configuración actual no lo levanta.** `nvim/lsp/` tiene 16 servidores y ninguno es `jdtls`: la lista cubre Go, TypeScript, Python, SQL, Lua, Bash, Markdown, CSS/HTML, JSON/YAML, Docker y CloudFormation, pero no Java. Lo único que existe del lenguaje es el formateador `palantir-java-format` en `nvim/plugin/conform.lua` y el parser `java`. Sin servidor no hay diagnósticos, ni ir a la definición, ni referencias, ni rename, ni acciones de código, ni tests desde el editor: `conform` formatea, y eso es todo. `nvim/plugin/mason.lua` instala 18 paquetes y ninguno aporta el servidor, así que no hay un camino alternativo por herramientas.

**Qué piezas hacen que el extra de LazyVim funcione.** El extra `lang.java` (documentación y fuente `lua/lazyvim/plugins/extras/lang/java.lua`, `v16.0.3`) combina cinco cosas, y todas son necesarias:

1. **`nvim-treesitter`** con el parser `java`, para resaltado y textobjects.
2. **`nvim-lspconfig`** con `servers.jdtls = {}`, que hace que Mason instale `jdtls` automáticamente, más un `setup.jdtls` que devuelve `true` para que lspconfig **no** lo arranque y no haya dos clientes.
3. **`nvim-jdtls`** como dueño del arranque: adjunta por `FileType java`, calcula el `root_dir` con los marcadores del servidor (`build.gradle`, `pom.xml`, `settings.gradle`, `build.xml`), y guarda configuración y workspace por proyecto en `stdpath('cache')`.
4. **`mason.nvim`** con `java-debug-adapter` y `java-test`, cuyos JAR se pasan a `jdtls` como `init_options.bundles`; recién con ellos funcionan correr un test y depurar.
5. **`which-key`** para los atajos que aporta `nvim-jdtls`: organizar imports, extraer variable/constante/método, ir a la super-implementación.

Además, el extra usa el `lombok.jar` que instala Mason cuando `mason.nvim` está presente, y deja la configuración de «adjuntar a un proceso remoto» como opcional, solo si `nvim-dap` está instalado.

**Qué replicar del lado propio.** Un archivo nuevo en `nvim/lsp/` con la configuración de `jdtls` alcanza para diagnósticos, navegación y rename (es exactamente el mecanismo que ya usa la configuración con `vim.lsp.enable`). Para tener tests y depuración hace falta, además, el plugin `nvim-jdtls` y los dos paquetes de Mason. La diferencia de esfuerzo entre «Java que compila y se navega» y «Java que además corre tests y depura» es la que separa la mejora 1 de la mejora 2 en §3.

### 2.2 Rust en detalle (FR2.3)

**Qué falta hoy.** No hay `rust_analyzer` configurado: `nvim/lsp/` no tiene archivo de Rust. `conform` declara `lsp_format = 'prefer'` en `nvim/plugin/conform.lua`, una preferencia que hoy no tiene servidor al que aplicarse, de modo que el formateo de Rust queda a merced de lo que haya en el `PATH`. No hay adaptador de tests ni depurador. El parser `rust` existe, así que el resaltado funciona y el resto no.

**Qué resuelve el extra, y con qué.** El extra `lang.rust` (documentación y fuente `lua/lazyvim/plugins/extras/lang/rust.lua`, `v16.0.3`) apuesta por `rustaceanvim` como dueño del servidor, y por eso **desactiva explícitamente** `rust_analyzer` en `nvim-lspconfig` (`rust_analyzer = { enabled = false }`): si se dejaran los dos, habría dos clientes sobre el mismo buffer. `rustaceanvim` aporta el arranque de `rust-analyzer`, diagnósticos con clippy al guardar, soporte de macros procedurales, y `:RustLsp` para acciones de código y para listar objetivos depurables. `crates.nvim` agrega completado y acciones sobre `Cargo.toml`; Treesitter suma `rust` y `ron`; Mason instala `codelldb` si está habilitado; y el adaptador `rustaceanvim.neotest` conecta los tests con neotest.

**Qué replicar del lado propio.** Dos caminos, con esfuerzos distintos. El barato es un archivo nuevo en `nvim/lsp/` para `rust-analyzer`: con eso hay diagnósticos, navegación y formateo por LSP —y `lsp_format = 'prefer'` pasa a tener sentido—. El completo agrega `rustaceanvim`, `crates.nvim`, `codelldb` y el adaptador de neotest, que es lo que da clippy en la UI, acciones de código y tests. La mejora 3 de §3 toma el camino completo porque Rust está por empezar y arrancar a mitad de camino es exactamente el costo que este informe quiere evitar.

## 3. Mejoras priorizadas

**Criterio de orden (FR3.3)**: impacto en el uso diario = frecuencia con la que la capacidad interviene en el trabajo de todos los días, ponderada por si su ausencia bloquea la tarea (A1). Primero lo que bloquea y se usa a diario; al final lo que se usa de vez en cuando.

**Escala de esfuerzo**: **S** = menos de una hora; **M** = entre una hora y media jornada; **L** = más de una jornada.

Las seis mejoras son independientes entre sí (FR3.2): ninguna exige cambiar de gestor de plugins, reescribir módulos existentes ni tocar `nvim/lua/vim-pack.lua`. Cada una agrega archivos nuevos o edita un archivo existente de forma localizada.

### Mejora 1 — Cobertura LSP de Java con `jdtls`

- **Qué es**: agregar `jdtls` como servidor de Java, con su archivo de configuración en `nvim/lsp/`, y dejar que `vim.lsp.enable` lo levante como a los otros 16.
- **Problema que resuelve**: hoy Java no tiene diagnósticos, ni navegación, ni rename, ni acciones de código; es el caso que ya falló y el que disparó este análisis.
- **Dónde se aplica**: un archivo nuevo en `nvim/lsp/`; opcionalmente una fila de `jdtls` en `nvim/dependencies.tsv` para que el validador de dependencias lo vea.
- **Esfuerzo**: M (instalación del servidor y ajuste de `root_dir` para Maven/Gradle).
- **Impacto diario**: alto — desbloquea el trabajo en Java que hoy se hace fuera del editor.
- **Plataforma**: macOS y Windows.
- **Independiente**: sí.

### Mejora 2 — Java completo: `nvim-jdtls` con tests y depuración

- **Qué es**: sumar `nvim-jdtls` y los paquetes de Mason `java-debug-adapter` y `java-test`, para correr tests y depurar desde el editor con los bundles de `jdtls`.
- **Problema que resuelve**: incluso con el servidor andando, sin esos bundles no se puede correr un test ni adjuntar el depurador; el extra de LazyVim existe justamente por esto.
- **Dónde se aplica**: un archivo nuevo de spec en `nvim/plugin/`; `nvim/plugin/mason.lua` para los dos paquetes; `nvim/lsp/` para el arranque.
- **Esfuerzo**: M (el cableado de bundles y de `root_dir` es la parte delicada).
- **Impacto diario**: alto para quien trabaja en Java a diario; es la diferencia entre «editar Java» y «trabajar en Java».
- **Plataforma**: macOS y Windows.
- **Independiente**: sí, aunque se apoya en la mejora 1.

### Mejora 3 — Cobertura de Rust con `rustaceanvim`

- **Qué es**: adoptar `rustaceanvim` como dueño de `rust-analyzer`, con `crates.nvim` para Cargo.toml y `codelldb` para depuración.
- **Problema que resuelve**: Rust entra sin servidor, sin clippy y sin tests; `lsp_format = 'prefer'` no tiene a quién preferir.
- **Dónde se aplica**: un archivo nuevo de spec en `nvim/plugin/`; `nvim/plugin/treesitter.lua` para los parsers `rust` y `ron`; `nvim/plugin/mason.lua` para `codelldb`; `nvim/lua/config/testing.lua` para el adaptador.
- **Esfuerzo**: M.
- **Impacto diario**: alto en cuanto Rust empiece; nulo hasta entonces, pero el costo de entrar a mitad de camino es el que ya se pagó con Java.
- **Plataforma**: macOS y Windows.
- **Independiente**: sí.

### Mejora 4 — Un registro único de servidores LSP que además instala

- **Qué es**: replicar el patrón que LazyVim usa en su configuración LSP (fuente `lua/lazyvim/plugins/lsp/init.lua`, `v16.0.3`): una tabla `servers` donde cada servidor declara sus opciones y, con `mason-lspconfig`, se instala solo; el arranque sigue siendo `vim.lsp.config` + `vim.lsp.enable`, que es lo que Neovim 0.12 ya ofrece y la configuración ya usa.
- **Problema que resuelve**: hoy el servidor se declara en `nvim/lsp/` y la herramienta en `nvim/plugin/mason.lua` o en `nvim/dependencies.tsv`, y los tres inventarios ya se contradicen (`terraform-ls` instalado sin configuración, `gopls` declarado externo a Mason).
- **Dónde se aplica**: `nvim/lua/lsp.lua` (carga y registro) y `nvim/plugin/mason.lua` (instalación); los archivos de `nvim/lsp/` se mantienen.
- **Esfuerzo**: M.
- **Impacto diario**: medio — no agrega una capacidad nueva, pero elimina la causa por la que cada lenguaje nuevo se olvida de una pieza.
- **Plataforma**: macOS y Windows.
- **Independiente**: sí.

### Mejora 5 — Neotest con un adaptador por lenguaje

- **Qué es**: sumar los adaptadores que el extra `test.core` y los extras de lenguaje usan —`neotest-python` para Python, `rustaceanvim.neotest` para Rust, y el caso de Java vía `java-test`— a la configuración de neotest que hoy solo conoce Go.
- **Problema que resuelve**: `nvim/lua/config/testing.lua` tiene un solo adaptador; en Python y Rust no se puede correr un test desde el editor.
- **Dónde se aplica**: `nvim/lua/config/testing.lua` y los specs de cada lenguaje en `nvim/plugin/`.
- **Esfuerzo**: M (depende de que existan los lenguajes de las mejoras 2 y 3).
- **Impacto diario**: medio-alto — correr tests es parte del día, pero solo en los lenguajes que se estén tocando.
- **Plataforma**: macOS y Windows.
- **Independiente**: sí.

### Mejora 6 — Depuración con `nvim-dap` y adaptadores

- **Qué es**: el stack que LazyVim trae en `dap.core` (`v16.0.3`): `nvim-dap` + `nvim-dap-ui` + virtual text, con `mason-nvim-dap` para instalar adaptadores y los que cada lenguaje pide (`js-debug-adapter`, `delve`, `codelldb`, `java-debug-adapter`).
- **Problema que resuelve**: hoy no hay depurador para ningún lenguaje; se depura fuera del editor.
- **Dónde se aplica**: un archivo nuevo de spec en `nvim/plugin/`.
- **Esfuerzo**: M para el stack, L si se cablean los cuatro lenguajes de una vez.
- **Impacto diario**: medio — se depura menos seguido que se edita o se corren tests, y varias tareas se resuelven sin depurador.
- **Plataforma**: macOS y Windows.
- **Independiente**: sí.

### Resumen de la priorización

| Orden | Mejora                                   | Esfuerzo | Impacto diario         | Plataforma      |
| ----- | ---------------------------------------- | -------- | ---------------------- | --------------- |
| 1     | LSP de Java con `jdtls`                  | M        | Alto                   | macOS y Windows |
| 2     | Java completo con tests y depuración     | M        | Alto                   | macOS y Windows |
| 3     | Rust con `rustaceanvim`                  | M        | Alto (al empezar Rust) | macOS y Windows |
| 4     | Registro único de servidores que instala | M        | Medio                  | macOS y Windows |
| 5     | Neotest con adaptador por lenguaje       | M        | Medio-alto             | macOS y Windows |
| 6     | Depuración con `nvim-dap`                | M–L      | Medio                  | macOS y Windows |

## 4. Restricciones, supuestos y trazabilidad

### 4.1 Restricciones respetadas

- **C1 — Sybase y flujo de base de datos intactos**: ninguna mejora toca `nvim/plugin/database.lua`, `nvim/lua/config/db_exec.lua`, `nvim/after/ftplugin/sql.lua`, el gate de `nvim/plugin/blink.lua` ni el componente de lualine en `nvim/plugin/editor.lua`. Tampoco se recomienda reemplazar `nvim-sybase`: ningún extra de LazyVim cubre ese flujo.
- **C2 — Windows igual que macOS**: las seis mejoras se apoyan en Mason y en plugins multiplataforma, y se declaran para ambos sistemas en §3. El flujo de base de datos no se modifica, así que la paridad actual se conserva.
- **C3 — 13 suites y `stylua` intactos**: ninguna mejora borra ni reescribe suites; las que cubren LSP y formateo (`formatter_chains_smoke`, `go_formatting_smoke`, `no_formatter_warning_smoke`) siguen aplicando porque `nvim/lua/config/formatter_chains.lua` y `nvim/plugin/conform.lua` no se tocan. `nvim/stylua.toml` queda igual.
- **C4 — Nada implementado**: este informe no modifica `nvim/`; los únicos archivos nuevos son este documento y su verificador, ambos bajo `docs/`.
- **C5 — Ninguna migración asumida**: la recomendación mantiene `vim.pack`; la sustitución por `lazy.nvim` queda descrita como decisión futura explícita y con costo dimensionado (§1.2 y §1.4), nunca como parte de las mejoras.
- **C6 — Español**: el documento y el verificador están escritos en español.

### 4.2 Supuestos

- **S1**: este análisis evalúa LazyVim `v16.0.3` con sus extras oficiales, no con configuraciones de terceros (A2).
- **S2**: «impacto diario» mide frecuencia y bloqueo de la tarea, no rendimiento (A1).
- **S3**: Rust se evalúa con el mismo detalle que los otros lenguajes aunque su adopción real sea posterior (A3).
- **S4**: los datos de la configuración propia provienen de la base de conocimiento del código y del escaneo de `developer-scan.md` de este intent, no de un re-escaneo del repositorio.

### 4.3 Fuentes y versiones (NFR1)

| Fuente                                                                                                   | Versión o fecha                       | Para qué se usó                                                                                                            |
| -------------------------------------------------------------------------------------------------------- | ------------------------------------- | -------------------------------------------------------------------------------------------------------------------------- |
| README de LazyVim, `https://github.com/LazyVim/LazyVim/blob/v16.0.3/README.md`                           | tag `v16.0.3`                         | Base `lazy.nvim`; requisito Neovim >= 0.11.2 con LuaJIT; estructura `lua/plugins/`                                         |
| Página de instalación, `https://www.lazyvim.org/installation`                                            | consultada el 8 de diciembre de 2026  | Starter, bootstrap en `lua/config/lazy.lua`, respaldo de la configuración previa                                           |
| Release `v16.0.3` (`https://api.github.com/repos/LazyVim/LazyVim/releases/latest`)                       | publicada el 8 de diciembre de 2026   | Versión vigente citada; incluye un arreglo de LSP para la API de URI nueva de Neovim                                       |
| Extra Java: `https://www.lazyvim.org/extras/lang/java` y `lua/lazyvim/plugins/extras/lang/java.lua`      | `v16.0.3`                             | Plugins del extra y su función (Mason, lspconfig, `nvim-jdtls`, bundles, which-key, dap opcional)                          |
| Extra Rust: `https://www.lazyvim.org/extras/lang/rust` y `lua/lazyvim/plugins/extras/lang/rust.lua`      | `v16.0.3`                             | `crates.nvim`, Treesitter, `rustaceanvim`, desactivación de `rust_analyzer` en lspconfig, `codelldb`, adaptador de neotest |
| Extras Go, Python y TypeScript: `https://www.lazyvim.org/extras/lang/go`, `.../python`, `.../typescript` | consultados el 8 de diciembre de 2026 | Plugins y opciones de cada extra                                                                                           |
| Núcleo LSP: `lua/lazyvim/plugins/lsp/init.lua`                                                           | `v16.0.3`                             | Tabla `servers`, instalación vía `mason-lspconfig`, `vim.lsp.config` + `vim.lsp.enable`, keymaps por defecto               |
| Extra de tests: `lua/lazyvim/plugins/extras/test/core.lua`                                               | `v16.0.3`                             | `neotest` con adaptadores vacíos por defecto, que cada extra de lenguaje completa                                          |
| Extra de depuración: `lua/lazyvim/plugins/extras/dap/core.lua`                                           | `v16.0.3`                             | `nvim-dap`, `nvim-dap-ui`, virtual text, `mason-nvim-dap`                                                                  |

**Lo que no se pudo verificar y por eso no se afirma**:

- **V1**: LazyVim no documenta el comportamiento del extra de Java en Windows. La paridad se declara como diseño de las mejoras, no como hecho verificado del extra.
- **V2**: no hay afirmación en la documentación de LazyVim sobre qué versiones de JDK funcionan con `java-test`. La experiencia con Java 25 que motivó la intención no es una fuente documental.
- **V3**: no se midió el impacto del extra de Java en el tiempo de arranque ni en memoria.
- **V4**: la documentación de LazyVim no afirma compatibilidad explícita con Neovim 0.12; solo se verifica que 0.12 cumple el mínimo declarado (>= 0.11.2).

Nada de lo anterior se usa como argumento de la recomendación: la recomendación se sostiene con las piezas documentadas y con el costo de migración, no con las afirmaciones pendientes.

### 4.4 Trazabilidad (NFR2)

Cada requisito de `requirements.md` se rastrea a la sección que lo satisface. Los datos de la configuración propia provienen de la intención aprobada y de la base de conocimiento del código (`architecture.md`, `component-inventory.md`, `code-quality-assessment.md`, `code-structure.md`) y del escaneo de `developer-scan.md`.

| Requisito                                       | Dónde se cumple                                                 |
| ----------------------------------------------- | --------------------------------------------------------------- |
| FR1.1 — recomendación explícita                 | §1, párrafo inicial: híbrida                                    |
| FR1.2 — justificación por flujo diario          | §1.3                                                            |
| FR1.3 — riesgos de adoptar y de no adoptar      | §1.4 y §1.5                                                     |
| FR1.4 — piezas propias                          | §1.6                                                            |
| FR2.1 — matriz por lenguaje                     | §2                                                              |
| FR2.2 — Java en detalle                         | §2.1                                                            |
| FR2.3 — Rust en detalle                         | §2.2                                                            |
| FR2.4 — tipo de cobertura por lenguaje          | §2, columna «Cobertura de LazyVim»                              |
| FR3.1 — qué, problema, dónde, esfuerzo, impacto | §3, campos de cada mejora                                       |
| FR3.2 — mejoras independientes                  | §3, introducción y campo «Independiente»                        |
| FR3.3 — orden por impacto                       | §3, criterio de orden y resumen                                 |
| NFR1 — fuentes y versiones                      | §4.3, con la lista de lo no verificado                          |
| NFR2 — trazabilidad                             | esta tabla y §4.3                                               |
| NFR3 — fecha y versiones de referencia          | encabezado y §4.3                                               |
| NFR4 — plataforma por mejora                    | §3, campo «Plataforma»                                          |
| NFR5 — un solo documento, de corrido            | todo el informe; el veredicto en §1 no exige abrir otra sección |
| C1 — Sybase intacto                             | §1.6 y §4.1                                                     |
| C2 — Windows igual que macOS                    | §4.1 y campo «Plataforma» de §3                                 |
| C3 — suites y `stylua`                          | §4.1                                                            |
| C4 — nada implementado                          | §4.1                                                            |
| C5 — sin migración asumida                      | §1.2, §1.4 y §4.1                                               |
| C6 — español                                    | todo el documento                                               |
