# Ajolote

El ajolote regenera lo que pierde: igual que un buen editor, siempre puede volver al original.
*Edita, transforma, regenera.*

Editor de fotos sencillo, libre (MIT) y multiplataforma: visualizador, edición básica, anotaciones,
quitar fondo offline, optimización, conversión de formatos y tamaños para redes sociales.

Hecho con Flutter (interfaz) y Rust (procesamiento de imagen) vía
[flutter_rust_bridge](https://pub.dev/packages/flutter_rust_bridge). Plan y fases: [docs/PLAN.md](docs/PLAN.md).

## Plataformas

| Sistema | Estado |
|---|---|
| Linux | Principal (Arch) |
| Android 7+ | Interfaz simplificada, solo 64 bits; probada en Pixel 10 y Lenovo TB-J706F |
| Windows 10+ | Por probar |
| macOS 13.4+ | Por probar, solo Apple Silicon |

Quitar fondo usa un modelo incluido (`assets/models/birefnet_lite_512.onnx`, 192 MB, MIT) y necesita unos 2 GB de RAM libres.

## Descargar

En [Releases](https://github.com/RicardoMonroy/ajolote/releases) hay una versión para cada sistema, compilada por GitHub Actions ([.github/workflows/build.yml](.github/workflows/build.yml)) al publicar una etiqueta `v*`:

| Archivo | Cómo usarlo |
|---|---|
| `…-android-arm64.apk` | Ábrelo en el teléfono y permite instalar apps de esta fuente |
| `…-linux-x64.tar.gz` | Descomprime y ejecuta `bundle/ajolote` |
| `…-windows-x64.zip` | Descomprime y ejecuta `ajolote.exe` |
| `…-macos-arm64.zip` | Descomprime; la primera vez abre `Ajolote.app` con clic derecho → Abrir (no está firmada) |

## Desarrollo (Linux)

Requiere Flutter 3.47, Rust (rustup) y, en Arch:

```bash
sudo pacman -S --needed clang cmake ninja pkgconf gtk3
```

```bash
cargo install flutter_rust_bridge_codegen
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

Si falta el modelo (no está en git por su tamaño):

```bash
curl -L -o assets/models/birefnet_lite_512.onnx https://huggingface.co/studioludens/birefnet-lite-512/resolve/main/onnx/model.onnx
```

Prueba del modelo desde Rust:

```bash
(cd rust && cargo test --release segment -- --ignored)
```

APK (unos 266 MB, incluye el modelo):

```bash
flutter build apk --release
```

Íconos (después de editar `assets/brand/*.svg`; requiere `rsvg-convert` y ImageMagick):

```bash
tool/make_icons.sh
```

Después de cambiar la API de Rust (`rust/src/api/`), regenerar los enlaces:

```bash
flutter_rust_bridge_codegen generate
```

## Licencia

MIT (ver [LICENSE](LICENSE)).
