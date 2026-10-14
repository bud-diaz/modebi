use anyhow::{bail, Result};
use std::env;
use uuid::Uuid;

fn main() -> Result<()> {
    let mut args = env::args().skip(1);
    match args.next().as_deref() {
        Some("pair") => pair(),
        Some("help") | Some("--help") | Some("-h") | None => {
            print_help();
            Ok(())
        }
        Some(other) => bail!("unknown command: {other}"),
    }
}

fn pair() -> Result<()> {
    // Temporary developer flow until the real expiring pairing-code store lands.
    // The printed token can be exported as MODEBI_DEV_TOKEN for local API testing.
    let token = Uuid::new_v4().to_string();
    println!("Modebi Host developer pairing token");
    println!("host_url=http://127.0.0.1:8765");
    println!("MODEBI_DEV_TOKEN={token}");
    println!("Run: MODEBI_DEV_TOKEN={token} cargo run -p modebid");
    Ok(())
}

fn print_help() {
    println!("modebi host CLI");
    println!("usage:");
    println!("  modebi pair    print a temporary developer token for local companion API testing");
}
