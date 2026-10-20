#!/usr/bin/python3
"""Read-only GNOME display inventory. Never calls ApplyMonitorsConfig.

Run before and while an ordinary GRD 'extend' phone session is connected:
    /usr/bin/python3 scripts/ubuntu/probe-display-topology.py
The command reads Bud's *user session bus*; no sudo or service restart.
"""
import json
import sys


def summarize(state):
    serial, monitors, logical_monitors, _properties = state
    physical = []
    for spec, modes, _properties in monitors:
        current = next((mode for mode in modes if mode[6].get("is-current")), None)
        physical.append({
            "connector": spec[0],
            "current_mode": current[0] if current else None,
            "current_pixels": [current[1], current[2]] if current else None,
            "supported_scales": current[5] if current else [],
        })
    logical = [
        {
            "connectors": [spec[0] for spec in monitor_specs],
            "origin": [x, y],
            "scale": scale,
            "transform": transform,
            "primary": primary,
        }
        for x, y, scale, transform, primary, monitor_specs, _props in logical_monitors
    ]
    return {"serial": serial, "monitors": physical, "logical_monitors": logical}


def main():
    try:
        from gi.repository import Gio
        proxy = Gio.DBusProxy.new_for_bus_sync(
            Gio.BusType.SESSION, Gio.DBusProxyFlags.DO_NOT_AUTO_START, None,
            "org.gnome.Mutter.DisplayConfig", "/org/gnome/Mutter/DisplayConfig",
            "org.gnome.Mutter.DisplayConfig", None,
        )
        state = proxy.call_sync(
            "GetCurrentState", None, Gio.DBusCallFlags.NO_AUTO_START, 5000, None,
        ).unpack()
        print(json.dumps(summarize(state), indent=2))
    except Exception as error:
        print(f"Read-only display probe failed: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
