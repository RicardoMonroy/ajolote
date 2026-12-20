# Ajolote — Plan

Editor de fotos simple, libre (MIT) y multiplataforma: Linux (Arch), Windows, macOS y Android. Sin iOS.
Uso personal; se comparte con amigos, familia y colegas sin fines comerciales.

## Stack

- UI: Flutter.
- Procesamiento: Rust, vía `flutter_rust_bridge` 2.x (`rust/`, API en `rust/src/api/`).
  - `image` (decodificar/codificar), `kamadak-exif` (metadatos).
  - `jpeg-encoder`, `oxipng`, `webp`, `ravif` (AVIF) para exportar; `ort` 2.0 (ONNX Runtime 1.31, enlazado estático) para quitar fondo; `resvg` para dibujar SVG (stickers y logos) a 2048 px.
  - Pendiente: `libheif-rs` (HEIC, solo entrada).
- Las funciones Rust trabajan con bytes en memoria, no con rutas: sirven igual para archivos de escritorio y URIs `content://` de Android.
- Quitar fondo: BiRefNet-lite (MIT) exportado a 512 px (`studioludens/birefnet-lite-512`, 192 MB, en `assets/models/`), 100 % offline. Pico ~1.9 GB de RAM, ~1.5 s en PC, ~18 s la primera vez en una tablet Lenovo TB-J706F (incluye copiar el modelo). La versión de 1024 px usaba 5.5–7 GB y Android la cerraba.
  - Android solo 64 bits (arm64-v8a, x86_64): ONNX Runtime no tiene binario de 32 bits. Se empaqueta `libc++_shared.so` del NDK.
  - macOS solo Apple Silicon (no hay ONNX Runtime precompilado para Mac Intel). Las librerías estáticas de ONNX Runtime para Mac traen objetos duplicados que el `-force_load` de cargokit rechaza, así que en macOS `ort` usa `load-dynamic`: CI copia `libonnxruntime.dylib` 1.31.0 (build oficial de Microsoft) a `Contents/Frameworks` y firma la app ad hoc.

## Identidad

- Nombre: Ajolote (*āxōlōtl*, "monstruo de agua"). Se regenera, igual que la edición no destructiva siempre puede volver al original.
- Ícono: cabeza de ajolote de frente con 6 branquias, sobre círculo verde agua oscuro (`assets/brand/*.svg`; `tool/make_icons.sh` genera los de cada plataforma, incluido el monocromo de Android 13+).
- Interfaz y flujos: ver `docs/DISENO.md` (investigación y decisiones).
- Colores: rosa ajolote `#F4A6B8` (acento), verde agua `#2EC4B6` (secundario), grafito `#1E1E24` (superficies).
- Lema: "Edita, transforma, regenera."

## Fases

1. **Base y visualizador** ✅ — Flutter + Rust, abrir (una o varias imágenes; en escritorio, la carpeta completa), zoom/desplazamiento, ajustar y 100 %, tira de miniaturas, flechas, panel de información con EXIF, pantalla limpia, guardar como (PNG, JPG, WebP sin pérdida, BMP, TIFF, GIF, ICO).
2. **Edición básica** ✅ — recortar (libre y proporciones), rotar/voltear, enderezar, redimensionar, ajustes (exposición, brillo, contraste, luces, sombras, saturación, temperatura, tinte, nitidez, viñeta), filtros (presets de ajustes), desenfocar/pixelar zona, texto, deshacer/rehacer, proyecto `.ajolote`. No destructiva.
3. **Anotaciones** ✅ — flecha, línea, rectángulo, elipse, polígono, estrella, lápiz, resaltador, pasos numerados; se dibujan arrastrando; mover, redimensionar, girar (ajuste cada 45°) y mover extremos de líneas; color, relleno, grosor, opacidad, punteado, puntas, lados; alinear, ordenar, duplicar. Texto y zonas también giran.
4. **Exportar** ✅ — diálogo con formato, calidad, peso en vivo contra el original y antes/después con zoom; peso máximo (búsqueda de la mejor calidad que quepa); JPG progresivo, PNG optimizado (oxipng), WebP con y sin pérdida, AVIF, PDF; metadatos (EXIF/GPS) siempre eliminados; tamaños para redes (recortar o rellenar con foto desenfocada o color) y tamaños propios guardados. Pendiente: abrir HEIC y AVIF (necesitan librerías C nativas por plataforma).
5. **Quitar fondo** ✅ — un botón (pestaña Fondo), offline; fondo transparente, desenfocado, color o imagen; pincel borrar/restaurar con tamaño; la máscara y los trazos se guardan en el proyecto; exportar propone PNG si el fondo es transparente.
6. **Varias imágenes** ✅ (escritorio)
   - Pestañas: cada una con sus fotos y ediciones; abrir con cambios sin guardar abre otra pestaña; cerrar pregunta si hay cambios.
   - Lotes (Ctrl+B): copia la edición de la foto actual (ajustes, recorte/tamaño, textos y dibujos, quitar fondo) a todas las fotos de la pestaña; formato, calidad, lado largo máximo, peso máximo; guarda en una carpeta sin sobrescribir.
   - Composición (Ctrl+N): lienzo en blanco del tamaño y color elegidos; herramienta Imagen agrega fotos o logos como capas (mover, girar, tamaño con proporción fija, opacidad, orden). La herramienta Imagen también sirve sobre cualquier foto (marca de agua).
