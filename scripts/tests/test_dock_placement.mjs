import test from 'node:test';
import assert from 'node:assert/strict';
import {dockLaunchSource, PlacementRequests, placeWindow} from '../../host/gnome-shell/gnomad-dock-placement@gnomad/placement.js';

function actor(parent = null, properties = {}) {
    return {get_parent: () => parent, get_name: () => properties.name ?? '', ...properties};
}
function ubuntuIcon(appId, monitorIndex, dockName = 'dashtodockContainer') {
    const dock = actor(null, {name: dockName});
    const icon = actor(dock, {monitorIndex, app: {get_id: () => appId}});
    return actor(icon);
}

test('recognizes only an Ubuntu Dock app icon, not a random actor or another dock', () => {
    assert.deepEqual(dockLaunchSource(ubuntuIcon('org.gnome.Nautilus.desktop', 1)),
        {appId: 'org.gnome.Nautilus.desktop', monitorIndex: 1});
    assert.equal(dockLaunchSource(ubuntuIcon('org.gnome.Nautilus.desktop', 1, 'otherDock')), null);
    assert.equal(dockLaunchSource(actor()), null);
    assert.equal(dockLaunchSource(ubuntuIcon('', 1)), null);
});

test('a new matching app window receives the monitor of the clicked phone dock', () => {
    const requests = new PlacementRequests();
    requests.record({appId: 'org.gnome.Nautilus.desktop', monitorIndex: 1}, 1, 2, 1000);
    assert.equal(requests.consume('org.gnome.Nautilus.desktop', 1100), 1);
    assert.equal(requests.consume('org.gnome.Nautilus.desktop', 1101), null);
});

test('physical dock is relative too when phone display exists, but no phone means no effect', () => {
    const requests = new PlacementRequests();
    requests.record({appId: 'org.gnome.Nautilus.desktop', monitorIndex: 0}, 1, 2, 1000);
    assert.equal(requests.consume('org.gnome.Nautilus.desktop', 1100), 0);
    requests.record({appId: 'org.gnome.Nautilus.desktop', monitorIndex: 0}, -1, 1, 1200);
    assert.equal(requests.consume('org.gnome.Nautilus.desktop', 1300), null);
});

test('unrelated app cannot consume a request; stale request expires', () => {
    const requests = new PlacementRequests();
    requests.record({appId: 'org.gnome.Nautilus.desktop', monitorIndex: 1}, 1, 2, 1000);
    assert.equal(requests.consume('org.gnome.Terminal.desktop', 1050), null);
    assert.equal(requests.consume('org.gnome.Nautilus.desktop', 6001), null);
});

test('rapid taps of the same app on two docks are ambiguous and do not move anything', () => {
    const requests = new PlacementRequests();
    requests.record({appId: 'org.gnome.Nautilus.desktop', monitorIndex: 1}, 1, 2, 1000);
    requests.record({appId: 'org.gnome.Nautilus.desktop', monitorIndex: 0}, 1, 2, 1010);
    assert.equal(requests.consume('org.gnome.Nautilus.desktop', 1020), null);
});

test('monitor-layout change clears all pending placements even if phone reconnects quickly', () => {
    const requests = new PlacementRequests();
    requests.record({appId: 'org.gnome.Nautilus.desktop', monitorIndex: 1}, 1, 2, 1000);
    requests.clear();
    assert.equal(requests.consume('org.gnome.Nautilus.desktop', 1100, 1), null);
});

test('invalid indexes and unsupported monitor topologies are ignored', () => {
    const requests = new PlacementRequests();
    requests.record({appId: 'org.gnome.Nautilus.desktop', monitorIndex: 2}, 1, 2, 1000);
    requests.record({appId: 'org.gnome.Nautilus.desktop', monitorIndex: 0}, 2, 3, 1000);
    assert.equal(requests.consume('org.gnome.Nautilus.desktop', 1100), null);
});

function fakeWindow(monitor, type = 0) {
    const moves = [];
    return {
        moves,
        get_monitor: () => monitor,
        get_window_type: () => type,
        get_transient_for: () => null,
        is_skip_taskbar: () => false,
        move_to_monitor: index => moves.push(index),
    };
}

test('wrong-monitor new normal window moves to the tapped phone or physical dock', () => {
    for (const [source, current] of [[1, 0], [0, 1]]) {
        const requests = new PlacementRequests();
        const win = fakeWindow(current);
        requests.record({appId: 'org.gnome.Nautilus.desktop', monitorIndex: source}, 1, 2, 1000);
        assert.equal(placeWindow(requests, win, 'org.gnome.Nautilus.desktop', 1100, 1, 2, 0), true);
        assert.deepEqual(win.moves, [source]);
    }
});

test('already-correct and unrelated windows are untouched', () => {
    const requests = new PlacementRequests();
    const win = fakeWindow(1);
    requests.record({appId: 'org.gnome.Nautilus.desktop', monitorIndex: 1}, 1, 2, 1000);
    assert.equal(placeWindow(requests, win, 'org.gnome.Other.desktop', 1100, 1, 2, 0), false);
    assert.equal(placeWindow(requests, win, 'org.gnome.Nautilus.desktop', 1200, 1, 2, 0), false);
    assert.deepEqual(win.moves, []);
});

test('topology changed after click, dialog window, or transient window never moves', () => {
    for (const [window, phone, monitors] of [
        [fakeWindow(0), -1, 1],
        [fakeWindow(0, 1), 1, 2],
        [{...fakeWindow(0), get_transient_for: () => ({})}, 1, 2],
    ]) {
        const requests = new PlacementRequests();
        requests.record({appId: 'org.gnome.Nautilus.desktop', monitorIndex: 1}, 1, 2, 1000);
        assert.equal(placeWindow(requests, window, 'org.gnome.Nautilus.desktop', 1100, phone, monitors, 0), false);
        assert.deepEqual(window.moves, []);
    }
});
