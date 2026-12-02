--!strict
-- ascengate-balance, window half: the "Ascengate balance" widget (place it from
-- palette › Edit widgets…) showing what `GET {BASE_URL}/v1/balance` reports for
-- the API key: `available_usd`, or the key's remaining limit when that is
-- lower.
--
-- Key: the one saved by "Set Ascengate API key" (system keychain), else the
-- `ASCENGATE_API_KEY` environment variable. Base URL: the one saved by "Set
-- Ascengate base URL", else `ASCENGATE_BASE_URL`, else the default below.
-- The key is sent only to that URL, never logged and never shown; upstream
-- error text is not shown either, only a translated reason.

local balance = require("./balance")

local t = tern.i18n.t

local DEFAULT_BASE_URL = "https://ascengate.me/v1"
-- Poll period; the gateway asks for no more than one call per 30 s.
local POLL_MS = 30000
-- Pause after a model reply so the charge has landed before we ask.
local SETTLE_MS = 1500
-- Smallest gap between a model reply's refresh and the previous request.
local MIN_GAP_MS = 5000
local TIMEOUT_MS = 8000
local SETUP = "plugin.ascengate-balance.key"
local REFRESH = "plugin.ascengate-balance.refresh"

-- Latest successful answer, kept through transient failures.
local data: balance.Balance? = nil
-- Reason key (`error.<reason>`) of the last failed poll, nil after a good one.
local problem: string? = nil
-- A failure retrying can't fix (bad key, blocked account): the old balance is no longer trusted.
local fatal = false
local saved_key: string? = nil
-- The keychain read finished; polling waits for it.
local loaded = false
local inflight = false
-- Bumped whenever the key or URL changes, so answers to older requests are dropped.
local generation = 0
local last_poll = -POLL_MS
local tick: TimerHandle? = nil
local settle: TimerHandle? = nil

local function trim(s: string): string
	local out = string.gsub(s, "^%s+", "")
	out = string.gsub(out, "%s+$", "")
	return out
end

local function env_nonempty(name: string): string?
	local v = tern.getenv(name)
	if v ~= nil and trim(v) ~= "" then
		return trim(v)
	end
	return nil
end

local function base_url(): string
	local saved = tern.kv.get("base_url")
	if type(saved) == "string" and saved ~= "" then
		return saved
	end
	return env_nonempty("ASCENGATE_BASE_URL") or DEFAULT_BASE_URL
end

local function api_key(): string?
	return saved_key or env_nonempty("ASCENGATE_API_KEY")
end

local function fail(reason: string, is_fatal: boolean)
	problem = reason
	fatal = is_fatal
	if is_fatal then
		data = nil
	end
end

local function on_response(res: FetchResult)
	inflight = false
	if res.error ~= nil then
		fail(if res.timed_out then "timeout" else "network", false)
	elseif res.status == 200 then
		local ok, body = pcall(tern.json.decode, res.body)
		local parsed = if ok then balance.parse(body) else nil
		if parsed == nil then
			fail("bad_response", false)
		else
			data, problem, fatal = parsed, nil, false
		end
	elseif res.status == 401 then
		fail("unauthorized", true)
	elseif res.status == 403 then
		fail("forbidden", true)
	else
		fail("http", false)
	end
	if problem ~= nil then
		tern.log.warn("ascengate-balance: " .. problem)
	end
	tern.chrome.refresh()
end

local function poll()
	if inflight or not loaded then
		return
	end
	local key = api_key()
	local url = balance.endpoint(base_url())
	if url == nil or key == nil then
		tern.chrome.refresh()
		return
	end
	inflight = true
	last_poll = tern.now()
	local mine = generation
	tern.fetch(url, {
		headers = { ["x-api-key"] = key, ["accept"] = "application/json" },
		timeout_ms = TIMEOUT_MS,
	}, function(res: FetchResult)
		-- The key or URL changed while this request was out: its answer is for the old one.
		if mine == generation then
			on_response(res)
		end
	end)
end

local function schedule()
	tick = tern.timer(POLL_MS, function()
		poll()
		schedule()
	end)
end

local function boot()
	if tick ~= nil then
		return
	end
	schedule()
	tern.secrets.get("api-key"):next(function(value: string?, _err: string?)
		saved_key = if value ~= nil and value ~= "" then value else nil
		loaded = true
		poll()
		tern.chrome.refresh()
	end)
