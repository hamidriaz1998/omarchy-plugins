function classify(line) {
  const explicit = line.match(/\b(?:level|severity)["']?\s*[:=]\s*["']?([a-z]+)/i)
  const token = explicit ? explicit[1] : line
  if (/\b(?:err(?:or)?|fail(?:ed|ure)?|fatal|panic|critical|crit|denied|exception|emerg|alert|segfault)\b/i.test(token)) return "error"
  if (/\b(?:warn(?:ing)?|timeout|timed out|retrying|degraded|deprecated)\b/i.test(token)) return "warning"
  if (/\b(?:debug|trace|verbose)\b/i.test(token)) return "debug"
  if (/\b(?:success(?:ful(?:ly)?)?|started|ready|connected|completed|listening|succeeded)\b/i.test(line)) return "success"
  if (/\b(?:info|notice)\b/i.test(token)) return "info"
  return "normal"
}

function parse(text) {
  const data = text.replace(/\x1b\[[0-9;:?]*[ -/]*[@-~]/g, "").replace(/\s+$/, "")
  if (!data) return []
  return data.split("\n").slice(-200).map(line => ({message: line, level: classify(line)}))
}