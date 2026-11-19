//! Export encoders. A [Rendered] image stays on the Rust side so the export dialog can re-encode
//! it on every slider change without copying ~100 MB of pixels across FFI each time.

use std::io::{Cursor, Write};

use anyhow::{bail, Context, Result};
use image::codecs::avif::AvifEncoder;
use image::{DynamicImage, ExtendedColorType, ImageEncoder, ImageFormat, RgbaImage};

pub struct EncodeOptions {
    /// jpg, png, webp, avif, pdf, bmp, tiff, gif, ico
    pub format: String,
    /// 1-100. jpg/webp/avif/pdf. WebP at 100 is lossless.
    pub quality: u8,
    /// PNG: run oxipng (smaller, slower).
    pub optimize_png: bool,
}

pub struct TargetResult {
    pub bytes: Vec<u8>,
    pub quality: u8,
    /// false when even the lowest quality is over the limit (bytes is then the smallest result).
    pub fits: bool,
}

/// Formats whose size depends on quality, so a target size can be searched.
pub fn is_lossy(format: String) -> bool {
    matches!(format.as_str(), "jpg" | "jpeg" | "webp" | "avif" | "pdf")
}

/// Rendered RGBA8 pixels (straight alpha), held in Rust.
pub struct Rendered {
    img: RgbaImage,
}

impl Rendered {
    #[flutter_rust_bridge::frb(sync)]
    pub fn new(rgba: Vec<u8>, width: u32, height: u32) -> Result<Rendered> {
        let img = RgbaImage::from_raw(width, height, rgba).context("tamaño de píxeles inválido")?;
        Ok(Rendered { img })
    }

    #[flutter_rust_bridge::frb(sync, getter)]
    pub fn width(&self) -> u32 {
        self.img.width()
    }

    #[flutter_rust_bridge::frb(sync, getter)]
    pub fn height(&self) -> u32 {
        self.img.height()
    }

    pub fn encode(&self, opts: EncodeOptions) -> Result<Vec<u8>> {
        encode_rgba(&self.img, &opts)
    }

    /// Highest quality whose result is at most `max_bytes` (binary search, ~7 encodes).
    pub fn encode_to_size(&self, opts: EncodeOptions, max_bytes: u64) -> Result<TargetResult> {
        if !is_lossy(opts.format.clone()) {
            let bytes = encode_rgba(&self.img, &opts)?;
            let fits = bytes.len() as u64 <= max_bytes;
            return Ok(TargetResult { bytes, quality: opts.quality, fits });
        }
        let (mut lo, mut hi) = (5u8, 95u8);
        let mut best: Option<(Vec<u8>, u8)> = None;
        while lo <= hi {
            let q = lo + (hi - lo) / 2;
            let bytes = encode_rgba(&self.img, &EncodeOptions { quality: q, ..clone_opts(&opts) })?;
            if bytes.len() as u64 <= max_bytes {
                best = Some((bytes, q));
                lo = q + 1;
            } else {
                hi = q - 1;
            }
        }
        Ok(match best {
            Some((bytes, quality)) => TargetResult { bytes, quality, fits: true },
            None => {
                let bytes = encode_rgba(&self.img, &EncodeOptions { quality: 5, ..clone_opts(&opts) })?;
                TargetResult { bytes, quality: 5, fits: false }
            }
        })
    }
}

fn clone_opts(o: &EncodeOptions) -> EncodeOptions {
    EncodeOptions { format: o.format.clone(), quality: o.quality, optimize_png: o.optimize_png }
}

