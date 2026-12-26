# MyMacUninstaller

Aplicación preliminar para Mac con Apple Silicon y macOS 15 o posterior. Mantén la simulación hasta completar [la validación](docs/deliverables/Validacion.md).

## Instalar y actualizar MyMacUninstaller

Cuando haya una versión estable publicada, inicia sesión en GitHub con acceso al repositorio privado y descarga el [DMG de la última versión](https://github.com/samuelvi/my-mac-uninstaller/releases/latest/download/MyMacUninstaller-arm64.dmg). Abre la imagen, arrastra `MyMacUninstaller.app` a Aplicaciones, expulsa la imagen y abre la copia instalada. Las versiones hasta `0.2.0` necesitan esta primera instalación manual.

El DMG no está firmado. La app tiene firma ad hoc, sin notarización de Apple. Gatekeeper puede impedir su apertura. Para verificar una descarga, compara `shasum -a 256 MyMacUninstaller-arm64.dmg` con su entrada en `SHA256SUMS` de la misma [Release](https://github.com/samuelvi/my-mac-uninstaller/releases).

En **Ajustes > MyMacUninstaller**, guarda en el llavero un [token de acceso específico de GitHub](https://github.com/settings/personal-access-tokens/new) limitado a `samuelvi/my-mac-uninstaller`, con **Contents: Read-only**. La sesión del navegador no da acceso a la app. Puedes reemplazar o eliminar el token desde Ajustes.

Usa **MyMacUninstaller > Buscar actualizaciones…** o activa la búsqueda diaria mientras la ventana esté abierta. Sparkle ofrece versiones estables, verifica el catálogo y el ZIP, y solicita confirmación para sustituir la app y reiniciarla. Esta opción es independiente de las actualizaciones de Homebrew. Para reinstalar la misma versión, usa el DMG.

Las compilaciones de prueba siguen disponibles en **Actions > macOS > Artifacts**. Sin clave pública, la búsqueda de actualizaciones queda desactivada. Consulta [configuración y publicación](docs/deliverables/Validacion.md#configurar-sparkle-una-vez).

## Probar en un Mac

1. Usa una cuenta de pruebas aislada, macOS 15 o posterior y Xcode 16.2 o posterior con Swift 6. Abre `MyMacUninstaller.xcodeproj`, elige el esquema MyMacUninstaller y el destino My Mac. Pulsa ⌘R. `Package.swift` solo compila el núcleo.
2. En **Desinstalar**, busca o arrastra una app del inventario. Usa los filtros para ver su origen y el botón Finder para comprobar su ubicación. Si el Mac tiene Homebrew, activa sus consultas para verificar la procedencia. ⌘R recarga el inventario.
3. Pulsa **Desinstalar…** para revisar qué se retirará. La aplicación comienza en simulación. Para probar con datos desechables, marca **Autorizar estos cambios solo esta vez** y confirma. Cancelar descarta la propuesta. El engranaje permite habilitar cambios hasta salir con ⌘Q. Cada operación sigue requiriendo confirmación.
4. En **Más opciones > Historial** puedes restaurar elementos que sigan identificables en la Papelera. No la vacíes durante las pruebas. Si cambian las entradas del recibo después de abrir la confirmación, actualiza el historial y revisa la selección de nuevo. Si aparece «moving» sin destino o macOS impide el acceso, comprueba manualmente la Papelera y la ruta original antes de repetir una operación. La Papelera no es una copia de seguridad.

## Qué puede retirar

El inventario busca `.app` en `/Applications` y `~/Applications` hasta tres niveles. Para aplicaciones sencillas con identificación y firma comprobables, el motor propone mover la aplicación a la Papelera. La preferencia `~/Library/Preferences/<bundle-id>.plist` es opcional, sin marcar por defecto. El motor bloquea aplicaciones del sistema, exclusiones, firmas dudosas y componentes complejos detectados. `SafetyRules.json` protege familias de aplicaciones. Las excepciones `appOnly` exigen el identificador y equipo de firma exactos, conservan las preferencias y siguen sujetas al resto de comprobaciones.

Para un cask que instala una sola app, el nombre sirve para localizar candidatos. Antes de desinstalar, se contrasta la ruta con `brew list --cask` y se comprueba la instalación de origen. Las coincidencias ambiguas se bloquean. Homebrew gestiona la retirada del cask sin `--zap`; sus operaciones no se pueden deshacer desde Historial.

Las cachés, registros y datos de soporte localizados por identificador exacto se conservan. Los contenedores privados y compartidos no se recorren. La vista Residuos solo muestra posibles preferencias no asociadas al inventario. No presupone que sean basura. Ninguna regla actual autoriza limpiar una caché completa. El espacio indicado es una estimación; mover archivos a la Papelera no libera espacio inmediatamente.

## Homebrew y seguridad

Homebrew es opcional. En Ajustes habilita sus consultas y selecciona `/opt/homebrew` o `/usr/local`. La segunda instalación puede necesitar Rosetta. Al detectar Homebrew se exige verificar la procedencia antes de desinstalar apps. No ejecutes como root. El gestor usa el Homebrew local y sus repositorios; utiliza solo instalaciones y taps de confianza. Incluso las consultas y simulaciones pueden descargar metadatos o crear cachés.

- **Paquetes:** muestra instalaciones directas y casks sin app asociada en el inventario. «Actualizar catálogo» ejecuta `brew update`, no instala nuevas versiones de los paquetes. En **Más opciones > Explorar** puedes buscar instalaciones nuevas.
- **Actualizaciones:** al entrar se consulta `brew outdated --greedy --json=v2` para la instalación seleccionada. Usa **Actualizar todo** para todos los elementos compatibles o marca solo algunos y pulsa **Actualizar selección**. Los fijados y los que no tienen una versión de destino verificable quedan fuera. Los casks con actualizador propio se identifican en la lista. Revisa el resumen de cada grupo antes de confirmar.
- **Ejecución:** `brew upgrade` procesa primero las fórmulas y después los casks, con nombres explícitos. Cada grupo exige una simulación vigente. Si cambia el plan o falla un comando, se detienen los grupos restantes y se consulta el inventario. Los elementos pendientes necesitan otra revisión. «Reintentar fallidos» solo incluye fallidos que sigan admitiendo actualización. No existe reversión del lote.
- **Dependencias:** muestra las fórmulas que Homebrew identifica como instaladas solo para otros paquetes. Las posibles huérfanas se revisan de forma individual; antes de retirar una fórmula se comprueban también sus dependientes indirectos.
- **Brewfile:** exporta declaraciones `brew` y `cask`. La importación admite nombres simples entre comillas dobles y comentarios en líneas aparte. Rechaza Ruby, opciones y nombres de terceros con barras. No restaura versiones ni servicios. Revisa las propuestas de fórmulas y casks por separado.
- **Servicios y repositorios:** inspecciona el comando antes de confirmar. Los cambios de Homebrew pueden ejecutar scripts, alterar dependencias o detener servicios. No usan la recuperación de la Papelera.
- **Vulnerabilidades:** pulsa «Analizar ahora». Requiere `brew vulns --json` compatible. Las consultas de Homebrew pueden comunicar identificadores y versiones a OSV y GitHub. CISA KEV es opcional. Los enlaces NVD, GitHub y de fabricantes se abren al pulsarlos. Los casks quedan sin verificar. La sección Parches solo propone coincidencias exactas entre versiones corregidas y catálogo; pueden existir otras soluciones. La gravedad procede del informe de Homebrew. Un análisis sin hallazgos no descarta vulnerabilidades.
- **Programación:** con la ventana activa, comprueba cada hora si corresponde el análisis diario o semanal. No instala automáticamente. Tras una actualización vuelve a consultar vulnerabilidades. Si falla el análisis, verifica el resultado antes de dar el problema por resuelto.

## Arquitectura

Las rutas siguientes parten de `MyMacUninstaller/`. El proyecto de Xcode incluye las carpetas sincronizadas. Swift Package Manager compila solo `Engines/` y sus pruebas.

| Componente | Responsabilidad |
| --- | --- |
| [App](MyMacUninstaller/App/) | Las vistas presentan la selección. `Session` coordina la simulación, la confirmación y el registro en SwiftData. `BrewState` mantiene el estado de Homebrew. |
| [Engines/Inventory](MyMacUninstaller/Engines/Inventory/) | `Catalog` cruza aplicaciones y casks, conserva las rutas ambiguas y separa paquetes y dependencias. |
| [Engines/Updates](MyMacUninstaller/Engines/Updates/) | `UpgradeBatch` agrupa los objetivos de la actualización, comprueba cada simulación y reconcilia el resultado con las versiones instaladas. |
| [Engines/Removal](MyMacUninstaller/Engines/Removal/) | `RemovalScope` limita las rutas. `SafetyEngine` prepara la revisión y `Review` contrasta la selección con una inspección nueva. `Recovery` coordina cada movimiento y `ReceiptJournal` guarda y lee los recibos JSON. |
| [Engines/Homebrew](MyMacUninstaller/Engines/Homebrew/) | `BrewClient` interpreta el inventario, prepara y vuelve a comprobar los planes. Recibe una función para ejecutar comandos. Las pruebas usan respuestas simuladas. |
| [Platform](MyMacUninstaller/Platform/) | Integra el inventario de macOS, las firmas, los procesos, la Papelera, la restauración sin sobrescritura, las consultas externas y las notificaciones. |

El núcleo depende de Foundation. No abre procesos ni hace peticiones de red directamente. Antes de retirar archivos, compara los elementos confirmados con los actuales. Antes de restaurar, contrasta el recibo presentado con el guardado. Las operaciones pueden completarse solo en parte: revisa el estado de cada entrada, incluso si falla la actualización posterior de la interfaz.

## Desarrollo y privacidad

Ejecuta `swift test` desde la carpeta que contiene `Package.swift`. [Tests/Core](Tests/Core/) usa datos simulados. Cada prueba de recuperación crea su propio directorio en `./tmp/` y lo elimina al terminar. Git ignora esa carpeta. El núcleo no requiere dependencias externas. Xcode incorpora [Sparkle](https://sparkle-project.org/documentation/) solo a la app. Para comprobar la aplicación completa en un Mac de prueba, sigue la [validación nativa](docs/deliverables/Validacion.md).

Configuración en UserDefaults, eventos en SwiftData y recibos JSON en `~/Library/Application Support/MyMacUninstaller/Journal`. Los recibos contienen rutas locales. La app carece de servidor propio, telemetría y auxiliar privilegiado. Se distribuye fuera del sandbox. Los permisos, la procedencia de paquetes y el estado de procesos son comprobaciones parciales, no garantías de propiedad exclusiva.

Referencias: [Apple](https://support.apple.com/es-es/102610), [Homebrew](https://docs.brew.sh/Homebrew-Vulnerability-Management), [OSV](https://osv.dev/), [CISA KEV](https://www.cisa.gov/known-exploited-vulnerabilities-catalog).
