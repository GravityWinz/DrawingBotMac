use drawing_engine::{
    DrawingArea, DrawingPadding, PlotPath, PlotRequest, PlotResult, RasterPolicy, RasterSettings,
    RescaleMode, plot,
};
use std::ffi::{CStr, c_char};
use std::panic::catch_unwind;
use std::ptr;

const BATCH_CAPACITY: usize = 4096;

#[repr(i32)]
#[derive(Debug, PartialEq)]
#[cfg_attr(feature = "uniffi-probe", derive(uniffi::Error))]
pub enum PlotError {
    InvalidInput = 1,
    SourceUnavailable = 2,
    ResourceLimit = 3,
    EngineFailed = 4,
    Cancelled = 5,
}

impl std::fmt::Display for PlotError {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        formatter.write_str(match self {
            Self::InvalidInput => "Invalid source path, batch capacity, or line limit",
            Self::SourceUnavailable => "Source image could not be opened or decoded",
            Self::ResourceLimit => "Source or geometry exceeds the probe's limits",
            Self::EngineFailed => "The plotting engine did not complete",
            Self::Cancelled => "The run was canceled",
        })
    }
}

impl std::error::Error for PlotError {}

#[repr(C)]
#[derive(Debug, Clone, Copy, PartialEq)]
#[cfg_attr(feature = "uniffi-probe", derive(uniffi::Record))]
pub struct Segment {
    pub x1: f64,
    pub y1: f64,
    pub x2: f64,
    pub y2: f64,
    pub stroke_index: u32,
    pub segment_offset: u32,
}

struct Plot {
    paths: Vec<PlotPath>,
    stroke_index: usize,
    segment_offset: usize,
}

impl Plot {
    fn open(path: &str, line_limit: u32) -> Result<Self, PlotError> {
        if path.is_empty() || !(1..=240_000).contains(&line_limit) {
            return Err(PlotError::InvalidInput);
        }

        validate_source(path)?;

        let request = PlotRequest {
            request_version: "1.0".into(),
            pfm_id: "sketch-lines".into(),
            source_asset: path.into(),
            drawing_area: DrawingArea {
                width: 594.0,
                height: 420.0,
                units: "mm".into(),
                scaling_mode: "fit-with-padding".into(),
                padding: DrawingPadding {
                    top: 10.0,
                    right: 10.0,
                    bottom: 10.0,
                    left: 10.0,
                },
            },
            raster: RasterSettings {
                policy: RasterPolicy::Parity,
                target_pen_width: 0.20,
                rescale_mode: RescaleMode::NormalQuality,
                import_dpi: 150.0,
            },
            preprocessing: Default::default(),
            settings: serde_json::json!({
                "lineMaxLimit": line_limit,
                "minLineLength": 5,
                "maxLineLength": 120,
                "optimisePathOrder": false,
                "plottingResolution": 1.0,
                "randomSeed": 0,
            }),
        };
        let result = catch_unwind(|| plot(&request))
            .map_err(|_| PlotError::EngineFailed)?
            .map_err(map_engine_error)?;
        Self::from_result(result, line_limit)
    }

    fn from_result(result: PlotResult, line_limit: u32) -> Result<Self, PlotError> {
        if result
            .warnings
            .iter()
            .any(|warning| warning.contains("segment safety budget"))
        {
            return Err(PlotError::ResourceLimit);
        }
        let paths: Vec<_> = result
            .paths
            .into_iter()
            .filter(|path| !path.segments.is_empty())
            .collect();
        let segment_count = paths
            .iter()
            .try_fold(0usize, |count, path| count.checked_add(path.segments.len()));
        if !matches!(segment_count, Some(count) if count <= line_limit as usize) {
            return Err(PlotError::ResourceLimit);
        }
        Ok(Self {
            paths,
            stroke_index: 0,
            segment_offset: 0,
        })
    }
}

fn validate_source(path: &str) -> Result<(), PlotError> {
    let source = std::fs::metadata(path).map_err(|_| PlotError::SourceUnavailable)?;
    if !source.is_file() {
        return Err(PlotError::SourceUnavailable);
    }
    if source.len() > 64 * 1024 * 1024 {
        return Err(PlotError::ResourceLimit);
    }
    let reader = image::io::Reader::open(path).map_err(|_| PlotError::SourceUnavailable)?;
    let (width, height) = reader
        .into_dimensions()
        .map_err(|_| PlotError::SourceUnavailable)?;
    if width == 0
        || height == 0
        || width > 8192
        || height > 8192
        || u64::from(width) * u64::from(height) > 32_000_000
    {
        return Err(PlotError::ResourceLimit);
    }
    Ok(())
}

fn map_engine_error(error: drawing_engine::EngineError) -> PlotError {
    match error.code.as_str() {
        "source_asset_not_found" | "source_asset_open_failed" | "source_asset_decode_failed" => {
            PlotError::SourceUnavailable
        }
        "native_cancelled" => PlotError::Cancelled,
        _ => PlotError::EngineFailed,
    }
}

mod native;

impl Iterator for Plot {
    type Item = Segment;

