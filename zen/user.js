// ── перевод, пароли, автозаполнение ──
user_pref("browser.translations.enable", false);
user_pref("signon.rememberSignons", false);
user_pref("extensions.formautofill.addresses.enabled", false);
user_pref("extensions.formautofill.creditCards.enabled", false);

// ── безопасность ──
user_pref("browser.contentblocking.category", "strict");
user_pref("dom.security.https_only_mode", true);
user_pref("network.trr.mode", 2);   // DoH с откатом на обычный DNS; 3 = только DoH
user_pref("network.trr.uri", "https://mozilla.cloudflare-dns.com/dns-query");
user_pref("permissions.default.desktop-notification", 2);

// ── телеметрия и реклама ──
user_pref("datareporting.healthreport.uploadEnabled", false);
user_pref("datareporting.policy.dataSubmissionEnabled", false);
user_pref("toolkit.telemetry.enabled", false);
user_pref("app.shield.optoutstudies.enabled", false);
user_pref("nimbus.rollouts.enabled", false);
user_pref("browser.discovery.enabled", false);
user_pref("browser.tabs.crashReporting.sendReport", false);
user_pref("browser.newtabpage.activity-stream.showSponsored", false);
user_pref("browser.newtabpage.activity-stream.showSponsoredTopSites", false);
user_pref("browser.urlbar.suggest.quicksuggest.sponsored", false);
user_pref("browser.urlbar.suggest.quicksuggest.nonsponsored", false);

// ── из старого профиля ──
user_pref("network.dns.disablePrefetch", true);
user_pref("network.prefetch-next", false);
user_pref("network.http.speculative-parallel-limit", 0);
user_pref("middlemouse.paste", false);
user_pref("widget.gtk.global-menu.enabled", true);   // для noctalia-appmenu
user_pref("zen.view.compact.enable-at-startup", true);
user_pref("privacy.clearOnShutdown_v2.formdata", true);
user_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);  // для chrome/*.css
user_pref("devtools.chrome.enabled", true);

// ── tlsfrag-rs: PAC отправляет через локальный прокси только нужные домены.
// Раскомментировать после: systemctl --user enable --now tlsfrag
// user_pref("network.proxy.type", 2);
// user_pref("network.proxy.autoconfig_url", "http://127.0.0.1:8881/proxy.pac");
user_pref("browser.ctrlTab.maxPreviews", 12);   // по умолчанию 7