/// Shared by [Rendered::encode] and `imaging::encode_image`. Output never carries metadata (EXIF/GPS).
pub(crate) fn encode_rgba(img: &RgbaImage, o: &EncodeOptions) -> Result<Vec<u8>> {
    let q = o.quality.clamp(1, 100);
    let (w, h) = img.dimensions();
    let mut out = Cursor::new(Vec::new());
    match o.format.to_lowercase().as_str() {
        "jpg" | "jpeg" => return jpeg(img, q),
        "pdf" => return Ok(pdf_from_jpeg(&jpeg(img, q)?, w, h)),
        "png" => {
            DynamicImage::ImageRgba8(img.clone()).write_to(&mut out, ImageFormat::Png)?;
            if o.optimize_png {
                return Ok(oxipng::optimize_from_memory(out.get_ref(), &oxipng::Options::from_preset(2))?);
            }
        }
        "webp" => {
            let enc = webp::Encoder::from_rgba(img.as_raw(), w, h);
            let mem = if q >= 100 { enc.encode_lossless() } else { enc.encode(q as f32) };
            return Ok(mem.to_vec());
        }
        "avif" => {
            // Speed 8 of 1-10: a few seconds for a 24 MP photo instead of minutes.
            AvifEncoder::new_with_speed_quality(&mut out, 8, q).write_image(img.as_raw(), w, h, ExtendedColorType::Rgba8)?;
        }
        "bmp" => flatten_on_white(img).write_to(&mut out, ImageFormat::Bmp)?,
        other => {
            let f = match other {
                "tif" | "tiff" => ImageFormat::Tiff,
                "gif" => ImageFormat::Gif,
                "ico" => ImageFormat::Ico,
                _ => bail!("formato de salida no soportado: {other}"),
            };
            DynamicImage::ImageRgba8(img.clone()).write_to(&mut out, f)?;
        }
    }
    Ok(out.into_inner())
}

pub(crate) fn flatten_on_white(img: &RgbaImage) -> DynamicImage {
    let mut rgb = image::RgbImage::new(img.width(), img.height());
    for (dst, src) in rgb.pixels_mut().zip(img.pixels()) {
        let a = src[3] as u32;
        for c in 0..3 {
            dst[c] = ((src[c] as u32 * a + 255 * (255 - a) + 127) / 255) as u8;
        }
    }
    DynamicImage::ImageRgb8(rgb)
}

/// Progressive JPEG with optimised Huffman tables; full-resolution colour at high quality.
fn jpeg(img: &RgbaImage, q: u8) -> Result<Vec<u8>> {
    let (w, h) = img.dimensions();
    if w > u16::MAX as u32 || h > u16::MAX as u32 {
        bail!("JPG admite como máximo 65535 px por lado");
    }
    let rgb = flatten_on_white(img).into_rgb8();
    let mut buf = Vec::new();
    let mut enc = jpeg_encoder::Encoder::new(&mut buf, q);
    enc.set_progressive(true);
    enc.set_optimized_huffman_tables(true);
    enc.set_sampling_factor(if q >= 90 { jpeg_encoder::SamplingFactor::F_1_1 } else { jpeg_encoder::SamplingFactor::F_2_2 });
    enc.encode(rgb.as_raw(), w as u16, h as u16, jpeg_encoder::ColorType::Rgb)?;
    Ok(buf)
}

