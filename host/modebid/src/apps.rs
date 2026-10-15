use serde::Serialize;
use std::{
    collections::BTreeMap,
    fs,
    path::{Path, PathBuf},
};

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DesktopApp {
    pub id: String,
    pub name: String,
    pub generic_name: Option<String>,
    pub icon: Option<String>,
    pub categories: Vec<String>,
    pub launchable: bool,
}

pub fn default_application_dirs(home: Option<&Path>) -> Vec<PathBuf> {
    let mut dirs = vec![PathBuf::from("/usr/share/applications")];
    if let Some(home) = home {
        dirs.push(home.join(".local/share/applications"));
    }
    dirs
}

pub fn discover_apps(dirs: &[PathBuf]) -> Vec<DesktopApp> {
    let mut apps = Vec::new();
    for dir in dirs {
        let Ok(entries) = fs::read_dir(dir) else {
            continue;
        };
        for entry in entries.flatten() {
            let path = entry.path();
            if path.extension().and_then(|ext| ext.to_str()) != Some("desktop") {
                continue;
            }
            if let Ok(text) = fs::read_to_string(&path) {
                if let Some(app) = parse_desktop_entry(&path, &text) {
                    apps.push(app);
                }
            }
        }
    }
    apps.sort_by(|a, b| {
        a.name
            .to_lowercase()
            .cmp(&b.name.to_lowercase())
            .then(a.id.cmp(&b.id))
    });
    apps
}

pub fn parse_desktop_entry(path: &Path, text: &str) -> Option<DesktopApp> {
    let mut in_desktop_entry = false;
    let mut values: BTreeMap<String, String> = BTreeMap::new();

    for raw_line in text.lines() {
        let line = raw_line.trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        if line.starts_with('[') && line.ends_with(']') {
            in_desktop_entry = line == "[Desktop Entry]";
            continue;
        }
        if !in_desktop_entry {
            continue;
        }
        let Some((key, value)) = line.split_once('=') else {
            continue;
        };
        values.insert(key.trim().to_string(), value.trim().to_string());
    }

    if values.get("Type").map(String::as_str) != Some("Application") {
        return None;
    }
    if truthy(values.get("NoDisplay"))
        || truthy(values.get("Hidden"))
        || truthy(values.get("Terminal"))
    {
        return None;
    }

    let name = values.get("Name")?.to_string();
    let exec = values
        .get("Exec")
        .map(|value| strip_exec_field_codes(value));
    let id = path.file_name()?.to_string_lossy().to_string();
    let categories = values
        .get("Categories")
        .map(|raw| {
            raw.split(';')
                .filter(|item| !item.is_empty())
                .map(str::to_string)
                .collect()
        })
        .unwrap_or_default();
    let launchable =
        is_safe_desktop_id(&id) && exec.as_deref().is_some_and(|value| !value.is_empty());

    Some(DesktopApp {
        id,
        name,
        generic_name: values.get("GenericName").cloned(),
        icon: values.get("Icon").cloned(),
        categories,
        launchable,
    })
}

pub fn is_safe_desktop_id(id: &str) -> bool {
    !id.starts_with('-')
        && id.ends_with(".desktop")
        && id.bytes().all(|character| {
            character.is_ascii_alphanumeric() || matches!(character, b'.' | b'_' | b'-')
        })
}

fn truthy(value: Option<&String>) -> bool {
    value.is_some_and(|value| value.eq_ignore_ascii_case("true"))
}

fn strip_exec_field_codes(value: &str) -> String {
    value
        .split_whitespace()
        .filter(|part| !part.starts_with('%'))
        .collect::<Vec<_>>()
        .join(" ")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_launchable_desktop_entry() {
        let app = parse_desktop_entry(
            Path::new("/tmp/org.gnome.Nautilus.desktop"),
            "[Desktop Entry]\nType=Application\nName=Files\nGenericName=File Manager\nIcon=org.gnome.Nautilus\nCategories=System;FileManager;\nExec=nautilus --new-window %U\n",
        ).expect("app should parse");

        assert_eq!(app.id, "org.gnome.Nautilus.desktop");
        assert_eq!(app.name, "Files");
        assert_eq!(app.generic_name.as_deref(), Some("File Manager"));
        assert_eq!(app.categories, vec!["System", "FileManager"]);
        assert!(app.launchable);
    }

    #[test]
    fn hides_no_display_and_terminal_entries() {
        assert!(parse_desktop_entry(
            Path::new("/tmp/hidden.desktop"),
            "[Desktop Entry]\nType=Application\nName=Hidden\nNoDisplay=true\nExec=hidden\n"
        )
        .is_none());
        assert!(parse_desktop_entry(
            Path::new("/tmp/terminal.desktop"),
            "[Desktop Entry]\nType=Application\nName=Terminal Only\nTerminal=true\nExec=vim\n"
        )
        .is_none());
    }

    #[test]
    fn unsafe_desktop_ids_are_not_launchable() {
        let app = parse_desktop_entry(
            Path::new("/tmp/--help.desktop"),
            "[Desktop Entry]\nType=Application\nName=Unsafe\nExec=unsafe\n",
        )
        .expect("app should remain discoverable");

        assert!(!app.launchable);
        assert!(!is_safe_desktop_id("../escape.desktop"));
        assert!(!is_safe_desktop_id("--help.desktop"));
    }
}
