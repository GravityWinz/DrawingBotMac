use super::*;

#[repr(C)]
#[derive(Clone, Copy)]
pub struct Range {
    pub offset: u32,
    pub count: u32,
}

impl Range {
    fn get<T>(self, values: &[T]) -> Option<&[T]> {
        let start = self.offset as usize;
        values.get(start..start.checked_add(self.count as usize)?)
    }
}

#[repr(C)]
pub struct PenRecord {
    id: Range,
    color: Range,
    width_mm: f64,
}

#[repr(C)]
pub struct StrokeRecord {
    id: Range,
    group_id: Range,
    pen_index: u32,
    segments: Range,
}

pub struct SvgOutput(Vec<u8>);

unsafe fn borrowed<'a, T>(pointer: *const T, count: usize) -> Option<&'a [T]> {
    if count == 0 {
        return Some(&[]);
    }
    if pointer.is_null() {
        return None;
    }
    Some(unsafe { std::slice::from_raw_parts(pointer, count) })
}

fn text(range: Range, bytes: &[u8]) -> Option<&str> {
    std::str::from_utf8(range.get(bytes)?).ok()
}

/// # Safety
/// Input arrays must be readable, live and correctly aligned for the supplied
/// counts. Output must be writable and disjoint from the inputs.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dbm_svg_export(
    width_mm: f64,
    height_mm: f64,
    pens: *const PenRecord,
    pen_count: usize,
    strokes: *const StrokeRecord,
    stroke_count: usize,
    segments: *const Segment,
    segment_count: usize,
    strings: *const u8,
    string_count: usize,
    output: *mut *mut SvgOutput,
) -> i32 {
    if output.is_null() {
        return 1;
    }
    unsafe { output.write(std::ptr::null_mut()) };
    if pen_count > MAX_PENS
        || stroke_count > MAX_SEGMENTS
        || segment_count > MAX_SEGMENTS
        || string_count > MAX_SEGMENTS * 256 + MAX_PENS * 135
    {
        return 2;
    }
    let result = std::panic::catch_unwind(|| {
        let pens = unsafe { borrowed(pens, pen_count) }.ok_or(ExportError::InvalidDrawing)?;
        let strokes =
            unsafe { borrowed(strokes, stroke_count) }.ok_or(ExportError::InvalidDrawing)?;
        let segments =
            unsafe { borrowed(segments, segment_count) }.ok_or(ExportError::InvalidDrawing)?;
        let strings =
            unsafe { borrowed(strings, string_count) }.ok_or(ExportError::InvalidDrawing)?;
        let pens = pens
            .iter()
            .map(|pen| {
                Some(Pen {
                    id: text(pen.id, strings)?,
                    color: text(pen.color, strings)?,
                    width_mm: pen.width_mm,
                })
            })
            .collect::<Option<Vec<_>>>()
            .ok_or(ExportError::InvalidDrawing)?;
        let mut next_offset = 0;
        let mut drawings = Vec::with_capacity(stroke_count);
        for stroke in strokes {
            if stroke.segments.offset as usize != next_offset {
                return Err(ExportError::InvalidDrawing);
            }
            let data = stroke
                .segments
                .get(segments)
                .ok_or(ExportError::InvalidDrawing)?;
            next_offset += data.len();
            drawings.push(Stroke {
                id: text(stroke.id, strings).ok_or(ExportError::InvalidDrawing)?,
                group_id: if stroke.group_id.count == 0 {
                    None
                } else {
                    Some(text(stroke.group_id, strings).ok_or(ExportError::InvalidDrawing)?)
                },
                pen_index: stroke.pen_index as usize,
                segments: data,
            });
        }
        if next_offset != segments.len() {
            return Err(ExportError::InvalidDrawing);
        }
        export_svg(width_mm, height_mm, &pens, &drawings)
    });
    match result {
        Ok(Ok(svg)) => {
            unsafe { output.write(Box::into_raw(Box::new(SvgOutput(svg)))) };
            0
        }
        Ok(Err(ExportError::InvalidDrawing)) => 1,
        Ok(Err(ExportError::ResourceLimit)) => 2,
        Err(_) => 3,
    }
}

/// # Safety
/// Output must be a live handle and count a writable, disjoint size slot.
/// The returned byte borrow is valid until the handle is closed.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dbm_svg_bytes(output: *const SvgOutput, count: *mut usize) -> *const u8 {
    if count.is_null() {
        return std::ptr::null();
    }
    unsafe { count.write(0) };
    let Some(output) = (unsafe { output.as_ref() }) else {
        return std::ptr::null();
    };
    unsafe { count.write(output.0.len()) };
    output.0.as_ptr()
}

/// # Safety
/// Close an owned live result exactly once. NULL is accepted.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dbm_svg_close(output: *mut SvgOutput) {
    if !output.is_null() {
        drop(unsafe { Box::from_raw(output) });
    }
}
