# Ajolote — Diseño de interfaz e identidad

Decisiones de interfaz basadas en una revisión de editores conocidos (Snapseed, Google Fotos, Lightroom Mobile, Luminar, Darkroom, Photomator, Pixelmator Pro, Canva) y en guías de usabilidad (Material Design, accesibilidad de Android, Nielsen Norman Group). Fuentes al final.

## Qué funciona en los editores que la gente encuentra fáciles

1. **Pocas herramientas a la vista, lo avanzado un nivel más abajo.** Snapseed y Google Fotos ganan en facilidad por su superficie mínima; la queja principal contra Lightroom es la densidad. NN/g: la revelación progresiva mejora aprendizaje, eficiencia y errores, pero más de dos niveles confunde.
2. **La foto es la protagonista.** Controles abajo en teléfono, al costado en pantallas grandes (Darkroom, Luminar). Lo secundario va en paneles u hojas, no encima de la foto.
3. **Mantener presionado para ver el original.** Patrón casi universal (Lightroom, Luminar, Fotos de Apple). Photomator suma un divisor antes/después.
4. **Todo se puede deshacer, siempre visible.** Si revertir es fácil, la gente explora sin miedo (heurísticas de Nielsen).
5. **Sliders claros:** valor numérico visible, volver a cero rápido (doble toque), una entrada de deshacer por gesto, y una marca *no solo de color* en las herramientas que tienen cambios.
6. **Restablecer con alcance explícito:** «restablecer esta herramienta» no debe borrar recortes ni textos.
7. **Áreas táctiles de 48 dp** (≈ 9 mm) con 8 dp de separación; el ícono puede ser de 24 dp con relleno alrededor.
8. **Barra inferior con 2–5 destinos** en Material 3; con más, desplazable y con etiquetas.

## Estado actual de Ajolote frente a eso

| Principio | Estado |
|---|---|
| Pocas herramientas (Android) | ✅ 6 herramientas con etiqueta; escritorio tiene 10 con tooltip |
| Panel abajo / al costado | ✅ |
| Mantener presionado = original | ❌ → **se agrega** (también tecla `\` como en Lightroom) |
| Deshacer visible | ✅ |
| Marca de «editado» en herramientas | ❌ → **se agrega** (punto bajo el ícono) |
| Doble toque en slider = 0 | ❌ → **se agrega** (además del botón ↺) |
| Restablecer por herramienta | Parcial (Recortar sí) → **se agrega en Ajustes** («Restablecer ajustes») |
| 48 dp en Android | ✅ |
| Identidad (ícono, nombre en la ventana) | ❌ ícono de Flutter, título «ajolote» → **se corrige** |
| Créditos y licencias visibles | ❌ → **se agrega «Acerca de»** (MIT, BiRefNet MIT, ONNX Runtime MIT) |
| Arrastrar y soltar (escritorio) | ✅ `desktop_drop`: abre archivos o carpetas; con Imagen abierta, los agrega como capas |
| Compartir (Android, Windows, macOS) | ✅ `share_plus`: botón «Compartir» en Exportar; Linux no tiene hoja de compartir |
| Stickers | ✅ 46 SVG propios en 3 categorías (Caras, Divertidos, Útiles), en Imagen (escritorio) y Stickers (Android); se rasterizan en Rust (`resvg`) a 2048 px, así que se escalan sin pixelarse |

## Escritorio: disposición

- **Barra superior:** nombre y «3 de 5 · ancho × alto · sin guardar» a la izquierda; acciones agrupadas en píldoras (historial, archivo, vista); **Editar** y **Guardar** con texto a la derecha, Guardar como botón principal.
- **Zoom flotante** sobre la parte baja de la foto, en vez de ocupar la barra.
- **Panel de edición como tarjeta** con esquinas redondeadas y un **riel vertical de herramientas con etiqueta** a la derecha (patrón de Lightroom y Photomator).
- Sliders compactos: valor alineado a la derecha, ↺ solo cuando hay cambio, doble clic en el nombre para volver a 0.
- En Hyprland/Sway no se dibuja la barra de título de GTK.

## Identidad

- **Nombre:** Ajolote. **Lema:** «Edita, transforma, regenera.»
- **Ícono:** cabeza de ajolote de frente, rosa, con 6 branquias que forman las aspas de un diafragma de cámara, sobre un círculo verde agua oscuro. Variante monocroma para íconos temáticos de Android 13+.
- **Colores:**
  - Rosa ajolote `#F4A6B8` — acento: botón principal, selección, sliders.
  - Verde agua `#2EC4B6` — secundario: estados «editado», progreso.
  - Grafito `#1E1E24` (paneles) y `#16161B` (fondo). Interfaz oscura y casi neutra para no alterar la percepción del color de la foto, como Lightroom y Darkroom.
- **Tono de los textos:** español claro, verbos directos («Quitar fondo», «Guardar»), sin jerga técnica en la versión simple.

## Flujos principales (meta: 3 toques o menos)

1. **Arreglar y compartir:** Abrir → Editar → (filtro o Brillo) → Guardar → «Normal».
2. **Quitar fondo:** Abrir → Editar → Fondo → Quitar fondo → (Transparente / color) → Guardar.
3. **Señalar algo:** Abrir → Editar → Dibujar → Flecha → arrastrar → Guardar.
4. **Para redes:** Abrir → Editar → Tamaño → Instagram / Historia → Guardar.

## Pendiente para después (no en esta iteración)

- Guía breve la primera vez que se abre el editor.
- Prueba con usuarios reales: ninguna fuente encontró un estudio formal de usabilidad comparando estos editores; las conclusiones vienen de guías de diseño, documentación de las apps y reseñas.

## Fuentes

- [Snapseed vs Lightroom (TechWiser)](https://techwiser.com/lightroom-vs-snapseed/), [MacUpdate](https://macupdate.com/comparisons/snapseed-vs-lightroom), [SlashGear](https://www.slashgear.com/1751533/adobe-lightroom-alternative-phone/), [BGR](https://bgr.com/2187581/best-android-apps-quick-photo-editing/)
- [Gestos de Lightroom Mobile (Adobe)](https://helpx.adobe.com/lightroom/mobile/get-started/gesture-controls-in-lightroom-for-mobile.html), [Darkroom: vista de edición](https://darkroom.co/help/edit/edit-view), [Photomator](https://pixelmator.com/support/guide/photomator/792/)
- [Android: experiencia de edición de fotos (Luminar)](https://developer.android.com/design/ui/gallery/creativity/luminar)
- [UX de sliders de ajuste en móvil (Screens Design)](https://screensdesign.com/articles/mobile-photo-adjustment-sliders-ux/)
- [Tamaño de áreas táctiles (Google)](https://support.google.com/accessibility/android/answer/7101858), [Densidad en Material](https://material.io/design/layout/applying-density.html), [Barra de navegación M3 Expressive](https://9to5google.com/2025/05/14/material-3-expressive-navigation/)
- [Revelación progresiva (NN/g)](https://www.nngroup.com/articles/progressive-disclosure/), [Heurísticas de Nielsen](https://jakobnielsenphd.substack.com/p/heuristics-cartoons)
- [Pixelmator Pro](https://pixelmator.com/mac/faq/)
