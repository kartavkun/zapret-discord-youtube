'use strict';
'require view';
'require rpc';
'require ui';

const getStatus = rpc.declare({ object: 'zapret-configs', method: 'status', reject: true });
const applyPreset = rpc.declare({
	object: 'zapret-configs', method: 'apply', params: ['strategy', 'game'], reject: true
});
const controlService = rpc.declare({
	object: 'zapret-configs', method: 'service', params: ['action'], reject: true
});

const runRouterScan = rpc.declare({ object: 'zapret-configs', method: 'scan_run', reject: true });
const startScan = rpc.declare({ object: 'zapret-configs', method: 'scan_begin', reject: true });
const scanStrategy = rpc.declare({
	object: 'zapret-configs', method: 'scan_apply', params: ['token', 'strategy'], reject: true
});
const endScan = rpc.declare({
	object: 'zapret-configs', method: 'scan_end', params: ['token'], reject: true
});

const endpoints = [
	['YouTube', 'https://www.youtube.com/'],
	['YouTube API', 'https://youtubei.googleapis.com/'],
	['Изображения YouTube', 'https://i.ytimg.com/'],
	['Видеосерверы YouTube', 'https://redirector.googlevideo.com/'],
	['Discord', 'https://discord.com/'],
	['Discord CDN', 'https://cdn.discordapp.com/']
];

async function checkEndpoint(url) {
	const controller = new AbortController();
	const timer = window.setTimeout(() => controller.abort(), 8000);
	try {
		await fetch(url, {
			method: 'HEAD',
			mode: 'no-cors',
			credentials: 'omit',
			cache: 'no-store',
			referrerPolicy: 'no-referrer',
			signal: controller.signal
		});
		return 'Получен HTTPS-ответ';
	} catch {
		return controller.signal.aborted ? 'Тайм-аут' : 'Нет HTTPS-ответа';
	} finally {
		window.clearTimeout(timer);
	}
}

function button(label, action, primary) {
	return E('button', {
		type: 'button',
		class: 'btn cbi-button ' + (primary ? 'cbi-button-apply' : 'cbi-button-action'),
		click: action
	}, [label]);
}

