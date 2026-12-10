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
