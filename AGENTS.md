# AGENTS.md

Tern plugin: shows the Ascengate balance (`GET {BASE_URL}/v1/balance`) as a widget in Tern's widget bar. Luau, no build step. Window half only (no `host.luau`, no blocks). Sibling of `~/Projects/dsh-ascengate-balance` (DeepSeek Harness); keep the two behaviorally aligned.

## Layout

| Path | Role |
|---|---|
| `plugin.toml` | Manifest (schema 1): id `ascengate-balance`, `window = "window.luau"`, `default_locale = "en"`. |
| `window.luau` | The plugin. Widget `ascengate-balance/balance`, commands `key`, `base-url`, `refresh`, `forget`, polling, credential lookup. |
| `balance.luau` | Pure helpers, no `tern` access: `endpoint`, `is_decimal`, `compare` (exact decimal strings), `parse`, `money`, `show`. The only file with unit tests. |
| `locales/{en,ru}.toml` | All UI strings (`tern.i18n.t`) plus `[manifest]` name/description. |
| `test/balance.test.luau` | Standalone Luau tests. |
| `test/mock_gateway.py` | Mock `/v1/balance` gateway for live checks (see below). |

## Commands

```sh
luau test/balance.test.luau                    # brew install luau; prints "ok"
tern plugin link .                             # once; the docs say a linked package reloads on file save (not observed: reload explicitly after edits)
tern plugin reload                             # exit 1 on failure; lists status
tern ctl "plugins run reload_plugins"          # reload this window's half too
tern plugin types .                            # writes tern.d.luau (gitignore it) for luau-lsp
```

`tern plugin list` only reports the daemon's view: a window entry that fails to load still says `готов`. Check `~/Library/Logs/Tern/tern.log` for `plugin window entry failed to load` / `plugin handler failed`, and Preferences › Plugins.

## Invariants

- **The key is sent only to the resolved base URL.** Key: keychain secret `api-key`, else `ASCENGATE_API_KEY`. Base URL: kv `base_url`, else `ASCENGATE_BASE_URL`, else `https://ascengate.me/v1`. Do not add `ANTHROPIC_*` fallbacks: they may point at another gateway and the key would leak there.
- **Never log or display the key, and never display upstream text.** Errors map to reason keys (`unauthorized`, `forbidden`, `timeout`, `network`, `http`, `bad_response`) and the `error.<reason>` strings. `tern.log.warn` gets the reason only.
- **Amounts are decimal strings.** Compare with `balance.compare`, never `tonumber`. `tonumber` is for display (`money`) only. Values may be negative; the pill clamps to `$0.00`, the card shows the exact string.
- **Show `available_usd`, or `key_remaining_usd` when it is smaller.** `nil` key limit means none. Only `available_usd` is required in a 200 body; `balance_usd` and `pending_usd` are card rows when well formed.
- **Failures never break the UI.** 401/403 drop the old balance (`fatal`); network, timeout, HTTP, bad body keep it, greyed, with the reason on the card.
- **`generation` guards stale answers.** Anything that changes the key or URL goes through `restart()`, which bumps it; `poll()` drops responses from older generations. Do not set `saved_key`/kv without calling `restart()`.
- **Polling:** every 30 s; after `agent_finished` once after 1.5 s and at least 5 s after the previous request; the `refresh` command ignores the gap. The widget's `render` is a pure formatter (4 ms): it reads module state only and never fetches. State changes call `tern.chrome.refresh()`.
- **No handler may retain a `cx`.** Callbacks get a fresh one (`cx2 :: WindowCx`); window calls have a 50 ms budget, so keep file and network work to `tern.fetch` callbacks.
- Icons must exist in Tern's set (`gauge`, `key`, `globe`, `repeat`, `trash` are used); an unknown icon raises at load.
- Every string key used in `window.luau`/`balance.luau` must exist in both locale files. Card labels truncate near 20 characters and unlabeled rows near 45; keep translations short.

## Verifying against a live Tern

Do not drive the user's window for anything but a reload. For UI checks use an isolated instance and a mock gateway:

```sh
python3 test/mock_gateway.py 8799 &             # valid key: testkey
mkdir -p /tmp/terncfg/plugins && echo '{"plugins": true}' > /tmp/terncfg/settings.json
cp ~/Library/Application\ Support/Tern/plugins/ascengate-balance.path /tmp/terncfg/plugins/
ASCENGATE_API_KEY=testkey ASCENGATE_BASE_URL=http://127.0.0.1:8799 \
  TERN_CONFIG_DIR=/tmp/terncfg TERN_DAEMON_SOCKET=/tmp/terncfg/d.sock \
  tern --control /tmp/terncfg/ctl.sock &
C="tern ctl --control /tmp/terncfg/ctl.sock"
$C widgets set ascengate-balance/balance
$C tree "#widgetbar .wg"                     # rendered text and title
$C widgets card ascengate-balance/balance    # pin the hover card
$C shot NAME                                 # PNG under ./target/shots/tern/live/
$C "plugins run plugin.ascengate-balance.refresh"
```

`test/mock_gateway.py` is that mock: modes `ok`, `limit` (key limit below balance), `neg`, `zero` (`0.00`), `401`, `403`, switched by writing the name into `/tmp/ascg-mock/mode`; kill it for "gateway down". Afterwards run `$C quit`, then **kill the `tern daemon --socket /tmp/terncfg/d.sock` process** (it survives `quit`; never kill the user's own Tern) and delete the temp dirs.

## Gotchas

- `luau-analyze` has no `--definitions`, so `window.luau` cannot be type-checked from the CLI; `balance.luau` reports only unknown `WidgetCardRow` (a global from `tern.d.luau`). Use luau-lsp with `tern plugin types .`, or load it in Tern.
- The user's `settings.json` had `"plugins": false`; with it the plugin shows `отключён`. Changing it is the user's call.
- Tern started from the Dock does not see shell variables, which is why the key can be saved from the palette.
- Verified only against a local mock gateway, not the real Ascengate one. Not exercised: the `agent_finished` refresh path and the unconfigured "Set up" state.
