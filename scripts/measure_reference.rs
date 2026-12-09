use drawing_engine::{
    plot, DrawingArea, DrawingPadding, PlotPath, PlotRequest, RasterPolicy, RasterSettings,
    RescaleMode,
};
use serde_json::{json, Value};
use std::error::Error;
use std::fs::{self, File};
use std::io::{BufRead, BufReader, BufWriter, Write};
use std::path::Path;
use std::time::Instant;

const REPETITIONS: usize = 5;

struct Profile {
    id: &'static str,
    paper_width_mm: f64,
    paper_height_mm: f64,
    pen_width_mm: f64,
    line_limit: u32,
}

fn main() -> Result<(), Box<dyn Error>> {
    let args: Vec<_> = std::env::args_os().skip(1).collect();
    let [reference, output] = args.as_slice() else {
        return Err("expected the V4 checkout and output directory".into());
    };
    let reference = Path::new(reference);
    let output = Path::new(output);
    let profiles = [
        Profile {
            id: "small",
            paper_width_mm: 210.0,
            paper_height_mm: 148.0,
            pen_width_mm: 0.35,
            line_limit: 1_200,
        },
        Profile {
            id: "large",
            paper_width_mm: 594.0,
            paper_height_mm: 420.0,
            pen_width_mm: 0.20,
            line_limit: 240_000,
        },
    ];
    let mut cases = Vec::new();
    for image in ["Mountain", "Parrot"] {
        for profile in &profiles {
            cases.push(run_case(reference, output, image, profile)?);
        }
    }
    let mut metrics = BufWriter::new(File::create(output.join("measurements.json"))?);
    serde_json::to_writer_pretty(&mut metrics, &cases)?;
    writeln!(metrics)?;
    metrics.flush()?;
    Ok(())
}

fn run_case(
    reference: &Path,
    output: &Path,
    image: &str,
    profile: &Profile,
) -> Result<Value, Box<dyn Error>> {
    let source_relative = format!("TestImages/{image}.jpg");
    let source = reference.join(&source_relative);
    let (width, height) = image::image_dimensions(&source)?;
    let geometry_file = format!(
        "{}-{}.geometry.json",
        image.to_ascii_lowercase(),
        profile.id
    );
    let request = PlotRequest {
        request_version: "1.0".to_owned(),
        pfm_id: "sketch-lines".to_owned(),
        source_asset: source
            .to_str()
            .ok_or("source path must be UTF-8")?
            .to_owned(),
        drawing_area: DrawingArea {
            width: profile.paper_width_mm,
            height: profile.paper_height_mm,
            units: "mm".to_owned(),
            scaling_mode: "fit-with-padding".to_owned(),
            padding: DrawingPadding {
                top: 10.0,
                right: 10.0,
                bottom: 10.0,
                left: 10.0,
            },
        },
        raster: RasterSettings {
            policy: RasterPolicy::Parity,
            target_pen_width: profile.pen_width_mm,
            rescale_mode: RescaleMode::NormalQuality,
            import_dpi: 150.0,
        },
        preprocessing: Default::default(),
        settings: json!({
            "lineMaxLimit": profile.line_limit,
            "minLineLength": 5,
            "maxLineLength": 120,
            "optimisePathOrder": false,
            "plottingResolution": 1.0,
            "randomSeed": 0,
        }),
    };
    let mut elapsed_ms = Vec::with_capacity(REPETITIONS);
    let mut baseline = None;
    for iteration in 0..=REPETITIONS {
        let start = Instant::now();
        let result =
            plot(&request).map_err(|error| format!("{}: {}", error.code, error.message))?;
        let duration = start.elapsed().as_secs_f64() * 1000.0;
        if iteration == 0 {
            continue;
        }
        elapsed_ms.push(duration);
        let paths: Vec<PlotPath> = result
            .paths
            .into_iter()
            .filter(|path| !path.segments.is_empty())
            .collect();
        let segments: usize = paths.iter().map(|path| path.segments.len()).sum();
        if iteration == 1 {
            let mut writer = BufWriter::new(File::create(output.join(&geometry_file))?);
            serde_json::to_writer(&mut writer, &paths)?;
            writer.flush()?;
            baseline = Some(json!({
                "engineName": result.engine,
                "responseVersion": result.response_version,
                "workingImage": result.working_image,
                "warnings": result.warnings,
                "strokeCount": paths.len(),
                "segmentCount": segments,
                "endpointCount": segments * 2,
                "packedEndpointBytes": segments * 32,
                "geometryJsonBytes": fs::metadata(output.join(&geometry_file))?.len(),
            }));
        } else {
            let mut comparison = BufWriter::new(File::create(output.join("repeat.geometry.tmp"))?);
            serde_json::to_writer(&mut comparison, &paths)?;
            comparison.flush()?;
            drop(comparison);
            let mut original = BufReader::new(File::open(output.join(&geometry_file))?);
            let mut repeated = BufReader::new(File::open(output.join("repeat.geometry.tmp"))?);
            if !same_bytes(&mut original, &mut repeated)? {
                return Err(
                    format!("geometry changed on repeat {iteration} of {geometry_file}").into(),
                );
            }
            fs::remove_file(output.join("repeat.geometry.tmp"))?;
        }
        eprintln!("{geometry_file}: repeat {iteration}, {segments} segments, {duration:.0} ms");
    }
    Ok(json!({
        "source": source_relative,
        "sourceWidthPx": width,
        "sourceHeightPx": height,
        "pfmId": request.pfm_id,
        "drawingArea": request.drawing_area,
        "raster": request.raster,
        "preprocessing": request.preprocessing,
        "settings": request.settings,
        "pens": [{ "id": "black", "color": "#111111", "widthMm": profile.pen_width_mm }],
        "geometryFile": geometry_file,
        "plotCallElapsedMs": elapsed_ms,
        "measurements": baseline.ok_or("missing timed result")?,
    }))
}

fn same_bytes(original: &mut impl BufRead, repeated: &mut impl BufRead) -> std::io::Result<bool> {
    loop {
        let left = original.fill_buf()?;
        let right = repeated.fill_buf()?;
        let count = left.len().min(right.len());
        if left[..count] != right[..count] {
            return Ok(false);
        }
        if count == 0 {
            return Ok(left.is_empty() && right.is_empty());
        }
        original.consume(count);
        repeated.consume(count);
    }
}
