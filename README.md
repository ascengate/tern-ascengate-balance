# tern-ascengate-balance

Ascengate balance widget for [Tern](https://stencil.so/tern). Same idea as `dsh-ascengate-balance`: it shows `available_usd` from `GET {BASE_URL}/v1/balance`, or the key's remaining limit when that is smaller (the widget then adds "key limit").

- The hover card lists available, key limit left, account balance and pending charges, with exact amounts.
- Red when nothing is left (requests are blocked). "Balance unavailable" on 401/403, network errors, timeouts and bad bodies; the last good amount stays, greyed, through transient failures. Upstream error text is never shown, only a translated reason.
- Refreshes every 30 s, and 1.5 s after an agent finishes (at most once per 5 s). Click the widget to refresh now.
- English and Russian, following Tern's locale.

## Install

```sh
tern plugin install github.com/ascengate/tern-ascengate-balance
# or a local checkout:
tern plugin link /path/to/tern-ascengate-balance
```

Plugins must be on (`"plugins": true` in Tern's `settings.json`; with `false` the plugin shows as disabled).

## Show the widget

**Installing the plugin does not put anything on screen.** A plugin only offers a widget; you place it yourself, otherwise the balance is not visible anywhere.

1. Open the palette and run **Edit widgets…**.
2. Add **Ascengate balance** (in a Russian UI: **Баланс Ascengate**) to the bar.
3. If the bar is not visible at the bottom of the window, show it with ⌘J (Ctrl+Alt+Shift+J off macOS).

Until a key is saved the widget reads "Set up" (**Настроить**); click it or follow [Key and URL](#key-and-url). Hover the widget for the details card, click it to refresh now.

## Key and URL

| | Saved with | Fallback | Default |
|---|---|---|---|
| API key | palette › **Set Ascengate API key** (system keychain) | `ASCENGATE_API_KEY` in Tern's environment | none: the widget says "Set up" |
| Base URL | palette › **Set Ascengate base URL** (`kv.json`) | `ASCENGATE_BASE_URL` | `https://ascengate.me/v1` |

A trailing `/v1` is fine, it is never doubled. Tern started from the Dock does not see your shell's variables, so saving the key from the palette is the reliable route. The key is sent only to the base URL, never logged. The plugin deliberately does not read `ANTHROPIC_*` variables: those may point at another gateway. **Forget saved Ascengate settings** clears both.

## Develop

```sh
luau test/balance.test.luau            # pure helpers: URL, exact decimals, key-limit choice
tern plugin types .                    # writes tern.d.luau for luau-lsp
```

`balance.luau` is pure (no `tern`), `window.luau` is the plugin: window half only, no host half. Amounts are compared as decimal strings, never floats; `tonumber` is for display only.

Not checked against the real Ascengate gateway: only a local mock (200 with and without a key limit, negative balance, 401, 403, wrong-key request).
