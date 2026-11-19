//! Decode, inspect and encode images. Everything works on in-memory bytes so the same
//! calls serve desktop paths and Android content URIs.

use std::io::Cursor;

use anyhow::{Context, Result};
use image::{DynamicImage, ImageDecoder, ImageFormat, ImageReader, RgbaImage};

/// RGBA8 pixels, row-major, orientation (EXIF) already applied.
pub struct DecodedImage {
    pub width: u32,
    pub height: u32,
    pub rgba: Vec<u8>,
}

pub struct ExifField {
    pub tag: String,
    pub value: String,
}

pub struct ImageInfo {
    /// Displayed size, after EXIF orientation.
    pub width: u32,
    pub height: u32,
    pub format: String,
    pub exif: Vec<ExifField>,
}

fn reader(bytes: &[u8]) -> Result<ImageReader<Cursor<&[u8]>>> {
    Ok(ImageReader::new(Cursor::new(bytes)).with_guessed_format()?)
}

/// Long side SVGs (stickers, logos) are rasterised to: sharp up to about a 2K-wide sticker.
// shortcut: fixed raster size, re-rasterise at the layer's output size if huge stickers look soft.
const SVG_SIDE: f32 = 2048.0;

fn is_svg(bytes: &[u8]) -> bool {
    let head = String::from_utf8_lossy(&bytes[..bytes.len().min(512)]).to_ascii_lowercase();
    head.contains("<svg")
}

/// SVG drawn so its long side is `side` px (straight, not premultiplied, alpha).
fn rasterize_svg(bytes: &[u8], side: f32) -> Result<DynamicImage> {
    let tree = resvg::usvg::Tree::from_data(bytes, &resvg::usvg::Options::default()).context("SVG no válido")?;
    let size = tree.size();
    let k = side / size.width().max(size.height());
    let (w, h) = ((size.width() * k).round().max(1.0) as u32, (size.height() * k).round().max(1.0) as u32);
    let mut pix = resvg::tiny_skia::Pixmap::new(w, h).context("SVG demasiado grande")?;
    resvg::render(&tree, resvg::tiny_skia::Transform::from_scale(k, k), &mut pix.as_mut());
    let rgba = pix.pixels().iter().flat_map(|p| {
        let c = p.demultiply();
        [c.red(), c.green(), c.blue(), c.alpha()]
    });
    Ok(DynamicImage::ImageRgba8(RgbaImage::from_raw(w, h, rgba.collect()).context("SVG")?))
}

fn open(bytes: &[u8]) -> Result<DynamicImage> {
    if is_svg(bytes) {
        return rasterize_svg(bytes, SVG_SIDE);
    }
    let mut dec = reader(bytes)?
        .into_decoder()
        .context("formato no soportado")?;
    let orientation = dec.orientation()?;
    let mut img = DynamicImage::from_decoder(dec)?;
    img.apply_orientation(orientation);
    Ok(img)
}

pub fn decode_image(bytes: Vec<u8>) -> Result<DecodedImage> {
    let img = open(&bytes)?.into_rgba8();
    Ok(DecodedImage { width: img.width(), height: img.height(), rgba: img.into_raw() })
}

/// PNG (keeps alpha) whose longest side is at most `max_side`.
pub fn thumbnail(bytes: Vec<u8>, max_side: u32) -> Result<Vec<u8>> {
    let thumb = if is_svg(&bytes) {
        rasterize_svg(&bytes, max_side as f32)?
    } else {
        open(&bytes)?.thumbnail(max_side, max_side)
    };
    let mut out = Cursor::new(Vec::new());
    thumb.write_to(&mut out, ImageFormat::Png)?;
    Ok(out.into_inner())
}

