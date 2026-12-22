// ~/.config/zen/user.js (linked into active Zen profile by ~/.local/bin/zen-theme-sync)
// Optimized for Arch Linux + Hyprland (Wayland) + Intel Alder Lake-U + 16 GB RAM + NVMe.

// ------------------------------------------------------------
// RAM & SSD longevity (keeps Zen snappy without thrashing RAM or NVMe)
// ------------------------------------------------------------
user_pref("dom.ipc.processCount", 4);
user_pref("dom.ipc.processCount.webIsolated", 1);  // one process per site (default 4)
user_pref("dom.ipc.processPrelaunch.enabled", false);
user_pref("browser.tabs.unloadOnLowMemory", true);
user_pref("browser.low_commit_space_threshold_percent", 10);
user_pref("accessibility.force_disabled", 1);

// Zen tab unloader: free tabs not visited for 15 min (they reload on click)
user_pref("zen.tab-unloader.enabled", true);
user_pref("zen.tab-unloader.timeout-minutes", 15);

// Back/forward cache: keep at most 2 whole pages in RAM (default: 8 on 16 GB)
user_pref("browser.sessionhistory.max_total_viewers", 2);

// Disk cache on (NVMe wear from it is negligible) and a small automatic RAM cache,
// instead of holding 256 MiB of cache in RAM
user_pref("browser.cache.disk.enable", true);
user_pref("browser.cache.disk.capacity", 524288);  // 512 MiB on disk
user_pref("browser.cache.memory.enable", true);
user_pref("browser.cache.memory.capacity", -1);    // automatic (~32 MiB)
user_pref("browser.sessionstore.interval", 60000); // save session every 60s instead of 15s

// ------------------------------------------------------------
// GPU / WebRender (let Zen/Firefox pick safe Wayland VAAPI defaults on Intel)
// ------------------------------------------------------------
user_pref("gfx.webrender.all", true);
user_pref("gfx.webrender.compositor.force-enabled", false);
user_pref("widget.dmabuf.force-enabled", false);
user_pref("media.ffmpeg.vaapi.enabled", true);
user_pref("media.hardware-video-decoding.force-enabled", false);
user_pref("media.rdd-ffmpeg.enabled", true);
user_pref("media.av1.enabled", true);

// ------------------------------------------------------------
// Look: gaps like Hyprland's, the link address in our own style (userChrome.css).
// zen-theme-sync adds the start page (~/.config/zen/start.html) as the home page.
// ------------------------------------------------------------
user_pref("zen.theme.content-element-separation", 6);
user_pref("zen.theme.styled-status-panel", true);
user_pref("browser.startup.page", 1);

// ------------------------------------------------------------
// Wayland / Hyprland native integration
// ------------------------------------------------------------
user_pref("widget.use-xdg-desktop-portal.file-picker", 1);
user_pref("widget.use-xdg-desktop-portal.mime-handler", 1);
user_pref("widget.gtk.rounded-bottom-corners.enabled", true);
user_pref("zen.widget.linux.transparency", true);
user_pref("browser.tabs.allow_transparent_browser", true);
user_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);
// Follow system color scheme (switches cleanly with SUPER+SHIFT+T dark/light toggle)
user_pref("layout.css.prefers-color-scheme.content-override", 2);

// Crisp physics-based smooth scrolling (Betterfox-style)
user_pref("general.smoothScroll", true);
user_pref("general.smoothScroll.msdPhysics.enabled", true);
user_pref("general.smoothScroll.msdPhysics.continuousMotionMaxDeltaMS", 12);
user_pref("general.smoothScroll.msdPhysics.motionBeginSpringConstant", 600);
user_pref("general.smoothScroll.msdPhysics.regularSpringConstant", 650);
user_pref("general.smoothScroll.msdPhysics.slowdownMinDeltaMS", 25);
user_pref("general.smoothScroll.msdPhysics.slowdownSpringConstant", 250);
user_pref("mousewheel.default.delta_multiplier_y", 260);

// ------------------------------------------------------------
// Network responsiveness (Betterfox Fastfox)
// ------------------------------------------------------------
user_pref("network.http.max-connections", 1800);
user_pref("network.http.max-persistent-connections-per-server", 10);
user_pref("network.dnsCacheEntries", 1000);
user_pref("network.dnsCacheExpiration", 3600);
user_pref("network.ssl_tokens_cache_capacity", 10240);
user_pref("content.notify.interval", 100000);

// ------------------------------------------------------------
// Privacy & de-bloat (zero site breakage)
// ------------------------------------------------------------
user_pref("datareporting.healthreport.uploadEnabled", false);
user_pref("datareporting.policy.dataSubmissionEnabled", false);
user_pref("toolkit.telemetry.enabled", false);
user_pref("toolkit.telemetry.unified", false);
user_pref("toolkit.telemetry.archive.enabled", false);
user_pref("app.shield.optoutstudies.enabled", false);
user_pref("app.normandy.enabled", false);
user_pref("extensions.pocket.enabled", false);
user_pref("browser.newtabpage.activity-stream.feeds.telemetry", false);
user_pref("browser.newtabpage.activity-stream.telemetry", false);
user_pref("browser.newtabpage.activity-stream.showSponsored", false);
user_pref("browser.newtabpage.activity-stream.showSponsoredTopSites", false);
user_pref("browser.newtabpage.activity-stream.feeds.section.topstories", false);
user_pref("browser.discovery.enabled", false);
user_pref("browser.urlbar.suggest.quicksuggest.sponsored", false);
