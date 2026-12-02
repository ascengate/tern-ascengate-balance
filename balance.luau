--!strict
-- Pure helpers for `GET /v1/balance`: no `tern` access, so they run anywhere.
-- Amounts are decimal strings and are compared as strings; `tonumber` is for
-- display only.

local M = {}

export type Balance = {
	available: string,
	balance: string?,
	pending: string?,
	key_remaining: string?,
}

export type Shown = {
	text: string,
	tone: string?,
	title: string,
	card: { WidgetCardRow },
}

-- The balance URL for a client's base URL; `/v1` is not doubled. Nil unless
-- the base is an http(s) URL.
function M.endpoint(base: string): string?
	local root = string.gsub(base, "^%s+", "")
	root = string.gsub(root, "%s+$", "")
	root = string.gsub(root, "/+$", "")
	root = string.gsub(root, "/v1$", "")
	if not string.match(root, "^https?://[^/%s]+") then
		return nil
	end
	return root .. "/v1/balance"
end

type Decimal = { neg: boolean, whole: string, frac: string }

-- A plain decimal string ("20.00", "-0.0031") taken apart; nil for anything else.
local function split(s: string): Decimal?
	local sign, whole, frac = string.match(s, "^(-?)(%d+)%.(%d+)$")
	if whole == nil then
		sign, whole = string.match(s, "^(-?)(%d+)$")
		frac = ""
	end
	if whole == nil then
		return nil
	end
	return { neg = sign == "-", whole = whole, frac = frac :: string }
end

-- Whether `s` is a plain decimal string.
function M.is_decimal(s: any): boolean
	return type(s) == "string" and split(s) ~= nil
end

-- -1, 0 or 1 as `a` is below, equal to or above `b`; both must be decimals.
function M.compare(a: string, b: string): number
	local x, y = split(a) :: Decimal, split(b) :: Decimal
	local places = math.max(#x.frac, #y.frac)
	local xs = x.whole .. x.frac .. string.rep("0", places - #x.frac)
	local ys = y.whole .. y.frac .. string.rep("0", places - #y.frac)
	local len = math.max(#xs, #ys)
	xs = string.rep("0", len - #xs) .. xs
	ys = string.rep("0", len - #ys) .. ys
	-- "-0.00" is zero, not negative.
	local xneg = x.neg and string.find(xs, "[1-9]") ~= nil
	local yneg = y.neg and string.find(ys, "[1-9]") ~= nil
	if xneg ~= yneg then
		return if xneg then -1 else 1
	end
	if xs == ys then
		return 0
	end
	-- Equal-length digit strings order like their numbers.
	local below = xs < ys
	if xneg then
		below = not below
	end
	return if below then -1 else 1
end

-- The usable part of a decoded 200 body: `available_usd` is required, the
-- others are kept only when well formed. Nil when the body can't be shown.
function M.parse(value: any): Balance?
	if type(value) ~= "table" then
		return nil
	end
	local t = value :: { [string]: any }
	if not M.is_decimal(t.available_usd) then
		return nil
	end
	local key = t.key_remaining_usd
	if key ~= nil and not M.is_decimal(key) then
		return nil
	end
	return {
		available = t.available_usd,
		balance = if M.is_decimal(t.balance_usd) then t.balance_usd else nil,
		pending = if M.is_decimal(t.pending_usd) then t.pending_usd else nil,
		key_remaining = key,
	}
end

-- Display amount: cents normally, four decimals under one cent, never negative.
function M.money(s: string): string
	local n = tonumber(s)
	if n == nil or n <= 0 then
		return "$0.00"
	end
	return string.format(if n < 0.01 then "$%.4f" else "$%.2f", n)
end

-- The server's decimal string with a dollar sign after any minus.
local function exact(s: string): string
	if string.sub(s, 1, 1) == "-" then
		return "-$" .. string.sub(s, 2)
	end
	return "$" .. s
end

-- What the widget shows: `available`, or the key's remaining limit when that
-- is smaller (the key hits zero first). `t` translates the `row.*`, `note.*`,
-- `widget.title` and `widget.key_limit` keys.
function M.show(b: Balance, t: (string) -> string): Shown
	local key = b.key_remaining
	local limited = key ~= nil and M.compare(key, b.available) < 0
	local effective = if limited then key :: string else b.available
	local empty = M.compare(effective, "0") <= 0

	local text = M.money(effective)
	if limited then
		text ..= " · " .. t("widget.key_limit")
	end

	local card: { WidgetCardRow } = {
		{ label = t("row.available"), text = exact(b.available), tone = if empty and not limited then "error" else nil },
	}
	if key ~= nil then
		table.insert(card, { label = t("row.key_remaining"), text = exact(key), tone = if empty and limited then "error" else nil })
	end
	if b.balance ~= nil then
		table.insert(card, { label = t("row.balance"), text = exact(b.balance) })
	end
	if b.pending ~= nil then
		table.insert(card, { label = t("row.pending"), text = exact(b.pending), tone = "muted" })
	end
	if empty then
		table.insert(card, { text = t("note.empty"), tone = "error" })
	elseif limited then
		table.insert(card, { text = t("note.key_limit"), tone = "muted" })
	end

	return {
		text = text,
		tone = if empty then "error" else nil,
		title = t("widget.title") .. " " .. text,
		card = card,
	}
end

return M