pub fn image_info(bytes: Vec<u8>) -> Result<ImageInfo> {
    let r = reader(&bytes)?;
    let format = r.format().map(|f| format!("{f:?}").to_uppercase()).unwrap_or_default();
    let mut dec = r.into_decoder().context("formato no soportado")?;
    let (w, h) = dec.dimensions();
    // Orientations 5-8 swap width and height.
    let swapped = matches!(
        dec.orientation()?,
        image::metadata::Orientation::Rotate90
            | image::metadata::Orientation::Rotate270
            | image::metadata::Orientation::Rotate90FlipH
            | image::metadata::Orientation::Rotate270FlipH
    );
    let (width, height) = if swapped { (h, w) } else { (w, h) };
    Ok(ImageInfo { width, height, format, exif: read_exif(&bytes) })
}

fn read_exif(bytes: &[u8]) -> Vec<ExifField> {
    let Ok(exif) = exif::Reader::new().read_from_container(&mut Cursor::new(bytes)) else {
        return Vec::new();
    };
    exif.fields()
        .filter(|f| f.ifd_num == exif::In::PRIMARY)
        .filter(|f| !matches!(f.value, exif::Value::Undefined(..)))
        .map(|f| ExifField {
            tag: f.tag.to_string(),
            value: f.display_value().with_unit(&exif).to_string(),
        })
        .collect()
}

/// Encode RGBA8 pixels. See [crate::api::export::encode_rgba] for formats; PNG is not optimised here.
pub fn encode_image(rgba: Vec<u8>, width: u32, height: u32, format: String, quality: u8) -> Result<Vec<u8>> {
    let img = RgbaImage::from_raw(width, height, rgba).context("tamaño de píxeles inválido")?;
    crate::api::export::encode_rgba(&img, &crate::api::export::EncodeOptions { format, quality, optimize_png: false })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample() -> (Vec<u8>, u32, u32) {
        // 3x2: opaque red, transparent, half-transparent black, ...
        let px = [[255, 0, 0, 255], [0, 0, 0, 0], [0, 0, 0, 128], [0, 255, 0, 255], [0, 0, 255, 255], [10, 20, 30, 255]];
        (px.concat(), 3, 2)
    }

    #[test]
    fn svg_rasterises_with_alpha() {
        let svg = br##"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 20 10"><rect width="10" height="10" fill="#ff0000"/></svg>"##;
        let d = decode_image(svg.to_vec()).unwrap();
        assert_eq!((d.width, d.height), (2048, 1024));
        assert_eq!(&d.rgba[..4], &[255, 0, 0, 255]); // left half red
        assert_eq!(d.rgba[(1024 * 2048 - 1) * 4 + 3], 0); // right half transparent
        let t = thumbnail(svg.to_vec(), 64).unwrap();
        let t = image::load_from_memory(&t).unwrap();
        assert_eq!((t.width(), t.height()), (64, 32));
    }

    #[test]
    fn png_roundtrip_keeps_pixels() {
        let (rgba, w, h) = sample();
        let png = encode_image(rgba.clone(), w, h, "png".into(), 90).unwrap();
        let back = decode_image(png.clone()).unwrap();
        assert_eq!((back.width, back.height), (w, h));
        assert_eq!(back.rgba, rgba);
        let info = image_info(png).unwrap();
        assert_eq!((info.width, info.height, info.format.as_str()), (3, 2, "PNG"));
    }

    #[test]
    fn jpeg_flattens_alpha_on_white() {
        let (rgba, w, h) = sample();
        let back = decode_image(encode_image(rgba, w, h, "jpg".into(), 100).unwrap()).unwrap();
        let px = |i: usize| &back.rgba[i * 4..i * 4 + 3];
        assert!(px(1).iter().all(|&c| c > 240), "transparent became white");
        assert!(px(2).iter().all(|&c| (110..=145).contains(&c)), "half alpha black became grey");
    }

    #[test]
    fn unknown_format_errors() {
        let (rgba, w, h) = sample();
        assert!(encode_image(rgba, w, h, "xyz".into(), 90).is_err());
        assert!(decode_image(vec![1, 2, 3]).is_err());
    }
}
