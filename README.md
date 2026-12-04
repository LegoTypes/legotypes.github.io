# legotypes.github.io

The LegoTypes project pages, served by GitHub Pages at <https://legotypes.github.io/>
from the root of `main`. Plain static HTML with one shared stylesheet: no build step,
no Jekyll (`.nojekyll`), no external scripts or fonts.

## Pages

| Path | Page |
|---|---|
| `/` | Landing: the plugins as a card grid, and a pointer to the install guide |
| `/install/` | Adding the signed LegoTypes package repository to OPNsense: the command that does it, the signing-key fingerprint and how to check it, the steps by hand, updates and removal |
| `/install/install.sh` | The script that command downloads, checks against the sha256 the page pins, and runs |
| `/wg-upstream-tunnels/` | `os-wg-client-tunnels`, the guide: why, how it works, creating, adopting and editing a tunnel, the two block rules |
| `/wg-upstream-tunnels/reference/` | The same plugin in detail: settings, findings, rules, outbound NAT, health mirror, command line |
| `/wg-upstream-tunnels/after-setup/` | What is left to core's pages after Create: gateway groups, policy rules, Failover States, failing closed, DNS choices |
| `/wan-failover/` | `os-wan-failover`, the guide: why, how it works, setting it up, watching it in dry run, moving connections, checking that it works |
| `/wan-failover/reference/` | The same plugin in detail: settings, when a WAN goes out and comes back, the page's notes, command line |
| `/unbound-upstream/` | `os-unbound-upstream`, the guide: why, how it works, setting it up, looking at the firewall rules before they block, failing closed, checking that it works |
| `/unbound-upstream/reference/` | The same plugin in detail: settings, the firewall rules and how to write them by hand, refusals, status, command line |
| `/mac-alias-cache/` | `os-mac-alias-cache`, the guide: why, how it works, what a flush would do, adding missing IPv6 addresses |
| `/mac-alias-cache/reference/` | The same plugin in detail: what the page shows, the flush, addresses from the neighbor table, command line |
| `/assets/site.css` | The stylesheet: light and dark via `prefers-color-scheme`; a page with a contents sidebar uses `<div class="page with-toc">` |

Each plugin's `PLUGIN_WWW` points at its page, so the paths above are part of the
packages; renaming one needs a plugin release. `os-wan-failover` still points at the
site root; its next release points at its page. The page of `os-unbound-upstream`
also links to `/unbound-upstream/#working`.

The package repository itself is not here: it is published by
[`LegoTypes/opnsense-repo`](https://github.com/LegoTypes/opnsense-repo) under
<https://legotypes.github.io/opnsense-repo/>.

## Editing

Edit the HTML, open it in a browser to check (it renders the same from disk), then
push to `main`; Pages deploys within a minute or two.

Keep examples on the pages to documentation address ranges (192.0.2.0/24,
198.51.100.0/24, 203.0.113.0/24, 2001:db8::/32) and synthetic names.

## The install script

The install page's command pins the sha256 of `install/install.sh`, so change the
script and the page in one commit, and run the tests before pushing:

```sh
sh tests/run.sh
```

The same command is in the [LegoTypes/plugins](https://github.com/LegoTypes/plugins)
README. Push its new sha256 there right after the page's. Until the copies agree, and
for up to 10 minutes after a push while Pages still serves the old files, a pasted
command can stop at the checksum: it then runs nothing. `sh tests/run.sh --live`
checks the served script, the served key and that README.

If the repository's signing key changes, change `FINGERPRINT` in the script, the
fingerprint on the page (in the callout and by hand) and the script's sha256, all in
the same change that publishes the new key.
