# Ajolote

El ajolote regenera lo que pierde: igual que un buen editor, siempre puede volver al original.
*Edita, transforma, regenera.*

Editor de fotos sencillo, libre (MIT) y multiplataforma: visualizador, edición básica, anotaciones,
stickers, quitar fondo sin conexión, optimización, conversión de formatos y tamaños para redes sociales.
Todo pasa en tu equipo: ninguna foto se sube a internet.

![Ajolote en escritorio: ajustes sobre una foto de un lago](docs/capturas/escritorio-ajustes.webp)

## Qué hace

- **Ver:** abre una foto y recorre las demás de su carpeta; zoom, 100 %, panel con datos EXIF, pantalla limpia.
- **Editar sin destruir:** recortar, girar, enderezar, ajustes de luz y color, filtros, desenfocar o pixelar zonas. El original nunca cambia y todo se puede deshacer.
- **Anotar:** texto, flechas, formas, lápiz, resaltador y pasos numerados.
- **Stickers:** 46 stickers propios en SVG (caras, divertidos y útiles) que se ven nítidos a cualquier tamaño, además de tus propias imágenes o logos.
- **Quitar fondo:** un botón, sin conexión (modelo BiRefNet incluido). Fondo transparente, desenfocado, de color o con otra imagen, y pincel para corregir bordes.
- **Exportar:** JPG, PNG, WebP, AVIF, PDF y más, con vista antes/después, peso en vivo, peso máximo y tamaños para redes. Siempre quita los metadatos (EXIF y GPS).
- **Escritorio:** pestañas, procesar en lote (la edición de una foto aplicada a toda la carpeta), composiciones y arrastrar y soltar.
- **Android:** interfaz simple con 7 herramientas con nombre y exportar con un toque.

| Stickers | Quitar fondo (fondo desenfocado) |
|---|---|
| ![Stickers sobre una foto](docs/capturas/escritorio-stickers.webp) | ![Gato con el fondo desenfocado](docs/capturas/escritorio-fondo.webp) |

| Visor | Exportar |
|---|---|
| ![Visor con la tira de miniaturas](docs/capturas/escritorio-visor.webp) | ![Diálogo de exportar con antes y después](docs/capturas/escritorio-exportar.webp) |

En Android:

| Visor | Ajustes | Stickers | Quitar fondo |
|---|---|---|---|
| ![Visor en Android](docs/capturas/android-visor.webp) | ![Ajustes en Android](docs/capturas/android-ajustes.webp) | ![Stickers en Android](docs/capturas/android-stickers.webp) | ![Quitar fondo en Android](docs/capturas/android-fondo.webp) |

## Descargar e instalar

