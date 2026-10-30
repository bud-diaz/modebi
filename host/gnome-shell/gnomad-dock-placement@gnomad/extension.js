import Meta from 'gi://Meta';
import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';
import {placeWindow} from './placement.js';

// Mutter names each virtual (non-physical) output it creates "Meta-N", where N
// increments for the lifetime of the GNOME session -- it is not reused once a
// virtual monitor is destroyed. A freshly logged-in session's first Phone
// Display connection is "Meta-0", but any later reconnect without a logout
// gets a higher index. Never hard-code the index; scan for whichever one
// currently exists.
const MAX_META_CONNECTOR_INDEX = 31;

function phoneMonitorIndex() {
    const manager = global.backend.get_monitor_manager?.() ?? Meta.MonitorManager.get();
    for (let i = 0; i <= MAX_META_CONNECTOR_INDEX; i++) {
        const index = manager.get_monitor_for_connector(`Meta-${i}`);
        if (index >= 0)
            return index;
    }
    return -1;
}

export default class GnomadDockPlacement extends Extension {
    enable() {
        this._frames = new Map();
        this._windowId = global.display.connect('window-created', (_display, window) => {
            const actor = window.get_compositor_private();
            if (!actor)
                return;
            // GNOME Shell's first-frame signal is where the monitor is settled;
            // do not reposition any existing window.
            const frameId = actor.connect('first-frame', () => {
                this._forget(actor);
                try {
                    const moved = placeWindow(window, phoneMonitorIndex(), Meta.WindowType.NORMAL);
                    if (moved)
                        console.log(`[GNOMAD dock placement] moved ${window.get_wm_class()} to phone monitor`);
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
        if (this._windowId) {
            global.display.disconnect(this._windowId);
            this._windowId = null;
        }
        for (const actor of [...this._frames.keys()])
            this._forget(actor);
        this._frames = null;
    }
}