return view.extend({
	handleSave: null,
	handleSaveApply: null,
	handleReset: null,

	load: getStatus,

	render: function(status) {
		this.panel = E('div');
		this.update(status);
		return E('div', {}, [E('h2', {}, ['Zapret']), this.panel]);
	},

	update: function(status) {
		const content = [];
		if (status?.error)
			content.push(E('p', { class: 'alert-message error' }, [status.error]));
		else if (!status?.installed)
			content.push(E('p', {}, ['Установите Zapret через SSH командой sh setup.sh.']));
		else {
			content.push(E('p', {}, [
				status.running ? 'Служба запущена. ' : 'Служба остановлена. ',
				status.enabled ? 'Автозапуск включён.' : 'Автозапуск выключен.'
			]));
			if (status.scanning) {
				content.push(E('p', { class: 'spinning' }, [status.scan_progress ? `Перебор на роутере · ${status.scan_progress}` : 'Идёт перебор стратегий.']));
				window.setTimeout(() => this.refresh(), 3000);
			} else if (status.busy) {
				content.push(E('p', { class: 'spinning' }, ['Выполняется операция…']));
				window.setTimeout(() => this.refresh(), 1500);
			} else {
				if (L.hasViewPermission())
					content.push(this.settings(status), this.service(status));
				else
					content.push(E('p', {}, [
						`Стратегия: ${status.strategy || 'не выбрана'}. GameFilter: ${status.game}.`
					]));
				if (status.running && status.strategy) {
					content.push(this.strategyTest(status.strategy));
					if (L.hasViewPermission())
						content.push(
							button('Проверить все стратегии на роутере', () => this.run(runRouterScan), true),
							this.strategyScan(status.strategies || [])
						);
				}
				if (status.code != null) {
					content.push(E('p', { class: status.code ? 'alert-message error' : 'alert-message success' }, [
						status.code ? 'Операция завершилась с ошибкой.' : 'Операция выполнена.'
					]));
					if (status.output)
						content.push(E('details', {}, [E('summary', {}, ['Результат операции']), E('pre', {}, [status.output])]));
				}
			}
		}
		this.panel.replaceChildren(...content);
	},

	settings: function(status) {
		const strategy = E('select', { id: 'zapret-strategy', required: true, class: 'cbi-input-select' },
			(status.strategies || []).map(name => E('option', { value: name }, [name])));
		strategy.value = status.strategy;
		if (!strategy.value)
			strategy.prepend(E('option', { value: '', disabled: true, selected: true }, ['Выберите стратегию']));
		const modes = { off: 'Выключен', tcp: 'TCP', udp: 'UDP', all: 'TCP и UDP' };
		const game = E('select', { id: 'zapret-game', class: 'cbi-input-select' },
			Object.keys(modes).map(key => E('option', { value: key }, [modes[key]])));
		game.value = status.game;

		return E('div', { class: 'cbi-section' }, [
			E('div', { class: 'cbi-value' }, [
				E('label', { class: 'cbi-value-title', for: strategy.id }, ['Стратегия']),
				E('div', { class: 'cbi-value-field' }, [strategy])
			]),
			E('div', { class: 'cbi-value' }, [
				E('label', { class: 'cbi-value-title', for: game.id }, ['GameFilter']),
				E('div', { class: 'cbi-value-field' }, [game])
			]),
			button('Применить', () => {
				if (!strategy.value) {
					strategy.reportValidity();
					return;
				}
				return this.run(() => applyPreset(strategy.value, game.value));
			}, true)
		]);
	},

	service: function(status) {
		const actions = [
			status.running ? ['stop', 'Остановить'] : ['start', 'Запустить'],
			['restart', 'Перезапустить'],
			status.enabled ? ['disable', 'Выключить автозапуск'] : ['enable', 'Включить автозапуск']
		];
		if (status.backup)
			actions.push(['restore', 'Восстановить предыдущий config']);

		return E('div', { class: 'cbi-section' }, actions.map(([action, label]) =>
			E('span', { class: 'cbi-button-group' }, [button(label, () => this.run(() => controlService(action)), false), ' '])
		));
	},

	strategyTest: function(strategy) {
		const results = E('ul', { 'aria-live': 'polite' });
		const testButton = button('Проверить активную стратегию', async () => {
			testButton.disabled = true;
			const rows = endpoints.map(([label, url]) =>
				E('li', {}, [`${label} (${new URL(url).hostname}) — проверяется…`]));
			results.replaceChildren(...rows);

			try {
				await Promise.all(endpoints.map(async ([label, url], index) => {
					const result = await checkEndpoint(url);
					rows[index].textContent = `${label} (${new URL(url).hostname}) — ${result}`;
				}));
			} finally {
				testButton.disabled = false;
			}
		}, false);

		return E('div', { class: 'cbi-section' }, [
			E('h3', {}, [`Проверка стратегии ${strategy}`]),
			E('p', {}, ['Запросы отправляются из этого браузера. Проверяется HTTPS-доступ.']),
			testButton, results
		]);
	},

	strategyScan: function(strategies) {
		const output = E('div', { 'aria-live': 'polite' });
		const cancel = button('Остановить перебор', () => { this.scanCancelled = true; }, false);
		cancel.disabled = true;
		const begin = button('Проверить все стратегии из браузера', async () => {
			const controls = Array.from(this.panel.querySelectorAll('button'));
			controls.forEach(control => { control.disabled = true; });
			cancel.disabled = false;
			this.scanCancelled = false;
			const results = [];
			let token;
			let failure;
			try {
				const session = await startScan();
				if (!session.token)
					throw new Error(session.error || 'Не удалось начать перебор.');
				token = session.token;
				for (const strategy of strategies) {
					if (this.scanCancelled)
						break;
					output.replaceChildren(E('p', { class: 'spinning' }, [
						`${results.length + 1}/${strategies.length} · ${strategy}`
					]));
					const run = await this.waitForScanJob(await scanStrategy(token, strategy));
					if (run.code !== 0) {
						results.push({ strategy, count: -1, detail: run.output || 'Ошибка запуска' });
						continue;
					}
					const checks = await Promise.all(endpoints.map(([, url]) => checkEndpoint(url)));
					results.push({
						strategy,
						count: checks.filter(result => result === 'Получен HTTPS-ответ').length,
						detail: endpoints.filter((_, index) => checks[index] !== 'Получен HTTPS-ответ')
							.map(([label]) => label).join(', ')
					});
				}
			} catch (error) {
				failure = error.message;
			} finally {
				if (token) {
					try {
						const restored = await this.waitForScanJob(await endScan(token));
						if (restored.code !== 0)
							throw new Error('Не удалось восстановить исходную стратегию сразу. Роутер повторит попытку.');
					} catch (error) {
						failure = failure ? `${failure} ${error.message}` : error.message;
					}
				}
				controls.forEach(control => { control.disabled = false; });
				cancel.disabled = true;
			}
			output.replaceChildren(this.scanResults(results, strategies.length, failure));
		}, false);

		return E('div', { class: 'cbi-section' }, [
			E('h3', {}, ['Проверка с устройства']),
			E('p', {}, [
				'Запускайте с клиента без VPN, TUN и прокси. Временно переключает стратегии для всей сети. ',
				'Браузер может переиспользовать соединения. После теста роутер возвращает исходную стратегию.'
			]),
			begin, ' ', cancel, output
		]);
	},

	waitForScanJob: async function(reply) {
		if (!reply.accepted)
			throw new Error(reply.error || 'Не удалось запустить операцию.');
		for (let attempt = 0; attempt < 480; attempt++) {
			const status = await getStatus();
			if (!status.busy)
				return status;
			await new Promise(resolve => window.setTimeout(resolve, 1000));
		}
		throw new Error('Роутер не завершил операцию вовремя.');
	},

	scanResults: function(results, total, failure) {
		results.sort((a, b) => b.count - a.count);
		const best = results[0]?.count || 0;
		const winners = best > 0 ? results.filter(row => row.count === best).map(row => row.strategy) : [];
		const rows = results.map(row => E('tr', { class: 'tr' }, [
			E('td', { class: 'td' }, [row.strategy]),
			E('td', { class: 'td' }, [row.count < 0 ? 'Ошибка запуска' : `${row.count}/${endpoints.length}`]),
			E('td', { class: 'td', style: 'white-space: pre-wrap' }, [row.detail])
		]));
		return E('div', {}, [
			failure ? E('p', { class: 'alert-message error' }, [failure]) : '',
			E('p', {}, [
				`Проверено ${results.length} из ${total}. `,
				winners.length ? `Лучший результат — ${best}/${endpoints.length}: ${winners.join(', ')}.` :
					'Успешных ответов нет.'
			]),
			E('table', { class: 'table' }, [
				E('tr', { class: 'tr table-titles' }, ['Стратегия', 'HTTPS-ответы', 'Сбои']
					.map(title => E('th', { class: 'th' }, [title]))),
				...rows
			])
		]);
	},

	refresh: function() {
		return getStatus().then(status => this.update(status)).catch(error => {
			ui.addNotification(null, E('p', {}, [error.message]));
			this.panel.replaceChildren(button('Обновить состояние', () => this.refresh(), false));
		});
	},

	run: async function(request) {
		const buttons = Array.from(this.panel.querySelectorAll('button'));
		buttons.forEach(el => { el.disabled = true; });
		try {
			const result = await request();
			if (!result.accepted)
				throw new Error(result.error || 'Не удалось запустить операцию.');
			await this.refresh();
		} catch (error) {
			ui.addNotification(null, E('p', {}, [error.message]));
			buttons.forEach(el => { el.disabled = false; });
		}
	}
});