Cada versión está en [Releases](https://github.com/RicardoMonroy/ajolote/releases). La compila GitHub Actions ([.github/workflows/build.yml](.github/workflows/build.yml)) al publicar una etiqueta `v*`.

| Sistema | Archivo | Estado |
|---|---|---|
| Android 7+ (64 bits) | `ajolote-<versión>-android-arm64.apk` | ✅ Probado en Pixel 10 y Lenovo TB-J706F; instalado en Galaxy S23 |
| Linux x64 | `ajolote-<versión>-linux-x64.tar.gz` | ✅ Probado en Arch (Omarchy) |
| Windows 10+ x64 | `ajolote-<versión>-windows-x64.zip` | ⚠️ Se compila, todavía sin probar en un equipo |
| macOS 13.4+ (Apple Silicon) | `ajolote-<versión>-macos-arm64.zip` | ⚠️ Se compila, todavía sin probar en un equipo |

Quitar fondo necesita unos 2 GB de RAM libres. Las descargas pesan entre 180 y 260 MB porque incluyen el modelo (192 MB).

### Android

1. Descarga el `.apk` en el teléfono y ábrelo.
2. Si lo pide, permite «Instalar apps desconocidas» para el navegador o el gestor de archivos.

Las versiones nuevas se instalan encima de la anterior: todas van firmadas con la misma llave.

### Linux

Descomprime y ejecuta:

```bash
tar -xzf ajolote-*-linux-x64.tar.gz && ./bundle/ajolote
```

Para que aparezca en el lanzador de aplicaciones (sin `sudo`):

```bash
rm -rf ~/.local/share/ajolote && mv bundle ~/.local/share/ajolote
```

```bash
cat > ~/.local/share/applications/dev.rmonroy.ajolote.desktop <<EOF
[Desktop Entry]
Type=Application
Name=Ajolote
GenericName=Editor de fotos
Exec=$HOME/.local/share/ajolote/ajolote %f
Icon=$HOME/.local/share/ajolote/data/flutter_assets/assets/brand/icon_256.png
Categories=Graphics;2DGraphics;RasterGraphics;
MimeType=image/jpeg;image/png;image/webp;image/gif;image/bmp;image/tiff;image/svg+xml;
StartupWMClass=dev.rmonroy.ajolote
EOF
```

Requiere GTK 3 (viene en casi todos los escritorios).

### Windows

1. Descomprime el `.zip` en una carpeta, por ejemplo `C:\Programas\Ajolote`.
2. Ejecuta `ajolote.exe`. La app no está firmada: si Windows SmartScreen la bloquea, elige «Más información» → «Ejecutar de todas formas».

Si falta `MSVCP140.dll` o `VCRUNTIME140.dll`, instala el [Visual C++ Redistributable](https://aka.ms/vs/17/release/vc_redist.x64.exe).

### macOS

1. Descomprime el `.zip` y mueve `Ajolote.app` a Aplicaciones.
2. La app no está notarizada por Apple: la primera vez, clic derecho → «Abrir» → «Abrir». Si macOS dice que está dañada, quita la cuarentena:

```bash
xattr -dr com.apple.quarantine /Applications/Ajolote.app
```

## Atajos de teclado (escritorio)

| Tecla | Acción |
|---|---|
| Ctrl+O / Ctrl+S | Abrir / Guardar como |
| Ctrl+Z / Ctrl+Shift+Z | Deshacer / Rehacer |
| E | Editar |
| `\` (mantener) | Ver el original |
| Ctrl+T / Ctrl+W / Ctrl+Tab | Nueva pestaña / Cerrar / Siguiente |
| Ctrl+B / Ctrl+N | Procesar en lote / Nueva composición |
| ← → | Foto anterior / siguiente |
| 0 / 1 / + / − | Ajustar / Tamaño real / Acercar / Alejar |
| I / F | Información / Pantalla limpia |

Lista completa en [docs/PLAN.md](docs/PLAN.md#atajos-escritorio).

## Desarrollo

Hecho con Flutter (interfaz) y Rust (procesamiento de imagen) vía
[flutter_rust_bridge](https://pub.dev/packages/flutter_rust_bridge).

- [docs/PLAN.md](docs/PLAN.md): arquitectura, fases y cómo funciona la edición no destructiva.
- [docs/DISENO.md](docs/DISENO.md): investigación de interfaz, identidad y decisiones de diseño.

Requiere Flutter 3.47 (la versión que usa CI), Rust (rustup) y, en Arch:

```bash
sudo pacman -S --needed clang cmake ninja pkgconf gtk3
```

```bash
cargo install flutter_rust_bridge_codegen
```

El modelo para quitar fondo no está en git por su tamaño:

```bash
curl -L --create-dirs -o assets/models/birefnet_lite_512.onnx https://huggingface.co/studioludens/birefnet-lite-512/resolve/main/onnx/model.onnx
```

Ejecutar y probar:

```bash
flutter run -d linux
```

```bash
flutter test && (cd rust && cargo test)
```

Las pruebas de integración (app real con Rust y shaders) se corren de una en una:

```bash
for t in integration_test/*_test.dart; do flutter test "$t" -d linux || break; done
```

Prueba del modelo desde Rust:

```bash
(cd rust && cargo test --release segment -- --ignored)
```

### Compilar para Android

```bash
flutter build apk --release
```

Sin `android/key.properties`, el APK se firma con la llave de depuración y no se instala encima de las versiones publicadas. Con la llave del proyecto, `android/key.properties` contiene:

```properties
storePassword=…
keyPassword=…
keyAlias=ajolote
storeFile=/ruta/a/ajolote-release.jks
```

En GitHub Actions la llave viene de los secretos `ANDROID_KEYSTORE_BASE64` y `ANDROID_KEY_PASSWORD`.

### Publicar una versión

1. Sube `version:` en `pubspec.yaml`.
2. Crea la etiqueta y súbela; Actions compila y adjunta los archivos a la release:

```bash
git tag -a v0.2.0 -m "Ajolote 0.2.0" && git push origin v0.2.0
```

### Otros

Íconos (después de editar `assets/brand/*.svg`; requiere `rsvg-convert` y ImageMagick):

```bash
tool/make_icons.sh
```

Stickers (después de editar `tool/make_stickers.py`):

```bash
python3 tool/make_stickers.py
```

Después de cambiar la API de Rust (`rust/src/api/`), regenerar los enlaces:

```bash
flutter_rust_bridge_codegen generate
```

## Créditos y licencia

Ajolote es MIT (ver [LICENSE](LICENSE)).

- Modelo para quitar fondo: [BiRefNet](https://github.com/ZhengPeng7/BiRefNet) (MIT), exportación a 512 px de [studioludens/birefnet-lite-512](https://huggingface.co/studioludens/birefnet-lite-512).
- [ONNX Runtime](https://onnxruntime.ai/) (MIT), vía [ort](https://ort.pyke.io/).
- Fotos de las capturas, de Wikimedia Commons: [Moraine Lake](https://commons.wikimedia.org/wiki/File:Moraine_Lake_17092005.jpg) de Gorgo (dominio público) y [Black tabby domestic short-haired cat](https://commons.wikimedia.org/wiki/File:Black_tabby_domestic_short-haired_cat.jpg) de TooManyKarats (CC0).
