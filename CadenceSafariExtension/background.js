// Keeps Safari's declarativeNetRequest rules in step with the running session.
//
// The rules are evaluated inside Safari; this extension only hands over a list
// of hostnames. It ships with no granted host permissions, so out of the box
// it can read nothing — no page, no URL, no tab.
//
// Two ways to stop a site, and the difference is entirely about permission:
//
//   block     needs no host access. The default. Safari shows its own
//             cannot-open-page.
//   redirect  needs host access to the site being redirected, even though the
//             URL is never handed to us. Gets Cadence's own block screen.
//
// So the branded page is opt-in per site. `<all_urls>` sits in
// optional_host_permissions, which grants nothing at install and raises no
// prompt; the user allows Cadence Blocker on a site in Safari Settings >
// Websites if they want the nicer page there. Anything not granted is blocked,
// which is the same enforcement either way — only the screen differs. Asking
// for browsing-history access up front to prettify an error page would be a
// bad trade; letting someone opt into it site by site is not.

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

/// Whether the user has allowed us on this site, which is what decides
/// between the branded page and Safari's own.
async function canRedirect(site) {
    try {
        return await browser.permissions.contains({
            origins: [`*://${site}/*`, `*://*.${site}/*`]
        });
    } catch (_e) {
        return false;
    }
}

async function rulesForState(state) {
    if (!state || !state.active || !Array.isArray(state.sites) || state.sites.length === 0) {
        return [];
    }
    const rules = [];
    for (let i = 0; i < state.sites.length; i++) {
        const site = state.sites[i];
        rules.push({
            id: i + 1,
            priority: 1,
            action: (await canRedirect(site))
                // extensionPath resolves to the current extension ID at
                // request time, so a rule outlives an ID change.
                ? { type: "redirect", redirect: { extensionPath: "/blocked.html" } }
                : { type: "block" },
            condition: {
                // ||host^ matches any URL whose host is `host` or a subdomain.
                urlFilter: `||${site}^`,
                resourceTypes: ["main_frame", "sub_frame"]
            }
        });
    }
    return rules;
}

function rulesEqual(a, b) {
    if (a.length !== b.length) return false;
    // Includes the action, so granting a site mid-session swaps that rule from
    // block to redirect on the next poll instead of looking unchanged.
    const key = (r) => `${r.id}|${r.condition.urlFilter}|${r.action.type}|${r.action.redirect?.extensionPath || ""}`;
    const aKeys = a.map(key).sort();
    const bKeys = b.map(key).sort();
    return aKeys.every((k, i) => k === bKeys[i]);
}

async function syncRules() {
    const state = await fetchState();
    // Failing to read the state clears the rules. Holding the last set would
    // keep sites blocked after Cadence quit, with nothing left running to
    // explain why or turn it off.
    const desired = await rulesForState(state);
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

// A site granted or revoked in Safari's settings changes which screen it gets,
// so re-sync rather than waiting out the poll.
if (browser.permissions.onAdded) {
    browser.permissions.onAdded.addListener(syncRules);
}
if (browser.permissions.onRemoved) {
    browser.permissions.onRemoved.addListener(syncRules);
}

// Run once when the worker spins up so a fresh load is responsive.
ensureAlarm();
syncRules();