/// One-page PDF with the JPEG embedded as-is (DCTDecode), page sized for 150 dpi.
fn pdf_from_jpeg(jpg: &[u8], w: u32, h: u32) -> Vec<u8> {
    let (pw, ph) = (w as f64 * 72.0 / 150.0, h as f64 * 72.0 / 150.0);
    let content = format!("q {pw:.2} 0 0 {ph:.2} 0 0 cm /Im0 Do Q");
    let mut out: Vec<u8> = b"%PDF-1.4\n%\xE2\xE3\xCF\xD3\n".to_vec();
    let mut offsets = Vec::new();
    let mut obj = |out: &mut Vec<u8>, body: &[u8]| {
        offsets.push(out.len());
        write!(out, "{} 0 obj\n", offsets.len()).unwrap();
        out.extend_from_slice(body);
        out.extend_from_slice(b"\nendobj\n");
    };
    obj(&mut out, b"<< /Type /Catalog /Pages 2 0 R >>");
    obj(&mut out, b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>");
    obj(
        &mut out,
        format!("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {pw:.2} {ph:.2}] /Resources << /XObject << /Im0 4 0 R >> >> /Contents 5 0 R >>")
            .as_bytes(),
    );
    let mut img = format!(
        "<< /Type /XObject /Subtype /Image /Width {w} /Height {h} /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length {} >>\nstream\n",
        jpg.len()
    )
    .into_bytes();
    img.extend_from_slice(jpg);
    img.extend_from_slice(b"\nendstream");
    obj(&mut out, &img);
    obj(&mut out, format!("<< /Length {} >>\nstream\n{content}\nendstream", content.len()).as_bytes());
    let xref = out.len();
    write!(out, "xref\n0 {}\n0000000000 65535 f \n", offsets.len() + 1).unwrap();
    for o in &offsets {
        write!(out, "{o:010} 00000 n \n").unwrap();
    }
    write!(out, "trailer\n<< /Size {} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n", offsets.len() + 1).unwrap();
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Noisy gradient so lossy sizes vary with quality.
    fn photo() -> Rendered {
        let (w, h) = (256u32, 192u32);
        let mut px = Vec::with_capacity((w * h * 4) as usize);
        let mut seed = 12345u32;
        for y in 0..h {
            for x in 0..w {
                seed = seed.wrapping_mul(1103515245).wrapping_add(12345);
                let n = (seed >> 24) as u8 / 4;
                px.extend_from_slice(&[(x as u8).wrapping_add(n), (y as u8).wrapping_add(n), 128u8.wrapping_add(n), 255]);
            }
        }
        Rendered::new(px, w, h).unwrap()
    }

    fn opts(format: &str, quality: u8) -> EncodeOptions {
        EncodeOptions { format: format.into(), quality, optimize_png: false }
    }

    #[test]
    fn every_format_encodes_and_decodable_ones_roundtrip_size() {
        let r = photo();
        for f in ["jpg", "png", "webp", "avif", "pdf", "bmp", "tiff", "gif"] {
            let b = r.encode(opts(f, 80)).unwrap_or_else(|e| panic!("{f}: {e}"));
            assert!(b.len() > 100, "{f} too small");
            if !matches!(f, "pdf" | "avif") {
                let back = crate::api::imaging::decode_image(b).unwrap();
                assert_eq!((back.width, back.height), (256, 192), "{f}");
            }
        }
    }

    #[test]
    fn quality_changes_size_and_webp_100_is_lossless() {
        let r = photo();
        for f in ["jpg", "webp", "avif"] {
            let lo = r.encode(opts(f, 20)).unwrap().len();
            let hi = r.encode(opts(f, 90)).unwrap().len();
            assert!(lo < hi, "{f}: {lo} !< {hi}");
        }
        let lossless = r.encode(opts("webp", 100)).unwrap();
        let back = crate::api::imaging::decode_image(lossless).unwrap();
        assert_eq!(back.rgba, r.img.as_raw().clone());
    }

    #[test]
    fn optimized_png_is_not_bigger_and_keeps_pixels() {
        let r = photo();
        let plain = r.encode(opts("png", 100)).unwrap();
        let opt = r.encode(EncodeOptions { optimize_png: true, ..opts("png", 100) }).unwrap();
        assert!(opt.len() <= plain.len());
        assert_eq!(crate::api::imaging::decode_image(opt).unwrap().rgba, r.img.as_raw().clone());
    }

    #[test]
    fn target_size_finds_highest_quality_that_fits() {
        let r = photo();
        let full = r.encode(opts("jpg", 95)).unwrap().len() as u64;
        let t = r.encode_to_size(opts("jpg", 90), full / 2).unwrap();
        assert!(t.fits && t.bytes.len() as u64 <= full / 2);
        let next = r.encode(opts("jpg", t.quality + 1)).unwrap().len() as u64;
        assert!(t.quality == 95 || next > full / 2, "a higher quality would also fit");
        let impossible = r.encode_to_size(opts("jpg", 90), 100).unwrap();
        assert!(!impossible.fits && impossible.quality == 5);
    }

    #[test]
    fn pdf_has_valid_structure() {
        let pdf = photo().encode(opts("pdf", 80)).unwrap();
        let s = String::from_utf8_lossy(&pdf);
        assert!(s.starts_with("%PDF-1.4") && s.trim_end().ends_with("%%EOF"));
        let start: usize = s.split("startxref\n").nth(1).unwrap().lines().next().unwrap().parse().unwrap();
        assert!(pdf[start..].starts_with(b"xref"), "startxref points at the xref table");
        assert!(s.contains("/Filter /DCTDecode") && s.contains("/Width 256 /Height 192"));
    }
}