7. **Android simplificado** ✅ — interfaz simple (`simpleUi` en `lib/editor/ui_mode.dart`, activa en Android):
   - Barra inferior con 7 herramientas con nombre: Recortar, Ajustes (filtros + brillo, contraste, saturación, temperatura), Fondo, Dibujar (flecha, rectángulo, elipse, lápiz, resaltador, paso numerado; color y grosor), Texto, Stickers (también «Añadir foto»), Tamaño (presets de redes).
   - Barra superior: deshacer, rehacer, editar, abrir, guardar. Tocar la foto oculta las barras.
   - Exportar con un toque: Alta (JPG 92), Normal (JPG 82), Ligera (WebP 72), PNG.
   - Áreas táctiles de 48 px en recorte y capas. Atrás sale del editor y pregunta antes de perder cambios; abrir otra foto también pregunta.
   - Sin pestañas, lotes ni composición.
   - Probado en Pixel 10 (Android 17) y Lenovo TB-J706F: quitar fondo 7 s / 18 s la primera vez.

8. **Identidad, interfaz y stickers** ✅
   - Ícono, colores y nombre en todas las plataformas; investigación de interfaz en `docs/DISENO.md`.
   - Escritorio: barra superior agrupada, zoom flotante, panel de edición como tarjeta con riel de herramientas, arrastrar y soltar. Android y Windows: botón Compartir.
   - 46 stickers SVG propios (`assets/stickers/`, generados por `tool/make_stickers.py`) en la herramienta Imagen (escritorio) y Stickers (Android).
9. **Publicación** ✅ (parcial)
   - Repositorio público y releases compiladas por GitHub Actions: Android, Linux, Windows y macOS (Apple Silicon, sin notarizar).
   - APK firmado con la llave del proyecto (`android/key.properties` local, secretos en CI).

## Edición no destructiva

- `EditDoc` (`lib/model/edit.dart`) es la receta: giros de 90°, volteos, enderezado, recorte, tamaño de salida, ajustes y capas. Los píxeles originales nunca cambian.
- Cada capa es una caja (centro, ancho, alto) + rotación + espejo local. Línea/flecha = segmento horizontal de la caja; trazo libre = puntos normalizados en la caja (escala al redimensionar). Al girar o voltear la foto, las capas la siguen.
- Marco (relleno): `frameAspect` + `frameColor` (0 = foto desenfocada). El recorte se centra dentro del marco; `outputSize` escala todo el marco.
- Capas de imagen: `Layer.asset` apunta a `History.images` (bytes); en el proyecto van en `images/<asset>`.
- Lotes: `transferDoc` (`lib/model/batch.dart`) adapta la receta a otra foto: recorte y capas en posición relativa, tamaño fijo conserva proporción, trazos del pincel no se copian.
- Quitar fondo: `EditDoc.cutout` guarda el fondo elegido y los trazos del pincel (en píxeles de la foto original). La máscara de la IA se calcula una vez por foto sobre el proxy y vive en `History.matte` (no se deshace); en el proyecto va como `matte.bin`, y la imagen de fondo como `background.img`.
- Orden de pintado: fondo nuevo → foto recortada por máscara + trazos → zonas de desenfoque/pixelado → viñeta → texto y dibujos.
- Vista previa = exportación: un solo pintor (`paintDoc` en `lib/editor/render.dart`) dibuja en pantalla y al guardar.
  - Los ajustes de color corren en un shader (`shaders/adjust.frag`), sobre un proxy de ≤ 2048 px en pantalla y sobre la imagen completa al exportar.
  - Rust solo decodifica y codifica. Al exportar, la imagen renderizada se queda en Rust (`Rendered`) y se recodifica en cada cambio sin volver a copiar los píxeles.
- Proyecto `.ajolote`: zip con `doc.json` y `original.<ext>`. Se abre como cualquier imagen (también desde la tira de la carpeta).

## Atajos (escritorio)

| Tecla | Acción |
|---|---|
| Ctrl+O / Ctrl+S | Abrir / Guardar como (imagen o proyecto) |
| Ctrl+Z / Ctrl+Shift+Z, Ctrl+Y | Deshacer / Rehacer |
| E | Mostrar/ocultar el panel de edición |
| Ctrl+D | Duplicar la capa seleccionada |
| Ctrl+T / Ctrl+W / Ctrl+Tab | Nueva pestaña / Cerrar pestaña / Siguiente pestaña |
| Ctrl+B | Procesar en lote las fotos de la pestaña |
| Ctrl+N | Nueva composición |
| Supr / Esc | Borrar la capa seleccionada / Soltar la herramienta de dibujo o deseleccionar |
| ← → | Imagen anterior / siguiente |
| 0 / 1 | Ajustar / Tamaño real |
| + / − | Acercar / Alejar |
| I | Panel de información |
| F, F11 / Esc | Pantalla limpia / Salir de ella |
| Doble clic | Alternar ajustar ↔ 100 % |
