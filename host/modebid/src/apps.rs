use serde::Serialize;
use std::{
    collections::BTreeMap,
    fs,
    path::{Path, PathBuf},
};

#[cfg(windows)]
use std::{collections::BTreeSet, env, io};

#[cfg(windows)]
use serde::Deserialize;
#[cfg(windows)]
use std::process::{Command, Stdio};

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

#[cfg(unix)]
pub fn default_application_dirs(home: Option<&Path>) -> Vec<PathBuf> {
    let mut dirs = vec![PathBuf::from("/usr/share/applications")];
    if let Some(home) = home {
        dirs.push(home.join(".local/share/applications"));
    }
    dirs
}

#[cfg(windows)]
pub fn default_application_dirs(home: Option<&Path>) -> Vec<PathBuf> {
    let mut dirs = Vec::new();
    if let Some(program_data) = env::var_os("ProgramData") {
        dirs.push(PathBuf::from(program_data).join(r"Microsoft\Windows\Start Menu\Programs"));
    }
    if let Some(app_data) = env::var_os("APPDATA") {
        dirs.push(PathBuf::from(app_data).join(r"Microsoft\Windows\Start Menu\Programs"));
    } else if let Some(home) = home {
        dirs.push(home.join(r"AppData\Roaming\Microsoft\Windows\Start Menu\Programs"));
    }
    dirs
}

#[cfg(unix)]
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
    sort_apps(&mut apps);
    apps
}

#[cfg(windows)]
pub fn discover_apps(dirs: &[PathBuf]) -> Vec<DesktopApp> {
    discover_windows_apps(dirs, &ShellAppsFolderSource)
}

#[cfg(unix)]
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

#[cfg(windows)]
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct WindowsShellApp {
    pub id: String,
    pub name: String,
}

#[cfg(windows)]
pub trait WindowsApplicationSource {
    fn apps_folder_items(&self) -> io::Result<Vec<WindowsShellApp>>;
}

#[cfg(windows)]
pub fn discover_windows_apps(
    dirs: &[PathBuf],
    source: &dyn WindowsApplicationSource,
) -> Vec<DesktopApp> {
    let link_names = start_menu_link_names(dirs);
    let items = match source.apps_folder_items() {
        Ok(items) => items,
        Err(error) => {
            tracing::warn!(%error, "could not enumerate shell:AppsFolder");
            return Vec::new();
        }
    };
    let mut apps = BTreeMap::new();
    for item in items {
        let name = item.name.trim();
        let id = item.id.trim();
        let packaged_app = id.contains('!');
        let start_menu_app = link_names.contains(&name.to_lowercase());
        if name.is_empty() || !is_safe_desktop_id(id) || (!packaged_app && !start_menu_app) {
            continue;
        }
        apps.entry(id.to_string()).or_insert_with(|| DesktopApp {
            id: id.to_string(),
            name: name.to_string(),
            generic_name: None,
            icon: None,
            categories: Vec::new(),
            launchable: true,
        });
    }
    let mut apps: Vec<_> = apps.into_values().collect();
    sort_apps(&mut apps);
    apps
}

#[cfg(windows)]
fn start_menu_link_names(dirs: &[PathBuf]) -> BTreeSet<String> {
    let mut names = BTreeSet::new();
    let mut pending = dirs.to_vec();
    while let Some(dir) = pending.pop() {
        let Ok(entries) = fs::read_dir(dir) else {
            continue;
        };
        for entry in entries.flatten() {
            let path = entry.path();
            let Ok(file_type) = entry.file_type() else {
                continue;
            };
            if file_type.is_dir() {
                pending.push(path);
            } else if path
                .extension()
                .and_then(|extension| extension.to_str())
                .is_some_and(|extension| extension.eq_ignore_ascii_case("lnk"))
            {
                if let Some(stem) = path.file_stem().and_then(|stem| stem.to_str()) {
                    names.insert(stem.trim().to_lowercase());
                }
            }
        }
    }
    names
}

#[cfg(windows)]
struct ShellAppsFolderSource;

#[cfg(windows)]
#[derive(Deserialize)]
struct ShellAppRecord {
    id: String,
    name: String,
}

