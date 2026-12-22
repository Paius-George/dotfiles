// Links and search engine of the browser's start page (~/.config/zen/start.html).
// Up to four columns; reload the page after a change.
const SEARCH = "https://www.google.com/search?q=";

const LINKS = {
  Code: [
    ["GitHub", "https://github.com"],
    ["ArchWiki", "https://wiki.archlinux.org"],
    ["AUR", "https://aur.archlinux.org"],
    ["Hyprland", "https://wiki.hypr.land"],
  ],
  Security: [
    ["PortSwigger", "https://portswigger.net/web-security"],
    ["HackTricks", "https://book.hacktricks.wiki"],
    ["Exploit-DB", "https://www.exploit-db.com"],
    ["NVD", "https://nvd.nist.gov"],
  ],
  Play: [
    ["YouTube", "https://www.youtube.com"],
    ["Lichess", "https://lichess.org"],
    ["Unixporn", "https://www.reddit.com/r/unixporn"],
    ["Wallhaven", "https://wallhaven.cc"],
  ],
  Tools: [
    ["Claude", "https://claude.ai"],
    ["Gmail", "https://mail.google.com"],
    ["Translate", "https://translate.google.com"],
    ["Maps", "https://www.google.com/maps"],
  ],
};
