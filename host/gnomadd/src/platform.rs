//! Small OS seams for files gnomadd writes privately and for finding executables.
//!
//! Unix: private means mode 0700 directories and 0600 files. Windows: state
//! lives under `%LOCALAPPDATA%`, whose inherited ACL already grants only the
//! user (plus SYSTEM and Administrators), so there is nothing extra to set.

use std::{
    env,
    ffi::OsString,
    fs::{self, OpenOptions},
    io::{self, Write},
    path::{Path, PathBuf},
};

#[cfg(unix)]
use std::os::unix::fs::{OpenOptionsExt, PermissionsExt};

/// `%LOCALAPPDATA%\GNOMAD`: per-user, not roamed, and its inherited ACL
/// already limits it to the user. `None` if neither `LOCALAPPDATA` nor
/// `USERPROFILE` is set. `main.rs` has its own copy of this lookup (taking
/// an already-resolved home directory as a parameter); this one exists for
/// callers like `desktop_server` that have no such parameter to thread
/// through and read the environment directly instead.
#[cfg(windows)]
pub fn state_dir() -> Option<PathBuf> {
    if let Some(path) = env::var_os("LOCALAPPDATA") {
        return Some(PathBuf::from(path).join("GNOMAD"));
    }
    env::var_os("USERPROFILE").map(|home| PathBuf::from(home).join(r"AppData\Local\GNOMAD"))
}

/// `create_dir_all`, then restricts the final directory to the user.
pub fn create_private_dir(path: &Path) -> io::Result<()> {
    fs::create_dir_all(path)?;
    #[cfg(unix)]
    fs::set_permissions(path, fs::Permissions::from_mode(0o700))?;
    Ok(())
}

/// Open options whose newly created files are private to the user.
pub fn private_open_options() -> OpenOptions {
    #[cfg_attr(not(unix), allow(unused_mut))]
    let mut options = OpenOptions::new();
    #[cfg(unix)]
    options.mode(0o600);
    options
}

/// Re-applies private permissions to an existing file (a no-op on Windows).
pub fn set_private_file(path: &Path) -> io::Result<()> {
    #[cfg(unix)]
    fs::set_permissions(path, fs::Permissions::from_mode(0o600))?;
    #[cfg(not(unix))]
    let _ = path;
    Ok(())
}

/// Atomically replaces `path` with `contents`: write a private temp file next
/// to it, fsync, then rename over the target. The parent directory is
/// created if missing (but its permissions are left alone).
pub fn secure_write(path: &Path, contents: &[u8]) -> io::Result<()> {
    let parent = path.parent().ok_or_else(|| {
        io::Error::new(
            io::ErrorKind::InvalidInput,
            "secure_write target has no parent",
        )
    })?;
    fs::create_dir_all(parent)?;

    let mut temp_name = path.file_name().map(OsString::from).unwrap_or_default();
    temp_name.push(format!(
        ".tmp-{}-{}",
        std::process::id(),
        rand::random::<u64>()
    ));
    let temp_path = parent.join(temp_name);

    let result = (|| -> io::Result<()> {
        let mut file = private_open_options()
            .create_new(true)
            .write(true)
            .open(&temp_path)?;
        file.write_all(contents)?;
        file.sync_all()?;
        drop(file);
        // std's rename replaces an existing target on Windows too.
        fs::rename(&temp_path, path)?;
        set_private_file(path)
    })();
    if result.is_err() {
        let _ = fs::remove_file(&temp_path);
    }
    result
}

/// Unix: a regular file with any execute bit. Windows: a regular file whose
/// extension is listed in `PATHEXT`.
pub fn is_executable(path: &Path) -> bool {
    let Ok(metadata) = fs::metadata(path) else {
        return false;
    };
    if !metadata.is_file() {
        return false;
    }
    #[cfg(unix)]
    {
        metadata.permissions().mode() & 0o111 != 0
    }
    #[cfg(not(unix))]
    {
        path.extension().is_some_and(|extension| {
            let extension = format!(".{}", extension.to_string_lossy());
            path_extensions()
                .iter()
                .any(|known| known.eq_ignore_ascii_case(&extension))
        })
    }
}

/// Searches `PATH` for `name`. On Windows a bare name is also tried with each
/// `PATHEXT` extension, so `find_executable("pwsh")` finds `pwsh.exe`.
pub fn find_executable(name: &str) -> Option<PathBuf> {
    let path = env::var_os("PATH")?;
    env::split_paths(&path).find_map(|directory| {
        let candidate = directory.join(name);
        if is_executable(&candidate) {
            return Some(candidate);
        }
        #[cfg(not(unix))]
        if candidate.extension().is_none() {
            return path_extensions()
                .iter()
                .map(|extension| directory.join(format!("{name}{extension}")))
                .find(|candidate| is_executable(candidate));
        }
        None
    })
}

#[cfg(not(unix))]
fn path_extensions() -> Vec<String> {
    env::var("PATHEXT")
        .unwrap_or_else(|_| ".COM;.EXE;.BAT;.CMD".to_string())
        .split(';')
        .filter(|extension| extension.starts_with('.') && extension.len() > 1)
        .map(str::to_string)
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn secure_write_creates_then_replaces_and_leaves_no_temp_files() {
        let temp = tempfile::tempdir().unwrap();
        let target = temp.path().join("nested/state.json");
        secure_write(&target, b"one").unwrap();
        secure_write(&target, b"two").unwrap();
        assert_eq!(fs::read(&target).unwrap(), b"two");
        let entries: Vec<_> = fs::read_dir(target.parent().unwrap()).unwrap().collect();
        assert_eq!(entries.len(), 1, "temp file left behind");
    }

    #[cfg(unix)]
    #[test]
    fn secure_write_and_private_dir_use_owner_only_modes() {
        let temp = tempfile::tempdir().unwrap();
        let dir = temp.path().join("private");
        create_private_dir(&dir).unwrap();
        assert_eq!(
            fs::metadata(&dir).unwrap().permissions().mode() & 0o777,
            0o700
        );
        let file = dir.join("token.json");
        secure_write(&file, b"x").unwrap();
        assert_eq!(
            fs::metadata(&file).unwrap().permissions().mode() & 0o777,
            0o600
        );
    }

    #[cfg(not(unix))]
    #[test]
    fn windows_executables_follow_pathext() {
        let temp = tempfile::tempdir().unwrap();
        let exe = temp.path().join("tool.EXE");
        let txt = temp.path().join("tool.txt");
        fs::write(&exe, b"").unwrap();
        fs::write(&txt, b"").unwrap();
        assert!(is_executable(&exe));
        assert!(!is_executable(&txt));
        assert!(!is_executable(temp.path()));
    }

    #[cfg(not(unix))]
    #[test]
    fn windows_find_executable_appends_pathext() {
        // cmd.exe is always in System32, which is always on PATH.
        let found = find_executable("cmd").expect("cmd on PATH");
        assert!(found
            .file_name()
            .unwrap()
            .to_string_lossy()
            .eq_ignore_ascii_case("cmd.exe"));
    }
}
