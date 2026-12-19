use super::{
    CStr, DBMPlot, DrawingArea, DrawingPadding, Plot, PlotError, PlotRequest, RasterPolicy,
    RasterSettings, RescaleMode, c_char, catch_unwind, map_engine_error, ptr, validate_source,
};
use drawing_engine::{EngineError, plot_sketch_lines_with_checkpoints};
use std::ffi::c_void;
use std::panic::AssertUnwindSafe;

#[repr(C)]
pub struct Settings {
    width_mm: f64,
    height_mm: f64,
    margin_mm: f64,
    pen_width_mm: f64,
    seed: i64,
    line_limit: u32,
    min_length: u32,
    max_length: u32,
}

#[repr(C)]
#[derive(Clone, Copy, Default)]
pub struct PlotInfo {
    width: u32,
    height: u32,
    source_width: u32,
    source_height: u32,
    clip_left: u32,
    clip_top: u32,
    clip_width: u32,
    clip_height: u32,
    stroke_count: u32,
    segment_count: u32,
}

#[repr(C)]
pub struct Bytes {
    bytes: *const u8,
    count: usize,
}

impl Bytes {
    fn of(text: &str) -> Self {
        Self {
            bytes: text.as_ptr(),
            count: text.len(),
        }
    }
}

type Checkpoint = unsafe extern "C" fn(*mut c_void, u32, u32) -> i32;

fn native_plot(
    path: &str,
    settings: &Settings,
    mut report: impl FnMut(u32, usize) -> Result<(), EngineError>,
) -> Result<(Plot, PlotInfo), PlotError> {
    let Settings {
        width_mm,
        height_mm,
        margin_mm,
        pen_width_mm,
        seed,
        line_limit,
        min_length,
        max_length,
    } = *settings;
    if path.is_empty()
        || !(1..=500_000).contains(&line_limit)
        || !(1..=3072).contains(&min_length)
        || !(min_length..=3072).contains(&max_length)
        || !(-9_007_199_254_740_991..=9_007_199_254_740_991).contains(&seed)
        || !(1.0..=10_000.0).contains(&width_mm)
        || !(1.0..=10_000.0).contains(&height_mm)
        || !(0.0..=(width_mm.min(height_mm) - 1.0) / 2.0).contains(&margin_mm)
        || !(0.05..=5.0).contains(&pen_width_mm)
    {
        return Err(PlotError::InvalidInput);
    }
    report(1, 0).map_err(map_engine_error)?;
    validate_source(path)?;
    let request = PlotRequest {
        request_version: "1.0".into(),
        pfm_id: "sketch-lines".into(),
        source_asset: path.into(),
        drawing_area: DrawingArea {
            width: width_mm,
            height: height_mm,
            units: "mm".into(),
            scaling_mode: "fit-with-padding".into(),
            padding: DrawingPadding {
                top: margin_mm,
                right: margin_mm,
                bottom: margin_mm,
                left: margin_mm,
            },
        },
        raster: RasterSettings {
            policy: RasterPolicy::Parity,
            target_pen_width: pen_width_mm,
            rescale_mode: RescaleMode::NormalQuality,
            import_dpi: 150.0,
        },
        preprocessing: Default::default(),
        settings: serde_json::json!({
            "lineMaxLimit": line_limit,
            "minLineLength": min_length,
            "maxLineLength": max_length,
            "optimisePathOrder": false,
            "plottingResolution": 1.0,
            "randomSeed": seed,
            "shading": false,
            "detailPassEnabled": false,
            "localDetailStrength": 0,
            "shouldLiftPen": true,
        }),
    };
    let result =
        plot_sketch_lines_with_checkpoints(&request, &mut report).map_err(map_engine_error)?;
    report(4, result.stats.segment_count as usize).map_err(map_engine_error)?;
    let raster = &result.working_image;
    let mut info = PlotInfo {
        width: raster.width_px,
        height: raster.height_px,
        source_width: raster.source_width_px,
        source_height: raster.source_height_px,
        clip_left: raster.clip_left_px,
        clip_top: raster.clip_top_px,
        clip_width: raster.plottable_width_px,
        clip_height: raster.plottable_height_px,
        ..Default::default()
    };
    let plot = Plot::from_result(result, line_limit)?;
    info.stroke_count = plot.paths.len() as u32;
    info.segment_count = plot
        .paths
        .iter()
        .map(|path| path.segments.len() as u32)
        .sum();
    Ok((plot, info))
}

/// # Safety
/// Input pointers must be readable for the call and outputs writable and disjoint.
/// The context must remain live for the synchronous callback, which may not unwind.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dbm_run_open(
    path: *const c_char,
    settings: *const Settings,
    checkpoint: Option<Checkpoint>,
    context: *mut c_void,
    out_plot: *mut *mut DBMPlot,
    out_info: *mut PlotInfo,
) -> i32 {
    if out_plot.is_null() {
        return PlotError::InvalidInput as i32;
    }
    unsafe { out_plot.write(ptr::null_mut()) };
    if out_info.is_null() {
        return PlotError::InvalidInput as i32;
    }
    unsafe { out_info.write(PlotInfo::default()) };
    if path.is_null() {
        return PlotError::InvalidInput as i32;
    }
    let Some(settings) = (unsafe { settings.as_ref() }) else {
        return PlotError::InvalidInput as i32;
    };
    let Ok(path) = unsafe { CStr::from_ptr(path) }.to_str() else {
        return PlotError::InvalidInput as i32;
    };

    let result = catch_unwind(AssertUnwindSafe(|| {
        native_plot(path, settings, |stage, count| {
            if checkpoint.is_some_and(|report| unsafe { report(context, stage, count as u32) } != 0)
            {
                Err(EngineError {
                    code: "native_cancelled".into(),
                    message: "Canceled".into(),
                })
            } else {
                Ok(())
            }
        })
    }));
    match result {
        Ok(Ok((plot, info))) => {
            unsafe { out_info.write(info) };
            unsafe { out_plot.write(Box::into_raw(Box::new(DBMPlot(plot)))) };
            0
        }
        Ok(Err(error)) => error as i32,
        Err(_) => PlotError::EngineFailed as i32,
    }
}

/// # Safety
/// Plot must be live. Output pointers must be writable and disjoint. The caller
/// may read the borrowed bytes only while the owning plot is open.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dbm_plot_ids(
    plot: *const DBMPlot,
    stroke_index: u32,
    id: *mut Bytes,
    group: *mut Bytes,
) -> i32 {
    if id.is_null() || group.is_null() {
        return PlotError::InvalidInput as i32;
    }
    let Some(path) =
        (unsafe { plot.as_ref() }).and_then(|plot| plot.0.paths.get(stroke_index as usize))
    else {
        return PlotError::InvalidInput as i32;
    };
    unsafe {
        id.write(Bytes::of(&path.id));
        group.write(Bytes::of(path.group_id.as_deref().unwrap_or("")));
    }
    0
}

#[unsafe(no_mangle)]
pub extern "C" fn dbm_engine_provenance() -> Bytes {
    Bytes::of(option_env!("DRAWINGBOT_ENGINE_PROVENANCE").unwrap_or(""))
}
