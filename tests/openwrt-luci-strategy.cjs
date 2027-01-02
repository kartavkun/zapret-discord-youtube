const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const path = require('node:path');
const test = require('node:test');

const source = readFileSync(path.join(__dirname,
    '../openwrt/luci/root/www/luci-static/resources/view/zapret-configs.js'), 'utf8');

test('client selection shows the addresses and keeps only browser checks', () => {
    const E = (tag, attrs, children) => ({
        children, replaceChildren(...items) { this.children = items; }
    });
    const view = new Function('view', 'rpc', 'E', 'L', source)(
        { extend: definition => definition }, { declare: () => {} }, E, { hasViewPermission: () => true }
    );
    const status = { installed: true, running: true, strategy: 'general', strategies: ['general'] };
    view.render(status);
    assert.match(JSON.stringify(view.panel), /Проверить все стратегии на роутере/);
    view.update({ ...status, clients: '192.168.1.10' });
    const panel = JSON.stringify(view.panel);
    assert.ok(panel.includes('192.168.1.10'));
    assert.doesNotMatch(panel, /Проверить все стратегии на роутере/);
    assert.match(panel, /Проверить все стратегии из браузера/);
});

test('device picker keeps offline addresses, validates selections and can return to all devices', async () => {
    const nodes = [];
    const E = (tag, attrs, children) => {
        const node = { tag, value: '', ...attrs, children, focus() {} };
        nodes.push(node);
        return node;
    };
    const calls = [];
    const rpc = { declare: ({ method }) => async (...args) => {
        if (method === 'getHostHints') return { mac: { name: 'Laptop', ipaddrs: ['192.168.1.10'] } };
        if (method === 'status') return { strategy: 'general', game: 'off', clients: '192.168.1.20' };
        calls.push([method, ...args]);
    } };
    const validation = { parseIPv4: ip => require('node:net').isIPv4(ip) ? ip.split('.').map(Number) : null };
    const view = new Function('view', 'rpc', 'ui', 'E', 'validation', source)(
        { extend: definition => definition }, rpc, { addNotification() {} }, E, validation
    );
    view.run = request => request();
    view.settings(await view.load());
    const [laptop, offline] = nodes.filter(node => node.type === 'checkbox');
    const scope = nodes.find(node => node.id === 'zapret-scope');
    const manual = nodes.find(node => node.type === 'text');
    const apply = nodes.find(node => node.tag === 'button').click;
    assert.equal(scope.value, 'selected');
    assert.equal(offline.checked, true);
    assert.equal(laptop.checked, false);
    offline.checked = false;
    await apply();
    manual.value = 'all';
    await apply();
    assert.equal(calls.length, 0);
    laptop.checked = true;
    manual.value = '192.168.1.10, 192.168.1.30';
    await apply();
    scope.value = 'all';
    scope.change();
    await apply();
    assert.deepEqual(calls, [
        ['apply', 'general', 'off', '192.168.1.10 192.168.1.30'],
        ['apply', 'general', 'off', 'all']
    ]);
});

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
