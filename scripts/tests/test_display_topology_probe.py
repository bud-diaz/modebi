"""Offline tests for the read-only display-state summarizer."""
import importlib.util
from pathlib import Path


SCRIPT = Path(__file__).resolve().parents[1] / "ubuntu" / "probe-display-topology.py"
spec = importlib.util.spec_from_file_location("display_topology_probe", SCRIPT)
assert spec is not None and spec.loader is not None
probe = importlib.util.module_from_spec(spec)
spec.loader.exec_module(probe)


def mode(name, width, height, current=False):
    return (name, width, height, 30.0, 1.0, [1.0, 2.0, 3.75],
            {"is-current": True} if current else {})


def test_mirror_topology_keeps_physical_primary():
    state = (1, [(("HDMI-2", "SHP", "TV", "serial"),
                  [mode("3840x2160@30.000", 3840, 2160, True)], {})],
             [(0, 0, 2.0, 0, True, [("HDMI-2", "SHP", "TV", "serial")], {})], {})
    result = probe.summarize(state)
    assert result["monitors"][0]["current_pixels"] == [3840, 2160]
    assert result["logical_monitors"][0]["primary"] is True
    assert result["logical_monitors"][0]["connectors"] == ["HDMI-2"]


def test_extend_topology_distinguishes_virtual_from_physical_and_no_mode():
    state = (3, [
        (("HDMI-2", "SHP", "TV", "serial"),
         [mode("3840x2160@30.000", 3840, 2160, True)], {}),
        (("RDP-1", "", "", ""), [mode("720x1280@60.000", 720, 1280)], {}),
    ], [
        (0, 0, 2.0, 0, True, [("HDMI-2", "SHP", "TV", "serial")], {}),
        (1920, 0, 1.0, 0, False, [("RDP-1", "", "", "")], {}),
    ], {})
    result = probe.summarize(state)
    assert result["monitors"][0]["current_mode"] == "3840x2160@30.000"
    assert result["monitors"][1]["current_mode"] is None
    assert result["logical_monitors"][1]["connectors"] == ["RDP-1"]
    assert result["logical_monitors"][1]["primary"] is False
    assert result["logical_monitors"][0]["primary"] is True
