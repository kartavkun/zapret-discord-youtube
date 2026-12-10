const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const path = require('node:path');
const test = require('node:test');

const source = readFileSync(path.join(__dirname,
    '../openwrt/luci/root/www/luci-static/resources/view/zapret-configs.js'), 'utf8');

test('strategy test runs browser requests and reports success, failure and timeout', async () => {
    const requests = [];
    const scheduled = new Map();
    const E = (tag, attrs, children) => ({
        tag, attrs, children,
        replaceChildren(...items) { this.children = items; }
    });
    const fakeWindow = {
        setTimeout(callback, delay) {
            assert.equal(delay, 8000);
            const timer = Symbol();
            scheduled.set(timer, callback);
            return timer;
        },
        clearTimeout(timer) { scheduled.delete(timer); }
    };
    const fetch = (url, options) => {
        requests.push({ url, options });
        if (url.includes('youtubei.googleapis.com'))
            return Promise.reject(new TypeError('Failed to fetch'));
        if (url.includes('redirector.googlevideo.com'))
            return new Promise((resolve, reject) => {
                options.signal.addEventListener('abort', () => reject(new Error('aborted')));
            });
        return Promise.resolve({ type: 'opaque', status: 0 });
    };
    const view = new Function('view', 'rpc', 'ui', 'E', 'window', 'fetch', source)(
        { extend: definition => definition }, { declare: () => {} }, {}, E, fakeWindow, fetch
    );

    const panel = view.strategyTest('general');
    const [, , button, results] = panel.children;
    assert.equal(requests.length, 0);
    const run = button.attrs.click();
    assert.equal(button.disabled, true);
    assert.equal(requests.length, 6);
    assert.ok(requests.every(({ url, options }) => url.startsWith('https://') &&
        options.method === 'HEAD' && options.mode === 'no-cors' && options.credentials === 'omit'));
    await Promise.resolve();
    for (const callback of scheduled.values())
        callback();
    await run;

    assert.match(results.children[0].textContent, /Получен HTTPS-ответ/);
    assert.match(results.children[1].textContent, /Нет HTTPS-ответа/);
    assert.match(results.children[3].textContent, /Тайм-аут/);
    assert.equal(button.disabled, false);
    assert.equal(scheduled.size, 0);
});

test('full scan ranks successful presets and restores after the last attempt', async () => {
    const calls = [];
    const E = (tag, attrs, children) => ({
        tag, attrs, children,
        replaceChildren(...items) { this.children = items; }
    });
    let active;
    const rpc = {
        declare: ({ method }) => async (...args) => {
            calls.push([method, ...args]);
            if (method === 'scan_begin') return { token: 'scan-token' };
            if (method === 'scan_apply') active = args[1];
            if (method === 'scan_end') active = null;
            if (method === 'status') return { busy: false, code: 0 };
            return { accepted: true };
        }
    };
    const fakeWindow = { setTimeout: () => 1, clearTimeout: () => {} };
    const fetch = async url => {
        if (active === 'general' && url.includes('youtube'))
            throw new TypeError('Failed to fetch');
        return { type: 'opaque', status: 0 };
    };
    const view = new Function('view', 'rpc', 'ui', 'E', 'window', 'fetch', source)(
        { extend: definition => definition }, rpc, {}, E, fakeWindow, fetch
    );
    view.panel = E('div');
    const section = view.strategyScan(['general', 'general(ALT)']);
    const [, , begin, , cancel, output] = section.children;
    view.panel.querySelectorAll = () => [begin, cancel];
    await begin.attrs.click();

    assert.deepEqual(calls.filter(([method]) => method !== 'status'), [
        ['scan_begin'], ['scan_apply', 'scan-token', 'general'],
        ['scan_apply', 'scan-token', 'general(ALT)'], ['scan_end', 'scan-token']
    ]);
    assert.match(output.children[0].children[1].children.join(' '), /6\/6: general\(ALT\)/);
    assert.equal(begin.disabled, false);
    assert.equal(cancel.disabled, true);
});
