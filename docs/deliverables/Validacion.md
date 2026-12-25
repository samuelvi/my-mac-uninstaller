# Validación y distribución

Estado: código preliminar. El entorno Linux permite probar el núcleo y analizar la sintaxis Swift, pero no comprobar los tipos de AppKit, SwiftUI, Security y SwiftData ni verificar el comportamiento de Finder y Homebrew en macOS.

## Validación nativa pendiente

En un Mac arm64 de prueba con Xcode seleccionado, desde la raíz del proyecto ejecuta `bash scripts/validate-mac.sh`. Ejecuta Swift Testing, XCUITest y compilación Release. Comprueba recursos, arquitectura y firma local. Requiere sesión gráfica para XCTest. El resultado esperado está en `build/Derived/Build/Products/Release/MyMacUninstaller.app`.

Repite en macOS 15 y 26, cada vez sobre una instantánea limpia. Registra la versión de Xcode, macOS, Homebrew, el escenario y los resultados. No uses aplicaciones ni documentos reales para probar las eliminaciones.

1. Prueba español e inglés, tema claro y oscuro, teclado, arrastre y VoiceOver. Verifica simulación tras relanzar y ausencia de cambios al cancelar.
2. Usa una app de prueba firmada con Team ID y preferencias sintéticas. Comprueba el comportamiento de `pkgutil` tanto para una app copiada como para una instalada con PKG. Verifica que se conserve la preferencia por defecto. Comprueba archivos del mismo nombre, duplicados, enlaces, rutas sustituidas y procesos activos. Prueba permisos denegados y recibos corruptos.
3. Prueba Papelera y restauración en el mismo volumen. Interrumpe el proceso entre movimientos. Verifica que el historial permita recuperar elementos identificados y no sobrescriba destinos ocupados. Si interrumpes entre el movimiento y el registro del destino, revisa Finder manualmente. Comprueba que la vista previa y la restauración incluyan las mismas entradas y que una selección desactualizada se rechace antes de mover archivos. Comprueba también una Papelera vacía y TCC denegado.
4. Usa Homebrew desechable. Contrasta el inventario con `brew info --installed --json=v2`. Prueba ambos prefijos por separado. Comprueba paquetes fijados, dependencias compartidas, cambios de plan, instalación, actualización, desinstalación, servicios y repositorios. No asumas que una simulación enumera todos los efectos de un instalador externo.
5. Contrasta informes con `brew vulns --json`. Prueba falta de red, avisos sin parche, corrección disponible, persistencia de avisos tras actualizar y ausencia de cobertura. Revisa el carácter opcional de CISA y las notificaciones.

## Límites antes de publicación

Las reglas iniciales son exclusiones de familia. Faltan reglas positivas comprobadas por versión para cachés y registros. Los boletines de casks requieren revisión manual. No hay análisis exhaustivo de procesos auxiliares, recibos externos ni dependencias ajenas a Homebrew. La comprobación de rutas no es una transacción atómica con Finder. Las operaciones de Homebrew no garantizan reversión. No distribuir hasta completar las pruebas nativas y revisar estos límites.

## Generar DMG

Tras validar, configura un identificador de aplicación propio, un certificado Developer ID Application y un perfil de `notarytool` en el llavero. Define `DEVELOPER_ID` con el nombre completo del certificado y `NOTARY_PROFILE` con el nombre del perfil. No guardes credenciales en el proyecto. Ejecuta `bash scripts/distribute.sh` desde la raíz del proyecto. El script valida, firma, envía a Apple para notarizar la app y el DMG, adjunta los tickets, verifica la imagen e imprime SHA-256. El artefacto se guarda en una carpeta nueva `build/release.*/`. Verifica Gatekeeper en otro Mac antes de publicar.
