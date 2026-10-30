use axum::{
    http::{header::AUTHORIZATION, HeaderMap, StatusCode},
    response::{IntoResponse, Response},
    Json,
};
use serde::Serialize;

use crate::pairing::PairingManager;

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
                    message: "GNOMAD Host requires a bearer token for this endpoint.",
                },
            ),
            AuthError::Invalid => (
                StatusCode::FORBIDDEN,
                AuthErrorBody {
                    error: "invalid_token",
                    message: "The supplied GNOMAD Host token was not accepted.",
                },
            ),
        };
        (status, Json(body)).into_response()
    }
}

pub async fn require_bearer(
    headers: &HeaderMap,
    pairing: &PairingManager,
) -> Result<(), AuthError> {
    let Some(value) = headers.get(AUTHORIZATION) else {
        return Err(AuthError::Missing);
    };
    let Ok(value) = value.to_str() else {
        return Err(AuthError::Invalid);
    };
    let Some(token) = value.strip_prefix("Bearer ") else {
        return Err(AuthError::Invalid);
    };
    if pairing.verify_token(token).await {
        Ok(())
    } else {
        Err(AuthError::Invalid)
    }
}
