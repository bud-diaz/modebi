//! WebSocket transport for a terminal session, mirroring
//! apps/ios/GnomadCore/Sources/GnomadCore/Terminal/URLSessionTerminalTransport.swift:
//! connect to the *server-provided* `streamPath` with a bearer-token header
//! on the upgrade request, and always send binary frames (the server
//! accepts binary or text but only documents binary both ways).

use futures_util::{
    stream::{SplitSink, SplitStream},
    SinkExt, StreamExt,
};
use tokio_tungstenite::{
    connect_async,
    tungstenite::{client::IntoClientRequest, Message},
    MaybeTlsStream, WebSocketStream,
};

use crate::api::TerminalSession;

#[derive(Debug, thiserror::Error)]
pub enum TerminalTransportError {
    #[error("invalid stream url: {0}")]
    InvalidUrl(String),
    #[error("websocket error: {0}")]
    WebSocket(String),
}

impl From<tokio_tungstenite::tungstenite::Error> for TerminalTransportError {
    fn from(err: tokio_tungstenite::tungstenite::Error) -> Self {
        TerminalTransportError::WebSocket(err.to_string())
    }
}

fn to_ws_url(base_url: &str, stream_path: &str) -> String {
    let ws_base = if let Some(rest) = base_url.strip_prefix("https://") {
        format!("wss://{rest}")
    } else if let Some(rest) = base_url.strip_prefix("http://") {
        format!("ws://{rest}")
    } else {
        base_url.to_string()
    };
    format!("{}{}", ws_base.trim_end_matches('/'), stream_path)
}

pub struct TerminalTransport {
    socket: WebSocketStream<MaybeTlsStream<tokio::net::TcpStream>>,
}

impl TerminalTransport {
    pub async fn connect(
        base_url: &str,
        token: &str,
        session: &TerminalSession,
    ) -> Result<Self, TerminalTransportError> {
        let url = to_ws_url(base_url, &session.stream_path);
        let mut request = url
            .into_client_request()
            .map_err(|e| TerminalTransportError::InvalidUrl(e.to_string()))?;
        let header_value = format!("Bearer {token}")
            .parse()
            .map_err(|_| TerminalTransportError::InvalidUrl("invalid bearer token".to_string()))?;
        request.headers_mut().insert("authorization", header_value);

        let (socket, _) = connect_async(request).await?;
        Ok(Self { socket })
    }

    /// Always binary, matching the OpenAPI-documented (narrower) contract.
    pub async fn send(&mut self, data: Vec<u8>) -> Result<(), TerminalTransportError> {
        self.socket.send(Message::Binary(data.into())).await?;
        Ok(())
    }

    /// Next chunk of raw PTY output, or `None` once the session is closed.
    pub async fn recv(&mut self) -> Option<Result<Vec<u8>, TerminalTransportError>> {
        loop {
            return match self.socket.next().await {
                Some(Ok(Message::Binary(bytes))) => Some(Ok(bytes.to_vec())),
                Some(Ok(Message::Text(text))) => Some(Ok(text.into_bytes())),
                Some(Ok(Message::Close(_))) | None => None,
                Some(Ok(_)) => continue,
                Some(Err(err)) => Some(Err(err.into())),
            };
        }
    }

    pub async fn disconnect(mut self) -> Result<(), TerminalTransportError> {
        self.socket.close(None).await?;
        Ok(())
    }

    /// Split into independent sender/receiver halves so a background
    /// reader task and foreground sends don't contend for the same lock.
    pub fn split(self) -> (TerminalSender, TerminalReceiver) {
        let (sink, stream) = self.socket.split();
        (TerminalSender(sink), TerminalReceiver(stream))
    }
}

pub struct TerminalSender(SplitSink<WebSocketStream<MaybeTlsStream<tokio::net::TcpStream>>, Message>);

impl TerminalSender {
    pub async fn send(&mut self, data: Vec<u8>) -> Result<(), TerminalTransportError> {
        self.0.send(Message::Binary(data.into())).await?;
        Ok(())
    }

    pub async fn close(mut self) -> Result<(), TerminalTransportError> {
        self.0.close().await?;
        Ok(())
    }
}

pub struct TerminalReceiver(SplitStream<WebSocketStream<MaybeTlsStream<tokio::net::TcpStream>>>);

impl TerminalReceiver {
    pub async fn recv(&mut self) -> Option<Result<Vec<u8>, TerminalTransportError>> {
        loop {
            return match self.0.next().await {
                Some(Ok(Message::Binary(bytes))) => Some(Ok(bytes.to_vec())),
                Some(Ok(Message::Text(text))) => Some(Ok(text.into_bytes())),
                Some(Ok(Message::Close(_))) | None => None,
                Some(Ok(_)) => continue,
                Some(Err(err)) => Some(Err(err.into())),
            };
        }
    }
}
