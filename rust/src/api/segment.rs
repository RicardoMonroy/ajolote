//! Offline background removal with BiRefNet-lite (MIT) on ONNX Runtime (CPU).
//! Model: BiRefNet-lite exported at 512 px (studioludens/birefnet-lite-512): ~1.9 GB peak RAM,
//! ~1.5 s on a desktop CPU. The 1024 px export needed 5.5-7 GB and was killed on a 6 GB tablet.

use std::sync::Mutex;

use anyhow::{anyhow, Context, Result};
use image::{imageops::FilterType, GrayImage, ImageBuffer, Luma, RgbaImage};
use ort::{environment::Environment, session::Session, value::Tensor};

const MEAN: [f32; 3] = [0.485, 0.456, 0.406];
const STD: [f32; 3] = [0.229, 0.224, 0.225];

struct Model {
    path: String,
    /// Square input side the model was exported with (BiRefNet exports are fixed-size).
    side: u32,
    session: Session,
    // The session needs its environment alive.
    _env: Environment,
}

static MODEL: Mutex<Option<Model>> = Mutex::new(None);

/// Loads (once) the model at `model_path`. Cheap when already loaded from the same path.
pub fn segment_load(model_path: String) -> Result<()> {
    let mut slot = MODEL.lock().map_err(|_| anyhow!("modelo bloqueado"))?;
    if slot.as_ref().is_some_and(|m| m.path == model_path) {
        return Ok(());
    }
    let env = ort_init()?.with_name("ajolote").build()?;
    let threads = std::thread::available_parallelism().map(|n| n.get()).unwrap_or(4);
    let session = Session::builder(&env)?
        .with_intra_threads(threads)
        .and_then(|b| {
            // The arena keeps peak buffers for the whole run; without it peak RAM drops ~1 GB.
            b.with_execution_providers([ort::ep::CPU::default().with_arena_allocator(false).build()])
        })
        .map_err(|e| anyhow!("{e}"))?
        .commit_from_file(&model_path)
        .with_context(|| format!("no se pudo cargar el modelo {model_path}"))?;
    let side = session.inputs()[0]
        .dtype()
        .tensor_shape()
        .and_then(|s| s.last().copied())
        .filter(|&d| d > 0)
        .context("el modelo no tiene un tamaño de entrada fijo")? as u32;
    *slot = Some(Model { path: model_path, side, session, _env: env });
    Ok(())
}

#[cfg(not(target_os = "macos"))]
fn ort_init() -> Result<ort::environment::EnvironmentBuilder> {
    Ok(ort::init())
}

/// The app bundle carries libonnxruntime.dylib in Contents/Frameworks (copied by CI).
#[cfg(target_os = "macos")]
fn ort_init() -> Result<ort::environment::EnvironmentBuilder> {
    let exe = std::env::current_exe()?;
    let lib = exe.parent().context("ruta de la app")?.join("../Frameworks/libonnxruntime.dylib");
    ort::init_from(&lib).map_err(|e| anyhow!("no se pudo cargar {}: {e}", lib.display()))
}

/// Foreground probability (0 = background, 255 = subject) for each pixel of the RGBA image,
/// same size as the input. Call [segment_load] first.
pub fn segment_foreground(rgba: Vec<u8>, width: u32, height: u32) -> Result<Vec<u8>> {
    let img = RgbaImage::from_raw(width, height, rgba).context("tamaño de píxeles inválido")?;
    let mut slot = MODEL.lock().map_err(|_| anyhow!("modelo bloqueado"))?;
    let model = slot.as_mut().context("modelo no cargado")?;
    let side = model.side;
    let input = image::imageops::resize(&img, side, side, FilterType::Triangle);
    let n = (side * side) as usize;
    let mut chw = vec![0f32; 3 * n];
    for (i, p) in input.pixels().enumerate() {
        for ch in 0..3 {
            chw[ch * n + i] = (p[ch] as f32 / 255.0 - MEAN[ch]) / STD[ch];
        }
    }
    let tensor = Tensor::from_array(([1usize, 3, side as usize, side as usize], chw))?;
    let outputs = model.session.run(ort::inputs![tensor])?;
    let (_, logits) = outputs[0].try_extract_tensor::<f32>()?;
    if logits.len() != n {
        return Err(anyhow!("salida del modelo inesperada ({} valores)", logits.len()));
    }
    // The export ends in raw logits; sigmoid gives the soft matte.
    let mask: GrayImage = ImageBuffer::from_fn(side, side, |x, y| {
        let v = logits[(y * side + x) as usize];
        Luma([(255.0 / (1.0 + (-v).exp())).round() as u8])
    });
    drop(outputs);
    drop(slot);
    Ok(image::imageops::resize(&mask, width, height, FilterType::Triangle).into_raw())
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Needs the model file; run with `cargo test -- --ignored`.
    #[test]
    #[ignore]
    fn separates_disc_from_flat_background() {
        let model = concat!(env!("CARGO_MANIFEST_DIR"), "/../assets/models/birefnet_lite_512.onnx");
        segment_load(model.into()).unwrap();
        // Saturated red disc on a plain light-grey background.
        let (w, h) = (320u32, 240u32);
        let img = RgbaImage::from_fn(w, h, |x, y| {
            let (dx, dy) = (x as f32 - 160.0, y as f32 - 120.0);
            if dx * dx + dy * dy < 70.0 * 70.0 { image::Rgba([220, 30, 40, 255]) } else { image::Rgba([235, 235, 235, 255]) }
        });
        let t = std::time::Instant::now();
        let m = segment_foreground(img.into_raw(), w, h).unwrap();
        eprintln!("inference {:?}", t.elapsed());
        assert_eq!(m.len(), (w * h) as usize);
        let at = |x: u32, y: u32| m[(y * w + x) as usize];
        eprintln!("centre {} corner {}", at(160, 120), at(5, 5));
        assert!(at(160, 120) > 200, "disc is foreground");
        assert!(at(5, 5) < 50, "corner is background");
    }
}
