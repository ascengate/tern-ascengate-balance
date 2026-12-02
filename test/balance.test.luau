--!strict
-- Run with the standalone Luau CLI: `luau test/balance.test.luau`.
local b = require("../balance")

local function eq(got: any, want: any, what: string)
	if got ~= want then
		error(string.format("%s: got %s, want %s", what, tostring(got), tostring(want)), 2)
	end
end

-- Echoes keys, so assertions can see which strings were asked for.
local function t(key: string): string
	return key
end

-- endpoint
eq(b.endpoint("https://x.io"), "https://x.io/v1/balance", "bare host")
eq(b.endpoint(" https://x.io/ "), "https://x.io/v1/balance", "trimmed")
eq(b.endpoint("https://x.io/v1"), "https://x.io/v1/balance", "/v1 not doubled")
eq(b.endpoint("https://x.io/v1/"), "https://x.io/v1/balance", "/v1/ not doubled")
eq(b.endpoint("https://x.io/api"), "https://x.io/api/v1/balance", "path prefix kept")
eq(b.endpoint("x.io"), nil, "no scheme")
eq(b.endpoint("ftp://x.io"), nil, "other scheme")
eq(b.endpoint(""), nil, "empty")

-- compare: exact on decimal strings, where doubles would not be
eq(b.compare("20.00", "19.9943"), 1, "above")
eq(b.compare("0.0057", "0.0058"), -1, "below")
eq(b.compare("1.50", "1.5"), 0, "trailing zeros")
eq(b.compare("-0.0031", "0"), -1, "negative below zero")
eq(b.compare("-0.00", "0"), 0, "negative zero is zero")
eq(b.compare("-1", "-2"), 1, "negatives order")
eq(b.compare("9", "10"), -1, "different widths")
eq(b.compare("12345678901234567.0001", "12345678901234567.0002"), -1, "beyond double precision")

-- parse
local p = b.parse({ balance_usd = "20.00", pending_usd = "0.0057", available_usd = "19.9943", extra = true })
assert(p ~= nil)
eq(p.available, "19.9943", "available")
eq(p.key_remaining, nil, "no key limit")
eq(b.parse({ available_usd = 5 }), nil, "number rejected")
eq(b.parse({ available_usd = "1e3" }), nil, "exponent rejected")
eq(b.parse({ available_usd = "1", key_remaining_usd = "x" }), nil, "bad key limit")
eq(b.parse("nope"), nil, "not a table")
local sparse = b.parse({ available_usd = "1", balance_usd = "?" })
assert(sparse ~= nil)
eq(sparse.balance, nil, "bad optional dropped")

-- money
eq(b.money("19.9943"), "$19.99", "cents")
eq(b.money("0.0057"), "$0.0057", "sub-cent")
eq(b.money("-0.0031"), "$0.00", "negative clamps")
eq(b.money("0"), "$0.00", "zero")

-- show
local ok = b.show({ available = "19.9943", balance = "20.00", pending = "0.0057" }, t)
eq(ok.text, "$19.99", "plain text")
eq(ok.tone, nil, "plain tone")
eq(ok.card[1].text, "$19.9943", "exact tooltip amount")
eq(#ok.card, 3, "available, balance, pending")

local limited = b.show({ available = "19.9943", key_remaining = "0.50" }, t)
eq(limited.text, "$0.50 · widget.key_limit", "key limit wins")
eq(limited.card[#limited.card].text, "note.key_limit", "key note")

local roomy = b.show({ available = "3", key_remaining = "50" }, t)
eq(roomy.text, "$3.00", "bigger key limit ignored")

local negative = b.show({ available = "-0.0031", balance = "1.00", pending = "1.0031" }, t)
eq(negative.text, "$0.00", "negative text")
eq(negative.tone, "error", "negative tone")
eq(negative.card[1].text, "-$0.0031", "negative exact")
eq(negative.card[#negative.card].text, "note.empty", "empty note")

local spent = b.show({ available = "5", key_remaining = "0.00" }, t)
eq(spent.tone, "error", "spent key limit")
eq(spent.card[2].tone, "error", "key row marked")

print("ok")