#[cfg(windows)]
impl WindowsApplicationSource for ShellAppsFolderSource {
    fn apps_folder_items(&self) -> io::Result<Vec<WindowsShellApp>> {
        const SCRIPT: &str = r#"
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$shell = New-Object -ComObject Shell.Application
$folder = $shell.Namespace('shell:AppsFolder')
if ($null -eq $folder) { throw 'shell:AppsFolder is unavailable' }
$items = @($folder.Items() | ForEach-Object {
    $id = $_.ExtendedProperty('System.AppUserModel.ID')
    if ($null -ne $id -and [string]$id -ne '') {
        [pscustomobject]@{ id = [string]$id; name = [string]$_.Name }
    }
})
ConvertTo-Json -InputObject $items -Compress
"#;
        let output = Command::new("powershell.exe")
            .args(["-NoProfile", "-NonInteractive", "-Command", SCRIPT])
            .stdin(Stdio::null())
            .stderr(Stdio::piped())
            .stdout(Stdio::piped())
            .output()?;
        if !output.status.success() {
            return Err(io::Error::other(format!(
                "PowerShell AppsFolder discovery failed: {}",
                String::from_utf8_lossy(&output.stderr).trim()
            )));
        }
        let records: Vec<ShellAppRecord> = serde_json::from_slice(&output.stdout)
            .map_err(|error| io::Error::new(io::ErrorKind::InvalidData, error))?;
        Ok(records
            .into_iter()
            .map(|record| WindowsShellApp {
                id: record.id,
                name: record.name,
            })
            .collect())
    }
}

#[cfg(unix)]
pub fn is_safe_desktop_id(id: &str) -> bool {
    !id.starts_with('-')
        && id.ends_with(".desktop")
        && id.bytes().all(|character| {
            character.is_ascii_alphanumeric() || matches!(character, b'.' | b'_' | b'-')
        })
}

#[cfg(windows)]
pub fn is_safe_desktop_id(id: &str) -> bool {
    !id.is_empty()
        && id.len() <= 512
        && !id.starts_with('-')
        && id.bytes().all(|character| {
            character.is_ascii_alphanumeric()
                || matches!(character, b'.' | b'_' | b'-' | b'!' | b'{' | b'}')
        })
}

fn sort_apps(apps: &mut [DesktopApp]) {
    apps.sort_by(|left, right| {
        left.name
            .to_lowercase()
            .cmp(&right.name.to_lowercase())
            .then(left.id.cmp(&right.id))
    });
}

#[cfg(unix)]
fn truthy(value: Option<&String>) -> bool {
    value.is_some_and(|value| value.eq_ignore_ascii_case("true"))
}

#[cfg(unix)]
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

    #[cfg(unix)]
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

    #[cfg(unix)]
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

    #[cfg(unix)]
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

    #[cfg(windows)]
    struct FakeWindowsSource(Vec<WindowsShellApp>);

    #[cfg(windows)]
    impl WindowsApplicationSource for FakeWindowsSource {
        fn apps_folder_items(&self) -> io::Result<Vec<WindowsShellApp>> {
            Ok(self.0.clone())
        }
    }

    #[cfg(windows)]
    #[test]
    fn windows_discovery_combines_links_and_packaged_apps() {
        let temp = tempfile::tempdir().expect("tempdir");
        let nested = temp.path().join("Accessories");
        fs::create_dir(&nested).expect("nested Start Menu directory");
        fs::write(nested.join("Calculator.lnk"), b"fixture").expect("link fixture");
        let source = FakeWindowsSource(vec![
            WindowsShellApp {
                id: "Contoso.Desktop.Calculator".into(),
                name: "Calculator".into(),
            },
            WindowsShellApp {
                id: "Contoso.Notes_123!App".into(),
                name: "Notes".into(),
            },
            WindowsShellApp {
                id: "Contoso.Desktop.Unlinked".into(),
                name: "Unlinked".into(),
            },
            WindowsShellApp {
                id: r"shell:escape\bad".into(),
                name: "Unsafe".into(),
            },
        ]);

        let apps = discover_windows_apps(&[temp.path().to_path_buf()], &source);

        assert_eq!(
            apps.iter().map(|app| app.name.as_str()).collect::<Vec<_>>(),
            vec!["Calculator", "Notes"]
        );
        assert!(apps.iter().all(|app| app.launchable));
        assert!(apps.iter().all(|app| is_safe_desktop_id(&app.id)));
    }

    #[cfg(windows)]
    #[test]
    fn windows_aumid_allowlist_rejects_shell_metacharacters_and_paths() {
        assert!(is_safe_desktop_id(
            "Microsoft.WindowsCalculator_8wekyb3d8bbwe!App"
        ));
        assert!(is_safe_desktop_id(
            "Microsoft.AutoGenerated.{01234567-89AB-CDEF-0123-456789ABCDEF}"
        ));
        for id in [
            "",
            "-bad",
            r"C:\bad",
            r"..\bad",
            "shell:AppsFolder",
            "bad/id",
        ] {
            assert!(!is_safe_desktop_id(id), "id={id}");
        }
    }
}
