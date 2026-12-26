# Validación y distribución

## Versionado y GitHub Actions

[Version.xcconfig](../../Version.xcconfig) define la versión para Debug y Release. Cambia `MARKETING_VERSION` antes de preparar una nueva versión: `mayor.menor.parche`, sin ceros iniciales. `CURRENT_PROJECT_VERSION` es el número de compilación local. En Actions se sustituye por `github.run_number`; un reintento conserva el número. La validación comprueba ambos valores en el `Info.plist` de la app compilada.

El [flujo macOS](../../.github/workflows/macos.yml) usa un Mac con Apple Silicon y macOS 26. Las solicitudes de cambio hacia `main` ejecutan pruebas y compilación. Los envíos a `main` y las ejecuciones manuales desde **Actions > macOS > Run workflow** también generan el DMG, la app en ZIP y `SHA256SUMS`. Los instaladores se conservan 30 días en Actions y las capturas de la ventana siete días en `macOS-UI-<número>`. Para reproducir el paquete localmente, ejecuta `bash scripts/distribute.sh --adhoc`. Los archivos quedan en `build/release.*/artifacts/`.

Solo el envío de una etiqueta coincidente publica una GitHub Release privada con notas generadas, `MyMacUninstaller-arm64.dmg`, `MyMacUninstaller-arm64.zip`, `appcast.xml` y `SHA256SUMS`. La Release conserva los archivos independientemente de Actions. Para `0.2.1`, `v0.2.1` publica una estable superior a la anterior y `v0.2.1-beta.1` una preliminar que no sustituye a la estable. Incrementa el número de beta desde 1. Sparkle compara las compilaciones de `CFBundleVersion`; conserva la secuencia de `github.run_number` al modificar el flujo.

## Configurar Sparkle una vez

En un Mac con Xcode y GitHub CLI autenticado con permisos para gestionar variables y secretos de Actions, ejecuta `bash scripts/configure-sparkle.sh` desde la raíz del proyecto. Revisa antes que el repositorio de destino sea `samuelvi/my-mac-uninstaller`. El script resuelve la dependencia fijada, genera o recupera la clave EdDSA en el llavero de macOS con la cuenta `org.mymacuninstaller.app` y configura:

- **Variable de Actions `SPARKLE_PUBLIC_KEY`:** Xcode la incorpora como `SUPublicEDKey`. Para una compilación local con actualizaciones, pasa la misma variable de entorno a `scripts/validate-mac.sh` o `scripts/distribute.sh`.
- **Secreto de Actions `SPARKLE_PRIVATE_KEY`:** el script exporta la clave a un directorio temporal privado, la entrega por entrada estándar a `gh secret set` y retira el archivo al salir. No sustituye una clave privada ya configurada. Conserva una copia segura del llavero. Cambiar la clave sin una transición válida impediría actualizar las copias instaladas.

El Mac puede permanecer apagado durante las compilaciones posteriores. La clave privada solo se usa en el paso de firma de etiquetas. `sign_update` firma el ZIP y el catálogo, y el flujo verifica la firma del ZIP con la clave incluida en la app. El DMG se crea y verifica sin firma. La app ad hoc conserva Hardened Runtime con una excepción de validación de bibliotecas para cargar Sparkle sin Team ID. No hay certificado Developer ID ni notarización.

El token de lectura de cada Mac es independiente de las claves de firma. La app consulta `releases/latest`, obtiene el enlace HTTPS temporal del catálogo mediante la API de recursos y remite a Sparkle ese enlace. Solo una URL de ZIP coincidente con la versión permite añadir autorización a la petición de la API. El catálogo debe estar firmado, identificar `org.mymacuninstaller.app` y contener la firma del ZIP. Se comprueba antes de extraerlo.

## Validación nativa pendiente

En un Mac arm64 de prueba con Xcode seleccionado, desde la raíz del proyecto ejecuta `bash scripts/validate-mac.sh`. Ejecuta Swift Testing, XCUITest y compilación Release. Comprueba recursos, arquitectura y firma local. Requiere sesión gráfica para XCTest. El resultado esperado está en `build/Derived/Build/Products/Release/MyMacUninstaller.app`.

Repite en macOS 15 y 26, cada vez sobre una instantánea limpia. Registra la versión de Xcode, macOS, Homebrew, el escenario y los resultados. No uses aplicaciones ni documentos reales para probar las eliminaciones.

1. Prueba español e inglés, tema claro y oscuro, teclado, arrastre y VoiceOver. Abre Desinstalar a 970 × 640 y a pantalla completa. Comprueba que la lista ocupa la altura disponible, la selección se ve y la acción no desaparece al desplazar los detalles. Comprueba que cancelar no aplica cambios y que la autorización de una operación no se hereda en la siguiente.
2. Usa una app de prueba firmada con Team ID y preferencias sintéticas. Comprueba el comportamiento de `pkgutil` tanto para una app copiada como para una instalada con PKG. Verifica que se conserve la preferencia por defecto. Comprueba archivos del mismo nombre, duplicados, enlaces, rutas sustituidas y procesos activos. Prueba permisos denegados y recibos corruptos.
3. Prueba Papelera y restauración en el mismo volumen. Interrumpe el proceso entre movimientos. Verifica que el historial permita recuperar elementos identificados y no sobrescriba destinos ocupados. Si interrumpes entre el movimiento y el registro del destino, revisa Finder manualmente. Comprueba que la vista previa y la restauración incluyan las mismas entradas y que una selección desactualizada se rechace antes de mover archivos. Comprueba también una Papelera vacía y TCC denegado.
4. Usa Homebrew desechable. Contrasta el inventario con `brew info --installed --json=v2`. Prueba ambos prefijos por separado y con nombres de app duplicados. Comprueba que un cask con app identificada se muestra una sola vez. Contrasta su ruta con `brew list --cask`. Verifica desinstalación, servicios, repositorios y dependencias compartidas. En un lote de fórmulas y casks, incluye un paquete fijado, cambia el plan del segundo grupo y prueba un fallo parcial. Comprueba el resultado por elemento y que el reintento no repita las actualizaciones completadas. No asumas que una simulación enumera todos los efectos de un instalador externo.
5. Contrasta informes con `brew vulns --json`. Prueba falta de red, avisos sin parche, corrección disponible, persistencia de avisos tras actualizar y ausencia de cobertura. Revisa el carácter opcional de CISA y las notificaciones.
6. Instala una compilación con clave pública anterior a una Release estable. Prueba ausencia de token, token caducado y token válido. Comprueba el acceso privado al catálogo y al ZIP, cancelar, instalar, reiniciar y volver a buscar sin novedades. Verifica que una preliminar no se ofrece, que no se reinicia durante una operación y que borrar el token desactiva la búsqueda diaria. En un entorno de prueba, comprueba el rechazo de un catálogo o ZIP alterado.

## Límites antes de publicación

Las reglas iniciales son exclusiones de familia. Faltan reglas positivas comprobadas por versión para cachés y registros. Los boletines de casks requieren revisión manual. No hay análisis exhaustivo de procesos auxiliares, recibos externos ni dependencias ajenas a Homebrew. La comprobación de rutas no es una transacción atómica con Finder. Las operaciones de Homebrew no garantizan reversión. No distribuir hasta completar las pruebas nativas y revisar estos límites.
