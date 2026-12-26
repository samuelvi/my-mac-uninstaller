# Validación y distribución

## Versionado y GitHub Actions

[Version.xcconfig](../../Version.xcconfig) define la versión para Debug y Release. Cambia `MARKETING_VERSION` antes de preparar una nueva versión: `mayor.menor.parche`, sin ceros iniciales. `CURRENT_PROJECT_VERSION` es el número de compilación local. En Actions se sustituye por `github.run_number`; un reintento conserva el número. La validación comprueba ambos valores en el `Info.plist` de la app compilada.

El [flujo macOS](../../.github/workflows/macos.yml) usa un Mac con Apple Silicon y macOS 26. Las solicitudes de cambio hacia `main` ejecutan pruebas y compilación. Los envíos a `main`, las etiquetas `v*` y las ejecuciones manuales desde **Actions > macOS > Run workflow** también generan el DMG, la app en ZIP y `SHA256SUMS`. Una etiqueta debe coincidir con la versión del commit, por ejemplo `v0.1.0` para `0.1.0`.

Los instaladores se conservan 30 días en Actions. El nombre identifica versión, compilación, arquitectura y firma. Las capturas de la ventana del Mac de pruebas se publican por separado en `macOS-UI-<número>` durante siete días. El flujo no crea etiquetas ni publicaciones de GitHub Releases. Para reproducir el paquete de prueba en un Mac, ejecuta `bash scripts/distribute.sh --adhoc`. Los archivos quedan en `build/release.*/artifacts/`.

## Validación nativa pendiente

En un Mac arm64 de prueba con Xcode seleccionado, desde la raíz del proyecto ejecuta `bash scripts/validate-mac.sh`. Ejecuta Swift Testing, XCUITest y compilación Release. Comprueba recursos, arquitectura y firma local. Requiere sesión gráfica para XCTest. El resultado esperado está en `build/Derived/Build/Products/Release/MyMacUninstaller.app`.

Repite en macOS 15 y 26, cada vez sobre una instantánea limpia. Registra la versión de Xcode, macOS, Homebrew, el escenario y los resultados. No uses aplicaciones ni documentos reales para probar las eliminaciones.

1. Prueba español e inglés, tema claro y oscuro, teclado, arrastre y VoiceOver. Abre Desinstalar a 970 × 640 y a pantalla completa. Comprueba que la lista ocupa la altura disponible, la selección se ve y la acción no desaparece al desplazar los detalles. Comprueba que cancelar no aplica cambios y que la autorización de una operación no se hereda en la siguiente.
2. Usa una app de prueba firmada con Team ID y preferencias sintéticas. Comprueba el comportamiento de `pkgutil` tanto para una app copiada como para una instalada con PKG. Verifica que se conserve la preferencia por defecto. Comprueba archivos del mismo nombre, duplicados, enlaces, rutas sustituidas y procesos activos. Prueba permisos denegados y recibos corruptos.
3. Prueba Papelera y restauración en el mismo volumen. Interrumpe el proceso entre movimientos. Verifica que el historial permita recuperar elementos identificados y no sobrescriba destinos ocupados. Si interrumpes entre el movimiento y el registro del destino, revisa Finder manualmente. Comprueba que la vista previa y la restauración incluyan las mismas entradas y que una selección desactualizada se rechace antes de mover archivos. Comprueba también una Papelera vacía y TCC denegado.
4. Usa Homebrew desechable. Contrasta el inventario con `brew info --installed --json=v2`. Prueba ambos prefijos por separado y con nombres de app duplicados. Comprueba que un cask con app identificada se muestra una sola vez. Contrasta su ruta con `brew list --cask`. Verifica desinstalación, servicios, repositorios y dependencias compartidas. En un lote de fórmulas y casks, incluye un paquete fijado, cambia el plan del segundo grupo y prueba un fallo parcial. Comprueba el resultado por elemento y que el reintento no repita las actualizaciones completadas. No asumas que una simulación enumera todos los efectos de un instalador externo.
5. Contrasta informes con `brew vulns --json`. Prueba falta de red, avisos sin parche, corrección disponible, persistencia de avisos tras actualizar y ausencia de cobertura. Revisa el carácter opcional de CISA y las notificaciones.

## Límites antes de publicación

Las reglas iniciales son exclusiones de familia. Faltan reglas positivas comprobadas por versión para cachés y registros. Los boletines de casks requieren revisión manual. No hay análisis exhaustivo de procesos auxiliares, recibos externos ni dependencias ajenas a Homebrew. La comprobación de rutas no es una transacción atómica con Finder. Las operaciones de Homebrew no garantizan reversión. No distribuir hasta completar las pruebas nativas y revisar estos límites.

## Generar un DMG notarizado

Tras validar, configura un identificador de aplicación propio, un certificado Developer ID Application y un perfil de `notarytool` en el llavero. Define `DEVELOPER_ID` con el nombre completo del certificado y `NOTARY_PROFILE` con el nombre del perfil. No guardes credenciales en el proyecto. Ejecuta `bash scripts/distribute.sh` desde la raíz del proyecto. El script valida, firma, envía a Apple para notarizar la app y el DMG, adjunta los tickets y verifica la imagen. Guarda el DMG, la app en ZIP y `SHA256SUMS` en `build/release.*/artifacts/`. Verifica Gatekeeper en otro Mac antes de publicar.
