// Keeps Safari's declarativeNetRequest rules in step with the running
// session, the same way the Chrome extension does.
//
// Reading the state has two routes. Direct fetch is the fast one and is what
// Chrome uses. Safari applies App Transport Security to the extension's own
// requests, so if loopback ever stops being exempt the fetch fails — and the
// native handler, which runs outside that restriction, answers instead.
// Falling back rather than giving up is the point: an extension that can't
// read the session either blocks nothing or blocks forever.

const ENDPOINT = "http://127.0.0.1:53117/state";
// Safari clamps alarm periods to 30s, so this asks for the floor rather than
// pretending a shorter one will be honoured. A session that has just started
// is picked up on the next tick at the latest.
const POLL_PERIOD_MINUTES = 0.5;

async function fetchStateDirect() {
    try {
        const res = await fetch(ENDPOINT, { cache: "no-store" });
        if (!res.ok) return null;
        return await res.json();
    } catch (_e) {
        return null;
    }
}

async function fetchStateNative() {
    try {
        return await browser.runtime.sendNativeMessage("application.id", { name: "state" });
    } catch (_e) {
        return null;
    }
}

async function fetchState() {
    return (await fetchStateDirect()) ?? (await fetchStateNative());
}

function rulesForState(state) {
    if (!state || !state.active || !Array.isArray(state.sites) || state.sites.length === 0) {
        return [];
    }
    return state.sites.map((site, i) => ({
        id: i + 1,
        priority: 1,
        action: {
            type: "redirect",
            // extensionPath resolves to the current extension ID at request
            // time, so persisted rules survive a reload.
            redirect: { extensionPath: "/blocked.html" }
        },
        condition: {
            // ||host^ matches any URL whose host is `host` or a subdomain.
            urlFilter: `||${site}^`,
            resourceTypes: ["main_frame", "sub_frame"]
        }
    }));
}

function rulesEqual(a, b) {
    if (a.length !== b.length) return false;
    const key = (r) => `${r.id}|${r.condition.urlFilter}|${r.action.redirect?.extensionPath || r.action.redirect?.url || ""}`;
    const aKeys = a.map(key).sort();
    const bKeys = b.map(key).sort();
    return aKeys.every((k, i) => k === bKeys[i]);
}

async function syncRules() {
    const state = await fetchState();
    // A total failure to read the state clears the rules. Leaving them in
    // place would keep sites blocked after the app quit, with no running
    // Cadence left to explain why or turn it off.
    const desired = rulesForState(state);
    const existing = await browser.declarativeNetRequest.getDynamicRules();

    if (rulesEqual(existing, desired)) return;

    await browser.declarativeNetRequest.updateDynamicRules({
        removeRuleIds: existing.map(r => r.id),
        addRules: desired
    });
}

function ensureAlarm() {
    browser.alarms.get("cadence-poll").then((a) => {
        if (!a) browser.alarms.create("cadence-poll", { periodInMinutes: POLL_PERIOD_MINUTES });
    });
}

browser.runtime.onInstalled.addListener(() => {
    ensureAlarm();
    syncRules();
});

browser.runtime.onStartup.addListener(() => {
    ensureAlarm();
    syncRules();
});

browser.alarms.onAlarm.addListener((alarm) => {
    if (alarm.name === "cadence-poll") syncRules();
});

// Run once when the worker spins up so a fresh load is responsive.
ensureAlarm();
syncRules();
