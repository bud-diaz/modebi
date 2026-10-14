use axum::{
    http::{header::AUTHORIZATION, HeaderMap, StatusCode},
    response::{IntoResponse, Response},
    Json,
};
use serde::Serialize;

#[derive(Debug, Serialize)]
pub struct AuthErrorBody {
    pub error: &'static str,
    pub message: &'static str,
}

#[derive(Debug)]
pub enum AuthError {
    Missing,
    Invalid,
}

impl IntoResponse for AuthError {
    fn into_response(self) -> Response {
        let (status, body) = match self {
            AuthError::Missing => (
                StatusCode::UNAUTHORIZED,
                AuthErrorBody {
                    error: "missing_token",
                    message: "Modebi Host requires a bearer token for this endpoint.",
                },
            ),
            AuthError::Invalid => (
                StatusCode::FORBIDDEN,
                AuthErrorBody {
                    error: "invalid_token",
                    message: "The supplied Modebi Host token was not accepted.",
                },
            ),
        };
        (status, Json(body)).into_response()
    }
}

pub fn require_bearer(headers: &HeaderMap, expected_token: Option<&str>) -> Result<(), AuthError> {
    let Some(expected) = expected_token else {
        return Err(AuthError::Missing);
    };
    let Some(value) = headers.get(AUTHORIZATION) else {
        return Err(AuthError::Missing);
    };
    let Ok(value) = value.to_str() else {
        return Err(AuthError::Invalid);
    };
    let Some(token) = value.strip_prefix("Bearer ") else {
        return Err(AuthError::Invalid);
    };
    if subtle_constant_time_eq(token.as_bytes(), expected.as_bytes()) {
        Ok(())
    } else {
        Err(AuthError::Invalid)
    }
}

fn subtle_constant_time_eq(left: &[u8], right: &[u8]) -> bool {
    if left.len() != right.len() {
        return false;
    }
    let mut diff = 0u8;
    for (a, b) in left.iter().zip(right.iter()) {
        diff |= a ^ b;
    }
    diff == 0
}

#[cfg(test)]
mod tests {
    use super::*;
    use axum::http::HeaderValue;

    #[test]
    fn rejects_missing_token() {
        assert!(matches!(require_bearer(&HeaderMap::new(), Some("secret")), Err(AuthError::Missing)));
    }

    #[test]
    fn accepts_matching_bearer_token() {
        let mut headers = HeaderMap::new();
        headers.insert(AUTHORIZATION, HeaderValue::from_static("Bearer secret"));
        assert!(require_bearer(&headers, Some("secret")).is_ok());
    }
}
