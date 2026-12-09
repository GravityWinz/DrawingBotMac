use super::{BATCH_CAPACITY, Plot, PlotError, Segment};
use std::sync::Mutex;

#[derive(uniffi::Object)]
pub struct ComparisonPlot(Mutex<Plot>);

#[uniffi::export]
impl ComparisonPlot {
    #[uniffi::constructor]
    pub fn open(path: String, line_limit: u32) -> Result<Self, PlotError> {
        Ok(Self(Mutex::new(Plot::open(&path, line_limit)?)))
    }

    pub fn next_batch(&self, capacity: u32) -> Result<Vec<Segment>, PlotError> {
        let capacity = capacity as usize;
        if !(1..=BATCH_CAPACITY).contains(&capacity) {
            return Err(PlotError::InvalidInput);
        }
        let mut plot = self.0.lock().map_err(|_| PlotError::EngineFailed)?;
        Ok(plot.by_ref().take(capacity).collect())
    }
}
