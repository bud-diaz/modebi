import test from 'node:test';
import assert from 'node:assert/strict';
import {placeWindow} from '../../host/gnome-shell/gnomad-dock-placement@gnomad/placement.js';

const NORMAL = 0;
const DIALOG = 1;

function fakeWindow(monitor, type = NORMAL, properties = {}) {
    const moves = [];
    return {
        moves,
        get_monitor: () => monitor,
        get_window_type: () => type,
        get_transient_for: () => null,
        is_skip_taskbar: () => false,
        move_to_monitor: index => moves.push(index),
        ...properties,
    };
}

test('no Meta-0 monitor means the window is never moved', () => {
    const win = fakeWindow(0);
    assert.equal(placeWindow(win, -1, NORMAL), false);
    assert.deepEqual(win.moves, []);
});

test('eligible normal window not yet on the phone monitor moves there', () => {
    const win = fakeWindow(0);
    assert.equal(placeWindow(win, 1, NORMAL), true);
    assert.deepEqual(win.moves, [1]);
});

test('window already on the phone monitor is a no-op (idempotent)', () => {
    const win = fakeWindow(1);
    assert.equal(placeWindow(win, 1, NORMAL), false);
    assert.deepEqual(win.moves, []);
});

test('transient/dialog window is never moved', () => {
    const win = fakeWindow(0, NORMAL, {get_transient_for: () => ({})});
    assert.equal(placeWindow(win, 1, NORMAL), false);
    assert.deepEqual(win.moves, []);
});

test('non-normal window type is never moved', () => {
    const win = fakeWindow(0, DIALOG);
    assert.equal(placeWindow(win, 1, NORMAL), false);
    assert.deepEqual(win.moves, []);
});

test('skip-taskbar window is never moved', () => {
    const win = fakeWindow(0, NORMAL, {is_skip_taskbar: () => true});
    assert.equal(placeWindow(win, 1, NORMAL), false);
    assert.deepEqual(win.moves, []);
});
