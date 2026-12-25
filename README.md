# MyMacUninstaller

Aplicación preliminar para Mac con Apple Silicon y macOS 15 o posterior. Mantén la simulación hasta completar [la validación](docs/deliverables/Validacion.md).

## Descargar una compilación

En GitHub, abre **Actions > macOS**, selecciona una ejecución correcta de `main` y descarga el artefacto de **Artifacts**. Descomprime la descarga. Abre el DMG y arrastra `MyMacUninstaller.app` a Aplicaciones, o descomprime el ZIP de la app. Ambos contienen la misma compilación. Para comprobar los archivos, ejecuta `shasum -a 256 -c SHA256SUMS` desde la carpeta descomprimida.

La app de Actions lleva firma ad hoc para pruebas internas. Apple no la ha notarizado y Gatekeeper puede impedir su apertura. Consulta [versionado y distribución](docs/deliverables/Validacion.md#versionado-y-github-actions) para generar una versión con Developer ID.

## Probar en un Mac

1. Usa una cuenta de pruebas aislada, macOS 15 o posterior y Xcode 16.2 o posterior con Swift 6. Abre `MyMacUninstaller.xcodeproj`, elige el esquema MyMacUninstaller y el destino My Mac. Pulsa ⌘R. `Package.swift` solo compila el núcleo.
2. En Aplicaciones, busca o arrastra una app del inventario. Revisa las rutas, el tamaño estimado y los bloqueos. Usa el botón de carpeta para comprobar cada elemento en Finder. ⌘R actualiza el inventario dentro de la app.
3. La aplicación comienza en simulación. Para ensayos con datos desechables, activa «Permitir cambios hasta salir» en Ajustes. Revisa y confirma cada propuesta por separado. Desactiva los cambios al terminar. Cerrar la ventana puede dejar la app activa; sal con ⌘Q.
4. En Historial puedes restaurar elementos que sigan identificables en la Papelera. No la vacíes durante las pruebas. Si cambian las entradas del recibo después de abrir la confirmación, actualiza el historial y revisa la selección de nuevo. Si aparece «moving» sin destino o macOS impide el acceso, comprueba manualmente la Papelera y la ruta original antes de repetir una operación. La Papelera no es una copia de seguridad.

## Qué puede retirar

El inventario busca `.app` en `/Applications` y `~/Applications` hasta tres niveles. Para aplicaciones sencillas con identificación y firma comprobables, el motor propone mover la aplicación a la Papelera. La preferencia `~/Library/Preferences/<bundle-id>.plist` es opcional, sin marcar por defecto. El motor bloquea aplicaciones del sistema, exclusiones, firmas dudosas, componentes complejos detectados y familias incluidas en `SafetyRules.json`. Para aplicaciones gestionadas, usa el gestor o las instrucciones del fabricante.

Las cachés, registros y datos de soporte localizados por identificador exacto se conservan. Los contenedores privados y compartidos no se recorren. La vista Residuos solo muestra posibles preferencias no asociadas al inventario. No presupone que sean basura. Ninguna regla actual autoriza limpiar una caché completa. El espacio indicado es una estimación; mover archivos a la Papelera no libera espacio inmediatamente.

## Homebrew y seguridad

Homebrew es opcional. En Ajustes habilita sus consultas y selecciona `/opt/homebrew` o `/usr/local`. La segunda instalación puede necesitar Rosetta. Al detectar Homebrew se exige verificar la procedencia antes de desinstalar apps. No ejecutes como root. El gestor usa el Homebrew local y sus repositorios; utiliza solo instalaciones y taps de confianza. Incluso las consultas y simulaciones pueden descargar metadatos o crear cachés.

- **Instalados y Explorar:** revisa origen, versiones, dependencias, fijación y cambios previstos. Hay selección múltiple por tipo. `brew update` actualiza el gestor y su catálogo. Actualizar paquetes usa `brew upgrade`. Instalar, actualizar y desinstalar requieren simulación compatible. Un error de permisos detiene la operación; la aplicación no solicita contraseñas.
- **Brewfile:** exporta declaraciones `brew` y `cask`. La importación admite nombres simples entre comillas dobles y comentarios en líneas aparte. Rechaza Ruby, opciones y nombres de terceros con barras. No restaura versiones ni servicios. Revisa las propuestas de fórmulas y casks por separado.
- **Servicios y repositorios:** inspecciona el comando antes de confirmar. Los cambios de Homebrew pueden ejecutar scripts, alterar dependencias o detener servicios. No usan la recuperación de la Papelera.
- **Vulnerabilidades:** pulsa «Analizar ahora». Requiere `brew vulns --json` compatible. Las consultas de Homebrew pueden comunicar identificadores y versiones a OSV y GitHub. CISA KEV es opcional. Los enlaces NVD, GitHub y de fabricantes se abren al pulsarlos. Los casks quedan sin verificar. La sección Parches solo propone coincidencias exactas entre versiones corregidas y catálogo; pueden existir otras soluciones. La gravedad procede del informe de Homebrew. Un análisis sin hallazgos no descarta vulnerabilidades.
- **Programación:** con la ventana activa, comprueba cada hora si corresponde el análisis diario o semanal. No instala automáticamente. Tras una actualización vuelve a consultar vulnerabilidades. Si falla el análisis, verifica el resultado antes de dar el problema por resuelto.

## Arquitectura

Las rutas siguientes parten de `MyMacUninstaller/`. El proyecto de Xcode incluye las carpetas sincronizadas. Swift Package Manager compila solo `Engines/` y sus pruebas.

| Componente | Responsabilidad |
| --- | --- |
| [App](MyMacUninstaller/App/) | Las vistas presentan la selección. `Session` coordina la simulación, la confirmación y el registro en SwiftData. `BrewState` mantiene el estado de Homebrew. |
| [Engines/Removal](MyMacUninstaller/Engines/Removal/) | `RemovalScope` limita las rutas. `SafetyEngine` prepara la revisión y `Review` contrasta la selección con una inspección nueva. `Recovery` coordina cada movimiento y `ReceiptJournal` guarda y lee los recibos JSON. |
| [Engines/Homebrew](MyMacUninstaller/Engines/Homebrew/) | `BrewClient` interpreta el inventario, prepara y vuelve a comprobar los planes. Recibe una función para ejecutar comandos. Las pruebas usan respuestas simuladas. |
| [Platform](MyMacUninstaller/Platform/) | Integra el inventario de macOS, las firmas, los procesos, la Papelera, la restauración sin sobrescritura, las consultas externas y las notificaciones. |

El núcleo depende de Foundation. No abre procesos ni hace peticiones de red directamente. Antes de retirar archivos, compara los elementos confirmados con los actuales. Antes de restaurar, contrasta el recibo presentado con el guardado. Las operaciones pueden completarse solo en parte: revisa el estado de cada entrada, incluso si falla la actualización posterior de la interfaz.

## Desarrollo y privacidad

Ejecuta `swift test` desde la carpeta que contiene `Package.swift`. [Tests/Core](Tests/Core/) usa datos simulados. Cada prueba de recuperación crea su propio directorio en `./tmp/` y lo elimina al terminar. Git ignora esa carpeta. No se requieren dependencias externas de Swift. Los iconos ya están incluidos. Para comprobar la aplicación completa en un Mac de prueba, sigue la [validación nativa](docs/deliverables/Validacion.md).

Configuración en UserDefaults, eventos en SwiftData y recibos JSON en `~/Library/Application Support/MyMacUninstaller/Journal`. Los recibos contienen rutas locales. La app carece de servidor propio, telemetría y auxiliar privilegiado. Se distribuye fuera del sandbox. Los permisos, la procedencia de paquetes y el estado de procesos son comprobaciones parciales, no garantías de propiedad exclusiva.

Referencias: [Apple](https://support.apple.com/es-es/102610), [Homebrew](https://docs.brew.sh/Homebrew-Vulnerability-Management), [OSV](https://osv.dev/), [CISA KEV](https://www.cisa.gov/known-exploited-vulnerabilities-catalog).
