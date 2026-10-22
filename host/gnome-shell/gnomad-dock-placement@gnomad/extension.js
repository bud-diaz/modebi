import Clutter from 'gi://Clutter';
import GLib from 'gi://GLib';
import Meta from 'gi://Meta';
import Shell from 'gi://Shell';
import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import {ExtensionState} from 'resource:///org/gnome/shell/misc/extensionUtils.js';
import {dockLaunchSource, PlacementRequests, placeWindow} from './placement.js';

const PHONE_CONNECTOR = 'Meta-0'; // GNOME Remote Desktop's virtual monitor
const DOCK_UUID = 'ubuntu-dock@ubuntu.com';

function phoneMonitorIndex() {
    const manager = global.backend.get_monitor_manager?.() ?? Meta.MonitorManager.get();
    return manager.get_monitor_for_connector(PHONE_CONNECTOR);
}

export default class GnomadDockPlacement extends Extension {
    enable() {
        this._requests = new PlacementRequests();
        this._frames = new Map();
        this._tracker = Shell.WindowTracker.get_default();
        this._monitorsId = Main.layoutManager.connect('monitors-changed',
            () => this._requests.clear());
        this._pressId = global.stage.connect('captured-event', (_stage, event) => {
            try {
                if (event.type() === Clutter.EventType.BUTTON_PRESS &&
                    event.get_button() === 1 &&
                    [ExtensionState.ENABLED, ExtensionState.ACTIVE].includes(
                        Main.extensionManager.lookup(DOCK_UUID)?.state)) {
                    const source = dockLaunchSource(event.get_source());
                    if (source) {
                        this._requests.record(source, phoneMonitorIndex(),
                            Main.layoutManager.monitors.length,
                            GLib.get_monotonic_time() / 1000);
                    }
                }
            } catch (error) {
                console.error('[GNOMAD dock placement] unable to record dock launch', error);
            }
            // Never intercept or alter the click itself.
            return Clutter.EVENT_PROPAGATE;
        });
        this._windowId = global.display.connect('window-created', (_display, window) => {
            const actor = window.get_compositor_private();
            if (!actor)
                return;
            // GNOME Shell's first-frame signal is where the app association and
            // monitor are available; do not reposition any existing window.
            const frameId = actor.connect('first-frame', () => {
                this._forget(actor);
                try {
                    const appId = this._tracker.get_window_app(window)?.get_id();
                    const moved = placeWindow(this._requests, window, appId,
                        GLib.get_monotonic_time() / 1000,
                        phoneMonitorIndex(), Main.layoutManager.monitors.length,
                        Meta.WindowType.NORMAL);
                    if (moved)
                        console.log(`[GNOMAD dock placement] corrected ${appId}`);
                } catch (error) {
                    console.error('[GNOMAD dock placement] unable to place window', error);
                }
            });
            const destroyId = actor.connect('destroy', () => this._forget(actor));
            this._frames.set(actor, [frameId, destroyId]);
        });
    }

    _forget(actor) {
        const ids = this._frames?.get(actor);
        if (!ids)
            return;
        this._frames.delete(actor);
        for (const id of ids)
            actor.disconnect(id);
    }

    disable() {
        if (this._monitorsId) {
            Main.layoutManager.disconnect(this._monitorsId);
            this._monitorsId = null;
        }
        if (this._pressId) {
            global.stage.disconnect(this._pressId);
            this._pressId = null;
        }
        if (this._windowId) {
            global.display.disconnect(this._windowId);
            this._windowId = null;
        }
        for (const actor of [...this._frames.keys()])
            this._forget(actor);
        this._frames = null;
        this._requests?.clear();
        this._requests = null;
        this._tracker = null;
    }
}
