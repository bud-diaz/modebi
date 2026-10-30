#[derive(Debug, Clone, PartialEq, Eq)]
pub enum GeometryOutcome {
    Skipped,
}

pub struct GeometryService;

impl GeometryService {
    pub fn detect() -> Self {
        Self
    }

    pub async fn fix_phone_display_geometry(&self) -> GeometryOutcome {
        GeometryOutcome::Skipped
    }
}
