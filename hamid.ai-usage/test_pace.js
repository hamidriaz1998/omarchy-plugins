// Run with: bun test_pace.js
const assert = require("assert")
const source = require("fs").readFileSync(__dirname + "/pace.js", "utf8").replace(".pragma library", "")
const pace = new Function(source + "; return { elapsed, runsOut, perDay, verdict }")()

const now = 1000000
const week = (percent, gone) => ({ kind: "weekly", percent, resets: now + 604800 * (1 - gone) })

assert.strictEqual(pace.runsOut(week(11, 0.3), now), 0, "under pace lasts")
const fast = pace.runsOut(week(27, 0.08), now)
assert(fast > now && fast < week(27, 0.08).resets, "over pace runs out before the reset")
assert.strictEqual(pace.runsOut(week(5, 0.01), now), 0, "too early to judge")
assert.strictEqual(pace.perDay(week(30, 0), now), 10)
assert.strictEqual(pace.perDay(week(30, 0.99), now), 70, "last day offers what is left")
assert.strictEqual(pace.perDay({ kind: "session", percent: 1, resets: now + 60 }, now), -1)
assert.strictEqual(pace.elapsed({ kind: "weekly", percent: 1, resets: now - 1 }, now), -1)
assert.strictEqual(pace.verdict([week(11, 0.3)], now).state, "ok")
assert.strictEqual(pace.verdict([week(100, 0.5)], now).state, "full")
assert.strictEqual(pace.verdict([week(27, 0.08)], now).state, "out")
assert.strictEqual(pace.verdict([week(1, 0.01)], now).state, "")
console.log("pace tests passed")
