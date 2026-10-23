use serde::Serialize;
use std::{
    fmt, fs, io,
    path::{Component, Path, PathBuf},
};

#[cfg(windows)]
use std::os::windows::fs::MetadataExt;

pub const MAX_TEXT_BYTES: u64 = 1024 * 1024;

#[derive(Clone)]
pub struct FileService {
    root: PathBuf,
}

impl FileService {
    pub fn new(root: PathBuf) -> Result<Self, FileError> {
        let root = fs::canonicalize(root).map_err(map_io_error)?;
        if !root.is_dir() {
            return Err(FileError::NotDirectory);
        }
        Ok(Self { root })
    }

    pub async fn list(&self, requested: String) -> Result<DirectoryListing, FileError> {
        let service = self.clone();
        tokio::task::spawn_blocking(move || service.list_blocking(&requested))
            .await
            .map_err(|error| FileError::Io(io::Error::other(error)))?
    }

    pub async fn read_text(&self, requested: String) -> Result<TextFile, FileError> {
        let service = self.clone();
        tokio::task::spawn_blocking(move || service.read_text_blocking(&requested))
            .await
            .map_err(|error| FileError::Io(io::Error::other(error)))?
    }

    fn list_blocking(&self, requested: &str) -> Result<DirectoryListing, FileError> {
        let (path, api_path) = self.resolve(requested)?;
        if !path.is_dir() {
            return Err(FileError::NotDirectory);
        }

        let mut entries = Vec::new();
        for entry in fs::read_dir(&path).map_err(map_io_error)? {
            let entry = entry.map_err(map_io_error)?;
            let name = entry.file_name().to_string_lossy().to_string();
            if should_skip_entry(&entry, &name)? {
                continue;
            }
            let file_type = entry.file_type().map_err(map_io_error)?;
            let kind = if file_type.is_file() {
                "file"
            } else if file_type.is_dir() {
                "directory"
            } else if file_type.is_symlink() {
                "symlink"
            } else {
                "other"
            };
            let size = if file_type.is_file() {
                Some(entry.metadata().map_err(map_io_error)?.len())
            } else {
                None
            };
            let entry_path = if api_path.is_empty() {
                name.clone()
            } else {
                format!("{api_path}/{name}")
            };
            entries.push(FileEntry {
                name,
                path: entry_path,
                kind,
                size,
            });
        }
        entries.sort_by(|left, right| {
            left.name
                .to_lowercase()
                .cmp(&right.name.to_lowercase())
                .then(left.name.cmp(&right.name))
        });
        Ok(DirectoryListing {
            path: api_path,
            entries,
        })
    }

    fn read_text_blocking(&self, requested: &str) -> Result<TextFile, FileError> {
        let (path, api_path) = self.resolve(requested)?;
        let metadata = fs::metadata(&path).map_err(map_io_error)?;
        if !metadata.is_file() {
            return Err(FileError::NotFile);
        }
        if metadata.len() > MAX_TEXT_BYTES {
            return Err(FileError::TooLarge);
        }
        let bytes = fs::read(path).map_err(map_io_error)?;
        if bytes.len() as u64 > MAX_TEXT_BYTES {
            return Err(FileError::TooLarge);
        }
        let size = bytes.len() as u64;
        let content = String::from_utf8(bytes).map_err(|_| FileError::NotText)?;
        Ok(TextFile {
            path: api_path,
            content,
            size,
        })
    }

