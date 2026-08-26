// Keeps Safari's declarativeNetRequest rules in step with the running session.
//
// Deliberately the least-privileged shape that still blocks. The rules are
// evaluated inside Safari, and a `block` action needs no host permissions, so
// this extension can never read a page, a URL or a tab — it only hands Safari
// a list of hostnames and lets Safari enforce it.
//
// Redirecting to a branded page, which is what the Chrome extension does,
// costs a permission this deliberately doesn't pay. declarativeNetRequest
// requires host access to the site being redirected — not to everything, and
// never exposing the URL to the extension either way — so there are two ways
// to buy it, and both were rejected. `<all_urls>` is the one Safari reports as
// "able to see all your browsing history". Naming the default blocklist in
// host_permissions scopes that prompt to five sites, but a manifest can't be
// rewritten at runtime, so anything the user adds later silently gets a
// different block screen than the sites shipped with the app. Neither is worth
// a nicer error page. Blocked sites get Safari's own cannot-open-page.
//
// The session state comes from the containing app over a native message.
// That needs no host permission either, and it sidesteps App Transport
// Security, which applies to an extension's own fetch but not to the app's.

// Safari clamps alarm periods to 30s, so ask for the floor rather than
// pretending a shorter one will be honoured.
const POLL_PERIOD_MINUTES = 0.5;

async function fetchState() {
    try {
        // Safari ignores the first argument and routes to the containing
        // app's extension handler; the name is required but arbitrary.
        return await browser.runtime.sendNativeMessage("application.id", { name: "state" });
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
        action: { type: "block" },
        condition: {
            // ||host^ matches any URL whose host is `host` or a subdomain.
            urlFilter: `||${site}^`,
            resourceTypes: ["main_frame", "sub_frame"]
        }
    }));
}

function rulesEqual(a, b) {
    if (a.length !== b.length) return false;
    const key = (r) => `${r.id}|${r.condition.urlFilter}|${r.action.type}`;
    const aKeys = a.map(key).sort();
    const bKeys = b.map(key).sort();
    return aKeys.every((k, i) => k === bKeys[i]);
}

async function syncRules() {
    const state = await fetchState();
    // Failing to read the state clears the rules. Holding the last set would
    // keep sites blocked after Cadence quit, with nothing left running to
    // explain why or turn it off.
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
