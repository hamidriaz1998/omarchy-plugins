.pragma library

// How long each kind of limit window lasts, in seconds.
function length(w) { return w.kind === "session" ? 18000 : 604800 }

function passed(w, now) { return w.resets > 0 && w.resets <= now }

// Share of the window that has gone by, 0 to 1, or -1 when it isn't known.
function elapsed(w, now) {
  if (!w.resets || passed(w, now)) return -1
  return Math.min(Math.max(1 - (w.resets - now) / length(w), 0), 1)
}

// Early in a window one busy hour looks alarming, so wait for some time or
// some real usage before projecting anything.
function judged(w, now) {
  var gone = elapsed(w, now)
  return gone >= 0.02 && (gone >= 0.1 || w.percent >= 20)
}

// When this window empties if usage carries on as it has, or 0 if it lasts.
function runsOut(w, now) {
  if (passed(w, now)) return 0
  if (w.percent >= 100) return now
  if (w.percent <= 0 || !judged(w, now)) return 0
  var spent = elapsed(w, now) * length(w)
  var at = now + spent * (100 - w.percent) / w.percent
  return at < w.resets ? at : 0
}

// Percent of a weekly limit that can be spent per day and still last.
function perDay(w, now) {
  if (w.kind === "session" || !w.resets || passed(w, now)) return -1
  var days = Math.max((w.resets - now) / 86400, 1)
  return Math.floor((100 - w.percent) / days)
}

function verdict(windows, now) {
  var first = 0
  var full = false
  var allJudged = windows.length > 0
  windows.forEach(function(w) {
    if (!passed(w, now) && w.percent >= 100) full = true
    var at = runsOut(w, now)
    if (at && (!first || at < first)) first = at
    if (!judged(w, now)) allJudged = false
  })
  if (full) return { state: "full", at: 0 }
  if (first) return { state: "out", at: first }
  return { state: allJudged ? "ok" : "", at: 0 }
}
