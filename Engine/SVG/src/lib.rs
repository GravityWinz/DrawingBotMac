use std::collections::HashSet;
use std::fmt::Write;

mod ffi;

pub const MAX_SEGMENTS: usize = 500_000;
pub const MAX_PENS: usize = 64;
const MAX_SVG_BYTES: usize = 256 * 1024 * 1024;

#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Segment {
    pub x1: f64,
    pub y1: f64,
    pub x2: f64,
    pub y2: f64,
}

pub struct Pen<'a> {
    pub id: &'a str,
    pub color: &'a str,
    pub width_mm: f64,
}

pub struct Stroke<'a> {
    pub id: &'a str,
    pub group_id: Option<&'a str>,
    pub pen_index: usize,
    pub segments: &'a [Segment],
}

#[derive(Debug, PartialEq)]
pub enum ExportError {
    InvalidDrawing,
    ResourceLimit,
}

/// Serializes millimetre geometry in pen order and original stroke order within
/// each pen. A disconnected segment starts a new subpath.
pub fn export_svg(
    width_mm: f64,
    height_mm: f64,
    pens: &[Pen<'_>],
    strokes: &[Stroke<'_>],
) -> Result<Vec<u8>, ExportError> {
    if !(1.0..=10_000.0).contains(&width_mm) || !(1.0..=10_000.0).contains(&height_mm) {
        return Err(ExportError::InvalidDrawing);
    }
    if pens.len() > MAX_PENS || strokes.len() > MAX_SEGMENTS {
        return Err(ExportError::ResourceLimit);
    }
    let mut pen_ids = HashSet::new();
    for pen in pens {
        if !valid_id(pen.id)
            || !pen_ids.insert(pen.id)
            || !(0.05..=5.0).contains(&pen.width_mm)
            || !valid_color(pen.color)
        {
            return Err(ExportError::InvalidDrawing);
        }
    }

    let mut stroke_ids = HashSet::new();
    let mut count = 0usize;
    // Index once by pen. Each bucket preserves emission order.
    let mut layers = vec![Vec::new(); pens.len()];
    for (index, stroke) in strokes.iter().enumerate() {
        if !valid_id(stroke.id)
            || !stroke_ids.insert(stroke.id)
            || stroke.group_id.is_some_and(|id| !valid_id(id))
            || stroke.segments.is_empty()
            || stroke.pen_index >= pens.len()
        {
            return Err(ExportError::InvalidDrawing);
        }
        count = count
            .checked_add(stroke.segments.len())
            .ok_or(ExportError::ResourceLimit)?;
        if count > MAX_SEGMENTS {
            return Err(ExportError::ResourceLimit);
        }
        layers[stroke.pen_index].push(index);
    }

    let width = number(width_mm);
    let height = number(height_mm);
    let mut svg = String::new();
    writeln!(
        svg,
        r#"<svg xmlns="http://www.w3.org/2000/svg" width="{width}mm" height="{height}mm" viewBox="0 0 {width} {height}">"#
    ).unwrap();

    for (pen_index, pen) in pens.iter().enumerate() {
        writeln!(
            svg,
            r#"  <g id="pen-{pen_index}" data-pen-id="{}" fill="none" stroke="{}" stroke-width="{}" stroke-linecap="round" stroke-linejoin="round">"#,
            attribute(pen.id), pen.color, number(pen.width_mm)
        ).unwrap();
        for &index in &layers[pen_index] {
            let stroke = &strokes[index];
            write!(
                svg,
                r#"    <path id="stroke-{index}" data-stroke-id="{}""#,
                attribute(stroke.id)
            )
            .unwrap();
            if let Some(group_id) = stroke.group_id {
                write!(svg, r#" data-group-id="{}""#, attribute(group_id)).unwrap();
            }
            svg.push_str(" d=\"");
            let mut previous = None;
            for segment in stroke.segments {
                if !(0.0..=width_mm).contains(&segment.x1)
                    || !(0.0..=width_mm).contains(&segment.x2)
                    || !(0.0..=height_mm).contains(&segment.y1)
                    || !(0.0..=height_mm).contains(&segment.y2)
                {
                    return Err(ExportError::InvalidDrawing);
                }
                let start = (segment.x1, segment.y1);
                if previous != Some(start) {
                    write!(svg, "M {} {} ", number(start.0), number(start.1)).unwrap();
                }
                write!(svg, "L {} {} ", number(segment.x2), number(segment.y2)).unwrap();
                previous = Some((segment.x2, segment.y2));
            }
            svg.pop(); // trailing path separator
            svg.push_str("\"/>\n");
            if svg.len() > MAX_SVG_BYTES {
                return Err(ExportError::ResourceLimit);
            }
        }
        svg.push_str("  </g>\n");
    }
    svg.push_str("</svg>\n");
    Ok(svg.into_bytes())
}

fn number(value: f64) -> String {
    if value == 0.0 {
        return "0".into();
    }
    // Debug formatting uses round-trip-safe binary64 decimals, including
    // scientific notation for tiny finite coordinates.
    format!("{value:?}")
}

fn valid_id(id: &str) -> bool {
    !id.is_empty() && id.len() <= 128 && id.chars().all(|ch| {
        matches!(ch, '\t' | '\n' | '\r' | '\u{20}'..='\u{d7ff}' | '\u{e000}'..='\u{fffd}' | '\u{10000}'..='\u{10ffff}')
    })
}

fn valid_color(color: &str) -> bool {
    color.len() == 7
        && color.starts_with('#')
        && color.as_bytes()[1..].iter().all(u8::is_ascii_hexdigit)
}

fn attribute(value: &str) -> String {
    let mut escaped = String::new();
    for ch in value.chars() {
        match ch {
            '&' => escaped.push_str("&amp;"),
            '"' => escaped.push_str("&quot;"),
            '<' => escaped.push_str("&lt;"),
            '>' => escaped.push_str("&gt;"),
            '\t' => escaped.push_str("&#9;"),
            '\n' => escaped.push_str("&#10;"),
            '\r' => escaped.push_str("&#13;"),
            _ => escaped.push(ch),
        }
    }
    escaped
}

#[cfg(test)]
mod tests {
    use super::*;

    fn segment(x1: f64, y1: f64, x2: f64, y2: f64) -> Segment {
        Segment { x1, y1, x2, y2 }
    }

    #[test]
    fn pen_layers_and_disconnected_segments_keep_order() {
        let pens = [
            Pen {
                id: "gray",
                color: "#A0A0A0",
                width_mm: 0.35,
            },
            Pen {
                id: "black",
                color: "#111111",
                width_mm: 0.5,
            },
        ];
        let strokes = [
            Stroke {
                id: "first & \"black\"",
                group_id: Some("group <one>"),
                pen_index: 1,
                segments: &[
                    segment(12.25, 21.0, 23.000000000000004, 24.5),
                    segment(25.0, 25.0, 30.0, 29.0),
                    segment(30.0, 29.0, 30.0, 29.0),
                ],
            },
            Stroke {
                id: "gray",
                group_id: Some("group <one>"),
                pen_index: 0,
                segments: &[segment(15.0, 20.0, 17.0, 21.5)],
            },
        ];
        let svg = String::from_utf8(export_svg(100.0, 80.0, &pens, &strokes).unwrap()).unwrap();
        assert!(svg.contains("width=\"100.0mm\" height=\"80.0mm\" viewBox=\"0 0 100.0 80.0\""));
        assert!(
            svg.find("data-stroke-id=\"gray\"").unwrap()
                < svg.find("data-stroke-id=\"first").unwrap()
        );
        assert!(svg.contains("first &amp; &quot;black&quot;"));
        assert!(svg.contains("group &lt;one&gt;"));
        assert!(svg.contains(
            "M 12.25 21.0 L 23.000000000000004 24.5 M 25.0 25.0 L 30.0 29.0 L 30.0 29.0"
        ));
        assert_eq!(svg.matches("<path ").count(), 2);
    }

    #[test]
    fn rejects_bad_geometry_and_accepts_empty_drawing() {
        let pens = [Pen {
            id: "black",
            color: "#000000",
            width_mm: 0.2,
        }];
        let invalid = [segment(f64::NAN, 0.0, 1.0, 1.0)];
        let strokes = [Stroke {
            id: "one",
            group_id: None,
            pen_index: 0,
            segments: &invalid,
        }];
        assert_eq!(
            export_svg(100.0, 80.0, &pens, &strokes),
            Err(ExportError::InvalidDrawing)
        );
        let bytes = export_svg(100.0, 80.0, &pens, &[]).unwrap();
        assert!(!String::from_utf8(bytes).unwrap().contains("<path "));
    }
}
