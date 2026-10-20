// Temporary diagnostic only: never changes a window, monitor, setting, or input.
import Shell from 'gi://Shell';
import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';

const PREFIX = '[GNOMAD-WINDOW-OBS]';

export default class GnomadWindowObserver extends Extension {
    enable() {
        this._windows = new Map();
        this._createdId = global.display.connect('window-created', (_display, window) => {
            try {
                this._observe(window);
            } catch (error) {
                console.error(`${PREFIX} observe failed: ${error}`);
            }
        });
        console.log(`${PREFIX} enabled monitors=${JSON.stringify(this._monitors())}`);
    }

    _monitors() {
        return Main.layoutManager.monitors.map((m, index) => ({
            index, x: m.x, y: m.y, width: m.width, height: m.height,
        }));
    }

    _describe(window) {
        const app = Shell.WindowTracker.get_default().get_window_app(window);
        const [pointerX, pointerY] = global.get_pointer();
        const focus = global.display.focus_window;
        return JSON.stringify({
            id: window.get_id(),
            app: app?.get_id() ?? null,
            monitor: window.get_monitor(),
            type: window.get_window_type(),
            pointer: [pointerX, pointerY],
            focusMonitor: focus?.get_monitor() ?? null,
            monitors: this._monitors(),
        });
    }

    _observe(window) {
        console.log(`${PREFIX} created ${this._describe(window)}`);
        const actor = window.get_compositor_private();
        if (!actor) {
            console.log(`${PREFIX} no-actor id=${window.get_id()}`);
            return;
        }
        const firstFrameId = actor.connect('first-frame', () => {
            console.log(`${PREFIX} first-frame ${this._describe(window)}`);
            this._disconnectActor(actor);
        });
        const destroyId = actor.connect('destroy', () => this._disconnectActor(actor));
        this._windows.set(actor, [firstFrameId, destroyId]);
    }

    _disconnectActor(actor) {
        const ids = this._windows?.get(actor);
        if (!ids)
            return;
        this._windows.delete(actor);
        for (const id of ids)
            actor.disconnect(id);
    }

    disable() {
        if (this._createdId) {
            global.display.disconnect(this._createdId);
            this._createdId = 0;
        }
        if (this._windows) {
            for (const actor of this._windows.keys())
                this._disconnectActor(actor);
            this._windows = null;
        }
        console.log(`${PREFIX} disabled`);
    }
}