    fn next(&mut self) -> Option<Self::Item> {
        let path = self.paths.get(self.stroke_index)?;
        let raw = &path.segments[self.segment_offset];
        let segment = Segment {
            x1: raw.x1,
            y1: raw.y1,
            x2: raw.x2,
            y2: raw.y2,
            stroke_index: self.stroke_index as u32,
            segment_offset: self.segment_offset as u32,
        };
        self.segment_offset += 1;
        if self.segment_offset == path.segments.len() {
            self.stroke_index += 1;
            self.segment_offset = 0;
        }
        Some(segment)
    }
}

/// # Safety
/// Non-null arguments must point to a readable C string and writable result slot.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dbm_plot_open(
    path: *const c_char,
    line_limit: u32,
    out_plot: *mut *mut DBMPlot,
) -> i32 {
    if out_plot.is_null() {
        return PlotError::InvalidInput as i32;
    }
    unsafe { out_plot.write(ptr::null_mut()) };
    if path.is_null() {
        return PlotError::InvalidInput as i32;
    }
    let Ok(path) = unsafe { CStr::from_ptr(path) }.to_str() else {
        return PlotError::InvalidInput as i32;
    };
    match Plot::open(path, line_limit) {
        Ok(plot) => {
            unsafe { out_plot.write(Box::into_raw(Box::new(DBMPlot(plot)))) };
            0
        }
        Err(error) => error as i32,
    }
}

pub struct DBMPlot(Plot);

/// # Safety
/// A non-null plot must be a live handle with exclusive access. Non-null output
/// pointers must reference writable, disjoint storage when capacity is in range.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dbm_plot_next(
    plot: *mut DBMPlot,
    out_segments: *mut Segment,
    capacity: usize,
    out_count: *mut usize,
) -> i32 {
    if out_count.is_null() {
        return PlotError::InvalidInput as i32;
    }
    unsafe { out_count.write(0) };
    if out_segments.is_null() || !(1..=BATCH_CAPACITY).contains(&capacity) {
        return PlotError::InvalidInput as i32;
    }
    let Some(plot) = (unsafe { plot.as_mut() }) else {
        return PlotError::InvalidInput as i32;
    };
    for (index, record) in plot.0.by_ref().take(capacity).enumerate() {
        unsafe { out_segments.add(index).write(record) };
        unsafe { out_count.write(index + 1) };
    }
    0
}

/// # Safety
/// Pass NULL or a handle from a successful open exactly once with exclusive access.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dbm_plot_close(plot: *mut DBMPlot) {
    if !plot.is_null() {
        drop(unsafe { Box::from_raw(plot) });
    }
}

#[cfg(feature = "uniffi-probe")]
mod comparison;

#[cfg(feature = "uniffi-probe")]
uniffi::setup_scaffolding!();

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn open_clears_handle_on_error() {
        let mut handle = ptr::dangling_mut::<DBMPlot>();
        let status = unsafe { dbm_plot_open(ptr::null(), 1200, &mut handle) };
        assert_eq!(status, PlotError::InvalidInput as i32);
        assert!(handle.is_null());
        unsafe { dbm_plot_close(handle) };
    }

    #[test]
    fn oversized_pull_does_not_advance_cursor() {
        let raw = drawing_engine::LineSegment {
            x1: 1.0,
            y1: 2.0,
            x2: 3.0,
            y2: 4.0,
            sampled_color: None,
        };
        let paths = ["first", "second"].map(|id| PlotPath {
            id: id.into(),
            pen_id: None,
            pfm_pen_index: None,
            group_id: None,
            assignment_source: None,
            sampled_color: None,
            dark_sampled_luminance: None,
            closed: false,
            can_reverse: false,
            capabilities: Default::default(),
            segments: vec![raw.clone(), raw.clone()],
        });
        let mut handle = DBMPlot(Plot {
            paths: paths.into(),
            stroke_index: 0,
            segment_offset: 0,
        });
        let mut output = [std::mem::MaybeUninit::<Segment>::uninit(); 3];
        let pointer = output.as_mut_ptr().cast();
        let mut count = usize::MAX;

        let status = unsafe { dbm_plot_next(&mut handle, pointer, BATCH_CAPACITY + 1, &mut count) };
        assert_eq!(status, PlotError::InvalidInput as i32);
        assert_eq!(count, 0);
        let status = unsafe { dbm_plot_next(&mut handle, pointer, output.len(), &mut count) };
        assert_eq!(status, 0);
        assert_eq!(count, 3);
        assert_eq!(unsafe { output[0].assume_init() }.stroke_index, 0);
        assert_eq!(unsafe { output[1].assume_init() }.segment_offset, 1);
        assert_eq!(unsafe { output[2].assume_init() }.stroke_index, 1);
        assert_eq!(unsafe { output[2].assume_init() }.segment_offset, 0);
        let status = unsafe { dbm_plot_next(&mut handle, pointer, output.len(), &mut count) };
        assert_eq!(status, 0);
        assert_eq!(count, 1);
        assert_eq!(unsafe { output[0].assume_init() }.segment_offset, 1);
        for _ in 0..2 {
            let status = unsafe { dbm_plot_next(&mut handle, pointer, output.len(), &mut count) };
            assert_eq!(status, 0);
            assert_eq!(count, 0);
        }
    }
}
