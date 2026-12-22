use base64::Engine;
use serde::{
    Deserialize, Deserializer,
    de::{self, DeserializeSeed, MapAccess, SeqAccess, Visitor},
};
use serde_json::value::RawValue;
use sha2::{Digest, Sha256};
use std::{collections::HashSet, fmt};

const MAX_DOCUMENT_BYTES: usize = 256 * 1024 * 1024;
const MAX_SOURCE_BYTES: usize = 64 * 1024 * 1024;
const MAX_SEGMENTS: usize = 500_000;
const MAX_SAFE_INTEGER: i64 = 9_007_199_254_740_991;

#[derive(Debug, PartialEq, Eq)]
pub enum Error {
    UnsupportedVersion,
    InvalidDocument,
    ResourceLimit,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct Envelope<'a> {
    project_version: u32,
    #[serde(borrow)]
    accepted: Option<&'a RawValue>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct Accepted<'a> {
    run_id: String,
    input: Input<'a>,
    engine_provenance: EngineProvenance,
    working_raster: Raster,
    #[serde(borrow)]
    strokes: &'a RawValue,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct Input<'a> {
    contract_version: u32,
    #[serde(borrow)]
    source: Source<'a>,
    paper: Paper,
    generator: Generator,
    preset: Option<VersionedID>,
    #[serde(rename = "settings", deserialize_with = "validate_settings")]
    _settings: (),
    seed: i64,
    #[serde(deserialize_with = "pens")]
    pens: Vec<Pen>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct Source<'a> {
    media_type: String,
    width_px: u32,
    height_px: u32,
    orientation: u8,
    sha256: String,
    #[serde(borrow)]
    bytes_base64: std::borrow::Cow<'a, str>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct Paper {
    width_mm: f64,
    height_mm: f64,
    margins_mm: Margins,
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Margins {
    top: f64,
    right: f64,
    bottom: f64,
    left: f64,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct Generator {
    id: String,
    version: String,
    settings_schema_version: u32,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct VersionedID {
    id: String,
    version: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct Pen {
    id: String,
    color: String,
    width_mm: f64,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct EngineProvenance {
    reference_commit: String,
    dirty: bool,
    build_inputs_sha256: Option<String>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct Raster {
    width_px: u32,
    height_px: u32,
    clip_rect_px: Rect,
    image_rect_px: Rect,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Rect {
    x: u32,
    y: u32,
    width: u32,
    height: u32,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct Stroke<'a> {
    id: String,
    pen_id: String,
    group_id: String,
    provenance: StrokeProvenance,
    #[serde(borrow)]
    segments: &'a RawValue,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct StrokeProvenance {
    source_path_id: String,
    assignment: String,
}

pub fn validate(data: &[u8]) -> Result<(), Error> {
    if data.len() > MAX_DOCUMENT_BYTES {
        return Err(Error::ResourceLimit);
    }
    let envelope: Envelope = serde_json::from_slice(data).map_err(|_| Error::InvalidDocument)?;
    if envelope.project_version != 1 {
        return Err(Error::UnsupportedVersion);
    }
    let raw = envelope.accepted.ok_or(Error::InvalidDocument)?;
    let accepted: Accepted = serde_json::from_str(raw.get()).map_err(|_| Error::InvalidDocument)?;
    let input = &accepted.input;
    let paper = &input.paper;
    let source = &input.source;
    let raster = &accepted.working_raster;
    let engine = &accepted.engine_provenance;
    let margins = &paper.margins_mm;
    if input.contract_version != 1
        || !valid_uuid(&accepted.run_id)
        || !id(&input.generator.id)
        || !id(&input.generator.version)
        || input.generator.settings_schema_version == 0
        || input
            .preset
            .as_ref()
            .is_some_and(|value| !id(&value.id) || !id(&value.version))
        || !(-MAX_SAFE_INTEGER..=MAX_SAFE_INTEGER).contains(&input.seed)
        || !(1.0..=10_000.0).contains(&paper.width_mm)
        || !(1.0..=10_000.0).contains(&paper.height_mm)
        || [margins.top, margins.right, margins.bottom, margins.left]
            .iter()
            .any(|n| !n.is_finite() || *n < 0.0)
        || paper.width_mm - margins.left - margins.right < 1.0
        || paper.height_mm - margins.top - margins.bottom < 1.0
        || !hex(&engine.reference_commit, 40)
        || (engine.dirty && engine.build_inputs_sha256.is_none())
        || engine
            .build_inputs_sha256
            .as_ref()
            .is_some_and(|hash| !hex(hash, 64))
        || !(1..=3072).contains(&raster.width_px)
        || !(1..=3072).contains(&raster.height_px)
        || !raster
            .clip_rect_px
            .inside(0, 0, raster.width_px, raster.height_px)
        || !raster.image_rect_px.inside(
            raster.clip_rect_px.x,
            raster.clip_rect_px.y,
            raster.clip_rect_px.width,
            raster.clip_rect_px.height,
        )
    {
        return Err(Error::InvalidDocument);
    }
    if !matches!(source.media_type.as_str(), "image/jpeg" | "image/png")
        || !(1..=8192).contains(&source.width_px)
        || !(1..=8192).contains(&source.height_px)
        || u64::from(source.width_px) * u64::from(source.height_px) > 32_000_000
        || !(1..=8).contains(&source.orientation)
        || !hex(&source.sha256, 64)
    {
        return Err(Error::InvalidDocument);
    }
    if source.bytes_base64.len() > MAX_SOURCE_BYTES.div_ceil(3) * 4 {
        return Err(Error::ResourceLimit);
    }
    let bytes = base64::engine::general_purpose::STANDARD
        .decode(source.bytes_base64.as_bytes())
        .map_err(|_| Error::InvalidDocument)?;
    if bytes.len() > MAX_SOURCE_BYTES {
        return Err(Error::ResourceLimit);
    }
    if format!("{:x}", Sha256::digest(&bytes)) != source.sha256
        || (source.media_type == "image/png" && !bytes.starts_with(b"\x89PNG\r\n\x1a\n"))
        || (source.media_type == "image/jpeg" && !bytes.starts_with(b"\xff\xd8"))
    {
        return Err(Error::InvalidDocument);
    }

    let mut pen_ids = HashSet::new();
    if input.pens.is_empty()
        || input.pens.iter().any(|pen| {
            !id(&pen.id)
                || !pen_ids.insert(pen.id.as_str())
                || !(0.05..=5.0).contains(&pen.width_mm)
                || !valid_color(&pen.color)
        })
    {
        return Err(Error::InvalidDocument);
    }

    let mut decoder = serde_json::Deserializer::from_str(accepted.strokes.get());
    Strokes {
        pen_ids: &pen_ids,
        width: paper.width_mm,
        height: paper.height_mm,
    }
    .deserialize(&mut decoder)
    .map_err(|_| Error::InvalidDocument)?;
    decoder.end().map_err(|_| Error::InvalidDocument)
}

impl Rect {
    fn inside(&self, x: u32, y: u32, width: u32, height: u32) -> bool {
        self.width > 0
            && self.height > 0
            && self.x >= x
            && self.y >= y
            && u64::from(self.x) + u64::from(self.width) <= u64::from(x) + u64::from(width)
            && u64::from(self.y) + u64::from(self.height) <= u64::from(y) + u64::from(height)
    }
}

fn id(value: &str) -> bool {
    !value.is_empty() && value.len() <= 128
}
fn hex(value: &str, size: usize) -> bool {
    value.len() == size
        && value
            .bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
}
fn valid_color(value: &str) -> bool {
    value.len() == 7 && value.starts_with('#') && value[1..].bytes().all(|b| b.is_ascii_hexdigit())
}
fn valid_uuid(value: &str) -> bool {
    value.len() == 36
        && value.bytes().enumerate().all(|(index, b)| {
            if [8, 13, 18, 23].contains(&index) {
                b == b'-'
            } else {
                b.is_ascii_hexdigit()
            }
        })
}

fn pens<'de, D: Deserializer<'de>>(decoder: D) -> Result<Vec<Pen>, D::Error> {
    struct Pens;
    impl<'de> Visitor<'de> for Pens {
        type Value = Vec<Pen>;
        fn expecting(&self, f: &mut fmt::Formatter) -> fmt::Result {
            f.write_str("up to 64 pens")
        }
        fn visit_seq<A: SeqAccess<'de>>(self, mut seq: A) -> Result<Self::Value, A::Error> {
            let mut pens = Vec::new();
            while let Some(pen) = seq.next_element()? {
                if pens.len() == 64 {
                    return Err(de::Error::custom("too many pens"));
                }
                pens.push(pen);
            }
            Ok(pens)
        }
    }
    decoder.deserialize_seq(Pens)
}

fn validate_settings<'de, D: Deserializer<'de>>(decoder: D) -> Result<(), D::Error> {
    struct Settings;
    impl<'de> Visitor<'de> for Settings {
        type Value = ();
        fn expecting(&self, f: &mut fmt::Formatter) -> fmt::Result {
            f.write_str("unique scalar settings")
        }
        fn visit_map<A: MapAccess<'de>>(self, mut map: A) -> Result<(), A::Error> {
            let mut keys = HashSet::new();
            while let Some(key) = map.next_key::<String>()? {
                if !id(&key) || !keys.insert(key) {
                    return Err(de::Error::custom("invalid setting key"));
                }
                let raw = map.next_value::<&RawValue>()?;
                if raw.get().starts_with(['{', '[']) {
                    return Err(de::Error::custom("expected scalar"));
                }
                let scalar: serde_json::Value =
                    serde_json::from_str(raw.get()).map_err(de::Error::custom)?;
                match scalar {
                    serde_json::Value::Bool(_) | serde_json::Value::String(_) => (),
                    serde_json::Value::Number(n) => {
                        if let Some(n) = n.as_i64() {
                            if !(-MAX_SAFE_INTEGER..=MAX_SAFE_INTEGER).contains(&n) {
                                return Err(de::Error::custom("unsafe integer"));
                            }
                        } else if n.as_u64().is_some() {
                            return Err(de::Error::custom("unsafe integer"));
                        }
                    }
                    _ => return Err(de::Error::custom("expected scalar")),
                }
            }
            Ok(())
        }
    }
    decoder.deserialize_map(Settings)
}

struct Strokes<'a> {
    pen_ids: &'a HashSet<&'a str>,
    width: f64,
    height: f64,
}
impl<'de> DeserializeSeed<'de> for Strokes<'_> {
    type Value = ();
    fn deserialize<D: Deserializer<'de>>(self, decoder: D) -> Result<(), D::Error> {
        decoder.deserialize_seq(self)
    }
}
impl<'de> Visitor<'de> for Strokes<'_> {
    type Value = ();
    fn expecting(&self, f: &mut fmt::Formatter) -> fmt::Result {
        f.write_str("bounded stroke sequence")
    }
    fn visit_seq<A: SeqAccess<'de>>(self, mut seq: A) -> Result<(), A::Error> {
        let mut count = 0;
        let mut ids = HashSet::new();
        while let Some(raw) = seq.next_element::<&RawValue>()? {
            let stroke: Stroke = serde_json::from_str(raw.get()).map_err(de::Error::custom)?;
            if !id(&stroke.id)
                || !ids.insert(stroke.id)
                || !self.pen_ids.contains(stroke.pen_id.as_str())
                || !id(&stroke.group_id)
                || !id(&stroke.provenance.source_path_id)
                || !id(&stroke.provenance.assignment)
            {
                return Err(de::Error::custom("invalid stroke"));
            }
            let mut decoder = serde_json::Deserializer::from_str(stroke.segments.get());
            let segments = Segments {
                width: self.width,
                height: self.height,
                remaining: MAX_SEGMENTS - count,
            }
            .deserialize(&mut decoder)
            .map_err(de::Error::custom)?;
            count += segments;
        }
        Ok(())
    }
}

struct Segments {
    width: f64,
    height: f64,
    remaining: usize,
}
impl<'de> DeserializeSeed<'de> for Segments {
    type Value = usize;
    fn deserialize<D: Deserializer<'de>>(self, decoder: D) -> Result<usize, D::Error> {
        decoder.deserialize_seq(self)
    }
}
impl<'de> Visitor<'de> for Segments {
    type Value = usize;
    fn expecting(&self, f: &mut fmt::Formatter) -> fmt::Result {
        f.write_str("nonempty bounded segment sequence")
    }
    fn visit_seq<A: SeqAccess<'de>>(self, mut seq: A) -> Result<usize, A::Error> {
        let mut count = 0;
        while let Some([x1, y1, x2, y2]) = seq.next_element::<[f64; 4]>()? {
            if count == self.remaining
                || !(0.0..=self.width).contains(&x1)
                || !(0.0..=self.width).contains(&x2)
                || !(0.0..=self.height).contains(&y1)
                || !(0.0..=self.height).contains(&y2)
            {
                return Err(de::Error::custom("invalid segment"));
            }
            count += 1;
        }
        if count == 0 {
            return Err(de::Error::custom("empty stroke"));
        }
        Ok(count)
    }
}

