use drawing_engine::{plot, PlotRequest};
use std::io::{self, BufWriter};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let request: PlotRequest = serde_json::from_reader(io::stdin().lock())?;
    let result = plot(&request).map_err(|error| format!("{}: {}", error.code, error.message))?;
    serde_json::to_writer(BufWriter::new(io::stdout().lock()), &result)?;
    Ok(())
}
