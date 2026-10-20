"""GNOMAD host CLI compatibility and isolated package smoke tests."""
import os
from pathlib import Path
import shutil
import socket
import subprocess
import threading

import pytest

ROOT = Path(__file__).resolve().parents[2]
HOST = ROOT / "host"
CARGO = shutil.which("cargo") or str(Path.home() / ".cargo/bin/cargo")


@pytest.fixture(scope="module")
def modebi_binary():
    subprocess.run([CARGO, "build", "-p", "modebi-cli"], cwd=HOST, check=True)
    return HOST / "target/debug/modebi"


def test_both_cli_help_outputs_advertise_new_and_legacy_pair_commands(modebi_binary, tmp_path):
    bin_dir = tmp_path / "bin"
    bin_dir.mkdir()
    shutil.copy2(modebi_binary, bin_dir / "modebi")
    shutil.copy2(HOST / "packaging/debian/gnomad", bin_dir / "gnomad")
    for command in ("modebi", "gnomad"):
        result = subprocess.run([str(bin_dir / command), "--help"], capture_output=True, text=True, check=True)
        assert "gnomad pair" in result.stdout
        assert "modebi pair" in result.stdout


def test_same_directory_wrapper_pairs_via_existing_control_socket(modebi_binary, tmp_path):
    bin_dir = tmp_path / "bin"
    bin_dir.mkdir()
    shutil.copy2(modebi_binary, bin_dir / "modebi")
    shutil.copy2(HOST / "packaging/debian/gnomad", bin_dir / "gnomad")
    socket_path = tmp_path / "control.sock"
    received = []
    with socket.socket(socket.AF_UNIX) as server:
        server.bind(str(socket_path))
        server.listen(2)

        def respond():
            for _ in range(2):
                conn, _ = server.accept()
                with conn:
                    received.append(conn.recv(4096))
                    conn.sendall(b'{"status":"ok","code":"123456","host_url":"http://localhost:8765","expires_in_seconds":300}')

        worker = threading.Thread(target=respond, daemon=True)
        worker.start()
        for command in ("modebi", "gnomad"):
            result = subprocess.run(
                [str(bin_dir / command), "pair"],
                env={**os.environ, "MODEBID_CONTROL_SOCKET": str(socket_path)},
                capture_output=True, text=True, timeout=10, check=True,
            )
            assert "GNOMAD Host pairing code" in result.stdout
            assert "code=123456" in result.stdout
        worker.join(timeout=10)
        assert not worker.is_alive()
        assert received == [b"CREATE_PAIRING_CODE\n"] * 2


def test_stage_only_deb_contains_both_executables_without_installing(tmp_path):
    output = tmp_path / "modebi-host.deb"
    # No sudo should ever run, even if setup script accidentally reaches install.
    fake_bin = tmp_path / "fake-bin"
    fake_bin.mkdir()
    sudo = fake_bin / "sudo"
    sudo.write_text("#!/bin/sh\nexit 97\n")
    sudo.chmod(0o755)
    result = subprocess.run(
        ["bash", str(ROOT / "scripts/ubuntu/setup-test-host.sh"), "--stage-only"],
        env={**os.environ, "PATH": f"{fake_bin}:{Path(CARGO).parent}:{os.environ['PATH']}",
             "MODEBI_PACKAGE_OUTPUT": str(output)},
        cwd=tmp_path, capture_output=True, text=True, timeout=300,
    )
    assert result.returncode == 0, result.stdout + result.stderr
    assert output.is_file()
    control = subprocess.run(["dpkg-deb", "--field", str(output), "Description"], capture_output=True, text=True, check=True).stdout
    assert "GNOMAD" in control and "modebi" in control
    listing = subprocess.run(["dpkg-deb", "--contents", str(output)], capture_output=True, text=True, check=True).stdout
    assert "./usr/bin/modebi\n" in listing
    assert "./usr/bin/gnomad\n" in listing
    assert "./usr/share/gnome-shell/extensions/gnomad-dock-placement@gnomad/extension.js\n" in listing
    assert "./usr/share/gnome-shell/extensions/gnomad-dock-placement@gnomad/placement.js\n" in listing
    assert "./usr/share/gnome-shell/extensions/gnomad-dock-placement@gnomad/metadata.json\n" in listing
    assert "./usr/share/modebi/probe-display-topology.py\n" in listing
    extracted = tmp_path / "extracted"
    subprocess.run(["dpkg-deb", "--extract", str(output), str(extracted)], check=True)
    for command in ("modebi", "gnomad"):
        help_text = subprocess.run([str(extracted / "usr/bin" / command), "--help"], capture_output=True, text=True, check=True).stdout
        assert "gnomad pair" in help_text and "modebi pair" in help_text
        assert "dock-placement" in help_text


def test_dock_placement_cli_controls_only_its_own_extension(modebi_binary, tmp_path):
    fake_bin = tmp_path / "bin"
    fake_bin.mkdir()
    extension_cli = fake_bin / "gnome-extensions"
    extension_cli.write_text("#!/bin/sh\nprintf '%s\\n' \"$*\" >> \"$GNOME_EXT_ARGS\"\n"
                             "if [ \"$1\" = info ]; then printf 'State: ACTIVE\\n'; fi\n")
    extension_cli.chmod(0o755)
    recorded = tmp_path / "args"
    env = {**os.environ, "PATH": f"{fake_bin}:{os.environ['PATH']}", "GNOME_EXT_ARGS": str(recorded)}
    for action in ("enable", "status", "disable"):
        result = subprocess.run([str(modebi_binary), "dock-placement", action],
                                env=env, capture_output=True, text=True)
        assert result.returncode == 0, result.stderr
    assert recorded.read_text().splitlines() == [
        "info gnomad-dock-placement@gnomad",
        "enable gnomad-dock-placement@gnomad",
        "info gnomad-dock-placement@gnomad",
        "info gnomad-dock-placement@gnomad",
        "disable gnomad-dock-placement@gnomad",
    ]


def test_dock_placement_enable_refuses_when_shell_has_not_discovered_extension(modebi_binary, tmp_path):
    fake_bin = tmp_path / "bin"
    fake_bin.mkdir()
    extension_cli = fake_bin / "gnome-extensions"
    extension_cli.write_text("#!/bin/sh\nprintf '%s\\n' \"$*\" >> \"$GNOME_EXT_ARGS\"\nexit 1\n")
    extension_cli.chmod(0o755)
    recorded = tmp_path / "args"
    result = subprocess.run(
        [str(modebi_binary), "dock-placement", "enable"],
        env={**os.environ, "PATH": f"{fake_bin}:{os.environ['PATH']}",
             "GNOME_EXT_ARGS": str(recorded)},
        capture_output=True, text=True,
    )
    assert result.returncode != 0
    assert "log out and back in" in result.stderr
    assert recorded.read_text().splitlines() == ["info gnomad-dock-placement@gnomad"]


def test_dock_placement_enable_reports_shell_error_instead_of_success(modebi_binary, tmp_path):
    fake_bin = tmp_path / "bin"
    fake_bin.mkdir()
    extension_cli = fake_bin / "gnome-extensions"
    extension_cli.write_text("#!/bin/sh\nif [ \"$1\" = info ]; then printf 'State: ERROR\\n'; fi\n")
    extension_cli.chmod(0o755)
    result = subprocess.run(
        [str(modebi_binary), "dock-placement", "enable"],
        env={**os.environ, "PATH": f"{fake_bin}:{os.environ['PATH']}"},
        capture_output=True, text=True,
    )
    assert result.returncode != 0
    assert "did not become active" in result.stderr