    fn resolve(&self, requested: &str) -> Result<(PathBuf, String), FileError> {
        let relative = validate_relative_path(requested)?;
        let canonical = fs::canonicalize(self.root.join(&relative)).map_err(map_io_error)?;
        let canonical_relative = canonical
            .strip_prefix(&self.root)
            .map_err(|_| FileError::Forbidden)?;
        reject_hidden_components(canonical_relative)?;
        let api_path = path_to_api(canonical_relative);
        Ok((canonical, api_path))
    }
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DirectoryListing {
    pub path: String,
    pub entries: Vec<FileEntry>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct FileEntry {
    pub name: String,
    pub path: String,
    pub kind: &'static str,
    pub size: Option<u64>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct TextFile {
    pub path: String,
    pub content: String,
    pub size: u64,
}

#[derive(Debug)]
pub enum FileError {
    InvalidPath,
    Forbidden,
    NotFound,
    NotDirectory,
    NotFile,
    TooLarge,
    NotText,
    Io(io::Error),
}

impl fmt::Display for FileError {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::InvalidPath => write!(formatter, "invalid relative path"),
            Self::Forbidden => write!(formatter, "path is outside the allowed root or hidden"),
            Self::NotFound => write!(formatter, "path does not exist"),
            Self::NotDirectory => write!(formatter, "path is not a directory"),
            Self::NotFile => write!(formatter, "path is not a regular file"),
            Self::TooLarge => write!(formatter, "file exceeds the text-read limit"),
            Self::NotText => write!(formatter, "file is not valid UTF-8 text"),
            Self::Io(error) => write!(formatter, "filesystem operation failed: {error}"),
        }
    }
}

impl std::error::Error for FileError {}

fn validate_relative_path(requested: &str) -> Result<PathBuf, FileError> {
    let bytes = requested.as_bytes();
    let has_drive_prefix = bytes.len() >= 2 && bytes[0].is_ascii_alphabetic() && bytes[1] == b':';
    if requested.contains('\\') || requested.contains(':') || has_drive_prefix {
        return Err(FileError::Forbidden);
    }

    let mut relative = PathBuf::new();
    for component in Path::new(requested).components() {
        match component {
            Component::Normal(name) => {
                let name = name.to_str().ok_or(FileError::InvalidPath)?;
                if name.starts_with('.') {
                    return Err(FileError::Forbidden);
                }
                relative.push(name);
            }
            Component::CurDir => {}
            Component::ParentDir | Component::RootDir | Component::Prefix(_) => {
                return Err(FileError::Forbidden);
            }
        }
    }
    Ok(relative)
}

fn should_skip_entry(entry: &fs::DirEntry, name: &str) -> Result<bool, FileError> {
    if name.starts_with('.') {
        return Ok(true);
    }
    #[cfg(windows)]
    {
        const FILE_ATTRIBUTE_HIDDEN: u32 = 0x2;
        const FILE_ATTRIBUTE_SYSTEM: u32 = 0x4;
        let attributes = entry.metadata().map_err(map_io_error)?.file_attributes();
        return Ok(attributes & (FILE_ATTRIBUTE_HIDDEN | FILE_ATTRIBUTE_SYSTEM) != 0);
    }
    #[cfg(not(windows))]
    {
        let _ = entry;
        Ok(false)
    }
}

fn reject_hidden_components(path: &Path) -> Result<(), FileError> {
    if path.components().any(|component| {
        matches!(
            component,
            Component::Normal(name) if name.to_string_lossy().starts_with('.')
        )
    }) {
        Err(FileError::Forbidden)
    } else {
        Ok(())
    }
}

fn path_to_api(path: &Path) -> String {
    path.components()
        .filter_map(|component| match component {
            Component::Normal(name) => Some(name.to_string_lossy()),
            _ => None,
        })
        .collect::<Vec<_>>()
        .join("/")
}

fn map_io_error(error: io::Error) -> FileError {
    match error.kind() {
        io::ErrorKind::NotFound => FileError::NotFound,
        io::ErrorKind::InvalidInput => FileError::InvalidPath,
        _ => FileError::Io(error),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rejects_windows_and_unix_absolute_or_traversing_paths() {
        for path in [
            "../escape",
            "/etc/passwd",
            r"\Windows\System32",
            r"C:\Windows\System32",
            r"C:relative",
            r"\\server\share\file.txt",
            r"\\?\C:\Windows\System32",
            "file.txt:alternate-stream",
        ] {
            assert!(
                matches!(validate_relative_path(path), Err(FileError::Forbidden)),
                "path={path}"
            );
        }
    }

    #[test]
    fn accepts_api_style_relative_paths() {
        assert_eq!(
            validate_relative_path("Documents/notes/today.txt").unwrap(),
            PathBuf::from("Documents").join("notes").join("today.txt")
        );
        assert_eq!(validate_relative_path("").unwrap(), PathBuf::new());
    }
}