end

-- Something changed what we ask: show a blank slate and ask again.
local function restart()
	generation += 1
	inflight = false
	data, problem, fatal = nil, nil, false
	tern.chrome.refresh()
	poll()
end

tern.chrome.widget("balance", {
	name = t("widget.title"),
	description = t("widget.description"),
	icon = "gauge",
	styles = { "text" },
	render = function(_pane: StatusPaneInfo?): WidgetView?
		if not loaded then
			return nil
		end
		if api_key() == nil or balance.endpoint(base_url()) == nil then
			return { text = t("widget.set_up"), tone = "muted", title = t("widget.set_up_hint"), command = SETUP }
		end
		if data ~= nil then
			local shown = balance.show(data, t)
			if problem == nil then
				return { text = shown.text, tone = shown.tone, title = shown.title, card = shown.card, command = REFRESH }
			end
			table.insert(shown.card, { text = t("error." .. problem), tone = "warn" })
			return { text = shown.text, tone = "muted", title = shown.title, card = shown.card, command = REFRESH }
		end
		if problem == nil then
			return { text = t("widget.loading"), tone = "muted", title = t("widget.title"), command = REFRESH }
		end
		return {
			text = t("widget.unavailable"),
			tone = "error",
			title = t("widget.title") .. ": " .. t("error." .. problem),
			card = { { text = t("error." .. problem), tone = "error" } },
			-- A rejected key is fixed by entering another; anything else by trying again.
			command = if fatal then SETUP else REFRESH,
		}
	end,
})

tern.command({
	id = "key",
	title = t("cmd.key"),
	icon = "key",
	run = function(cx: WindowCx)
		cx:prompt({ placeholder = t("prompt.key"), icon = "key" }):next(function(text: string?, _err: string?, _cx: WindowCx?)
			local key = if text ~= nil then trim(text) else ""
			if key == "" then
				return
			end
			tern.secrets.set("api-key", key):next(function(_r: nil, err: string?, cx2: WindowCx?)
				if err ~= nil then
					(cx2 :: WindowCx):toast("error", t("toast.key_not_saved"), err)
					return
				end
				saved_key = key
				restart()
			end)
		end)
	end,
})

tern.command({
	id = "base-url",
	title = t("cmd.base_url"),
	icon = "globe",
	run = function(cx: WindowCx)
		cx:prompt({ value = base_url(), placeholder = t("prompt.base_url"), icon = "globe" })
			:next(function(text: string?, _err: string?, cx2: WindowCx?)
				if text == nil then
					return
				end
				local url = trim(text)
				if url == "" then
					tern.kv.set("base_url", nil)
				elseif balance.endpoint(url) == nil then
					(cx2 :: WindowCx):toast("error", t("toast.bad_url"), url)
					return
				else
					tern.kv.set("base_url", url)
				end
				restart()
			end)
	end,
})

tern.command({
	id = "refresh",
	title = t("cmd.refresh"),
	icon = "repeat",
	run = function(_cx: WindowCx)
		poll()
	end,
})

tern.command({
	id = "forget",
	title = t("cmd.forget"),
	icon = "trash",
	run = function(_cx: WindowCx)
		tern.kv.set("base_url", nil)
		saved_key = nil
		restart()
		tern.secrets.set("api-key", nil):next(function(_r: nil, err: string?, cx2: WindowCx?)
			if err ~= nil then
				(cx2 :: WindowCx):toast("error", t("toast.key_not_cleared"), err)
			end
		end)
	end,
})

-- A model reply ended: refresh once after it settles, at most every 5 s.
tern.on("agent_finished", function(_ev: AgentFinishedEvent, _cx: WindowCx)
	if settle ~= nil then
		return
	end
	local wait = math.max(SETTLE_MS, last_poll + MIN_GAP_MS - tern.now())
	settle = tern.timer(wait, function()
		settle = nil
		poll()
	end)
end)

tern.on("locale", function(_ev: LocaleEvent)
	tern.chrome.refresh()
end)

-- A reload need not emit window_start, so boot at load as well; boot is idempotent.
tern.on("window_start", function(_cx: WindowCx)
	boot()
end)

tern.on("unload", function(_cx: WindowCx)
	for _, handle in { tick, settle } do
		if handle ~= nil then
			handle:cancel()
		end
	end
	tick, settle = nil, nil
end)

boot()
