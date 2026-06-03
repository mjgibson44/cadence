// Polls the Cadence app's local control endpoint and updates declarativeNetRequest
// rules so blocked sites redirect to blocked.html while a session is active.

const ENDPOINT = "http://127.0.0.1:53117/state";
const POLL_PERIOD_MINUTES = 0.1; // ~6 seconds — fine for unpacked extensions

async function fetchState() {
    try {
        const res = await fetch(ENDPOINT, { cache: "no-store" });
        if (!res.ok) return null;
        return await res.json();
    } catch (_e) {
        return null;
    }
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
            // extensionPath resolves to the current extension ID at request time,
            // so persisted dynamic rules survive extension reloads / ID changes.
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
    const desired = rulesForState(state);
    const existing = await chrome.declarativeNetRequest.getDynamicRules();

    if (rulesEqual(existing, desired)) return;

    await chrome.declarativeNetRequest.updateDynamicRules({
        removeRuleIds: existing.map(r => r.id),
        addRules: desired
    });
}

function ensureAlarm() {
    chrome.alarms.get("cadence-poll", (a) => {
        if (!a) {
            chrome.alarms.create("cadence-poll", { periodInMinutes: POLL_PERIOD_MINUTES });
        }
    });
}

chrome.runtime.onInstalled.addListener(() => {
    ensureAlarm();
    syncRules();
});

chrome.runtime.onStartup.addListener(() => {
    ensureAlarm();
    syncRules();
});

chrome.alarms.onAlarm.addListener((alarm) => {
    if (alarm.name === "cadence-poll") syncRules();
});

// Run once when the service worker spins up so first-load behavior is responsive.
ensureAlarm();
syncRules();