/// # Safety
/// Bytes must reference readable storage of the specified length for the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dbm_project_validate(bytes: *const u8, count: usize) -> i32 {
    if bytes.is_null() || count == 0 {
        return 1;
    }
    if count > MAX_DOCUMENT_BYTES {
        return 3;
    }
    match std::panic::catch_unwind(|| validate(unsafe { std::slice::from_raw_parts(bytes, count) }))
    {
        Ok(Ok(())) => 0,
        Ok(Err(Error::UnsupportedVersion)) => 2,
        Ok(Err(Error::ResourceLimit)) => 3,
        _ => 1,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    const FIXTURE: &[u8] = include_bytes!("../../../docs/fixtures/project-v1.json");

    #[test]
    fn valid_and_invalid_contract_fixtures() {
        assert_eq!(validate(FIXTURE), Ok(()));
        let original: serde_json::Value = serde_json::from_slice(FIXTURE).unwrap();
        for (pointer, value) in [
            ("/projectVersion", serde_json::json!(2)),
            (
                "/accepted/input/source/sha256",
                serde_json::json!("0".repeat(64)),
            ),
            ("/accepted/input/source/bytesBase64", serde_json::json!("!")),
            ("/accepted/input/source/widthPx", serde_json::json!(8193)),
            ("/accepted/input/source/orientation", serde_json::json!(0)),
            (
                "/accepted/input/seed",
                serde_json::json!(-9007199254740992_i64),
            ),
            (
                "/accepted/input/paper/marginsMm/left",
                serde_json::json!(94),
            ),
            ("/accepted/input/pens/1/id", serde_json::json!("gray")),
            ("/accepted/strokes/0/penId", serde_json::json!("missing")),
            ("/accepted/strokes/1/id", serde_json::json!("stroke-1")),
            ("/accepted/strokes/0/segments", serde_json::json!([])),
            ("/accepted/strokes/0/segments/0/2", serde_json::json!(100.5)),
            (
                "/accepted/workingRaster/imageRectPx/x",
                serde_json::json!(0),
            ),
        ] {
            let mut changed = original.clone();
            *changed.pointer_mut(pointer).unwrap() = value;
            let expected = if pointer == "/projectVersion" {
                Error::UnsupportedVersion
            } else {
                Error::InvalidDocument
            };
            assert_eq!(
                validate(&serde_json::to_vec(&changed).unwrap()),
                Err(expected),
                "{pointer}"
            );
        }
        let duplicate = std::str::from_utf8(FIXTURE).unwrap().replace(
            "\"projectVersion\": 1,",
            "\"projectVersion\": 1, \"projectVersion\": 1,",
        );
        assert_eq!(validate(duplicate.as_bytes()), Err(Error::InvalidDocument));
        let duplicate_settings = std::str::from_utf8(FIXTURE)
            .unwrap()
            .replace("\"settings\": {}", "\"settings\": {\"a\": 1, \"a\": 2}");
        assert_eq!(
            validate(duplicate_settings.as_bytes()),
            Err(Error::InvalidDocument)
        );
        assert_eq!(
            validate(&FIXTURE[..FIXTURE.len() - 3]),
            Err(Error::InvalidDocument)
        );
    }
}
