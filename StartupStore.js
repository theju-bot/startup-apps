.pragma library

var FIELD_CODE_RE = /^%[uUfFickdDnNvm]$/
var SAFE_ARG_RE = /^[A-Za-z0-9_@%+=:,./-]+$/

function shellQuote(arg) {
  var s = String(arg === null || arg === undefined ? "" : arg)
  if (s.length === 0) return "''"
  if (SAFE_ARG_RE.test(s)) return s
  return "'" + s.replace(/'/g, "'\\''") + "'"
}

function translate(tr, key, fallback) {
  if (typeof tr === "function") {
    var out = tr(key)
    if (out !== undefined && out !== null && String(out).length > 0) return String(out)
  }
  return fallback
}

function formatArg(template, val) {
  var s = String(template)
  if (typeof s.arg === "function") return s.arg(val)
  return s.replace("%1", function() { return String(val) })
}

function workspaceLabel(ws, tr) {
  var value = String(ws === null || ws === undefined ? "" : ws).trim()
  if (value.length === 0) return translate(tr, "place.default", "Default")
  if (value === "special:scratchpad") return translate(tr, "place.scratchpad", "Scratchpad")
  if (value.indexOf("special:") === 0) {
    var specialName = value.slice(8)
    return specialName.length > 0
      ? formatArg(translate(tr, "place.special", "Special: %1"), specialName)
      : translate(tr, "place.specialEmpty", "Special")
  }
  return formatArg(translate(tr, "place.workspace", "WS %1"), value)
}

function placementSummary(entry, tr) {
  if (!entry) return translate(tr, "place.default", "Default")
  var parts = []
  var ws = String(entry.workspace || "").trim()
  if (ws.length > 0) {
    parts.push(workspaceLabel(ws, tr))
    if (entry.silent) parts.push(translate(tr, "place.silent", "Silent"))
  }
  var monitor = String(entry.monitor || "").trim()
  if (monitor.length > 0) parts.push(monitor)
  if (entry.floating) parts.push(translate(tr, "place.float", "Float"))
  return parts.length > 0 ? parts.join(" · ") : translate(tr, "place.default", "Default")
}

function extractDesktopCommand(entry) {
  if (!entry) return ""
  var raw = entry.command
  var tokens = []

  if (raw && typeof raw.length === "number" && typeof raw !== "string") {
    for (var i = 0; i < raw.length; i++) {
      var token = String(raw[i] === null || raw[i] === undefined ? "" : raw[i])
      if (!token || FIELD_CODE_RE.test(token)) continue
      var cleaned = token.replace(/%[uUfFickdDnNvm]/g, "").replace(/%%/g, "%")
      if (cleaned.length === 0) continue
      tokens.push(shellQuote(cleaned))
    }
    if (tokens.length > 0) return tokens.join(" ")
  } else if (typeof raw === "string" && raw.trim().length > 0) {
    var parts = raw.trim().split(/\s+/)
    for (var j = 0; j < parts.length; j++) {
      var part = parts[j]
      if (!part || FIELD_CODE_RE.test(part)) continue
      var cleanedPart = part.replace(/%[uUfFickdDnNvm]/g, "").replace(/%%/g, "%")
      if (cleanedPart.length > 0) tokens.push(cleanedPart)
    }
    if (tokens.length > 0) return tokens.join(" ")
  }

  var execStr = String(entry.execString || "").trim()
  if (execStr.length > 0) {
    var execParts = execStr.split(/\s+/)
    for (var k = 0; k < execParts.length; k++) {
      var ep = execParts[k]
      if (!ep || FIELD_CODE_RE.test(ep)) continue
      var cleanedEp = ep.replace(/%[uUfFickdDnNvm]/g, "").replace(/%%/g, "%")
      if (cleanedEp.length > 0) tokens.push(cleanedEp)
    }
    return tokens.join(" ")
  }

  return ""
}

function entryKeywordText(entry) {
  try {
    if (entry && entry.keywords && typeof entry.keywords.join === "function") {
      return entry.keywords.join(" ")
    }
  } catch (e) {
  }
  return ""
}

function scoreDesktopEntry(entry, query) {
  var q = String(query || "").trim().toLowerCase()
  if (!q) return 0

  var name = String(entry.name || entry.id || "").toLowerCase()
  var id = String(entry.id || "").toLowerCase()
  var genericName = String(entry.genericName || "").toLowerCase()
  var comment = String(entry.comment || "").toLowerCase()
  var keywords = entryKeywordText(entry).toLowerCase()
  var haystack = [name, id, genericName, comment, keywords].join(" ")

  var terms = q.split(/\s+/)
  for (var i = 0; i < terms.length; i++) {
    if (terms[i] && haystack.indexOf(terms[i]) < 0) return -1
  }

  var nameIdx = name.indexOf(q)
  if (nameIdx === 0) return 10000 - name.length
  var idIdx = id.indexOf(q)
  if (idIdx === 0) return 9000 - id.length
  if (nameIdx > 0) return 8000 - nameIdx * 10 - name.length
  if (idIdx > 0) return 7000 - idIdx * 10 - id.length
  var genIdx = genericName.indexOf(q)
  if (genIdx >= 0) return 6000 - genIdx * 10 - genericName.length
  return 5000 - name.length
}

function buildSortedDesktopApps(values, query) {
  var list = values || []
  var q = String(query || "").trim()
  var scored = []

  for (var i = 0; i < list.length; i++) {
    var entry = list[i]
    if (!entry || entry.noDisplay) continue

    var desktopId = String(entry.id || "")
    var name = String(entry.name || desktopId || "")
    if (!name && !desktopId) continue

    var score = scoreDesktopEntry(entry, q)
    if (score < 0) continue

    var subtext = String(entry.genericName || entry.comment || desktopId || "")
    scored.push({
      score: score,
      sortName: name.toLowerCase(),
      sortId: desktopId.toLowerCase(),
      item: {
        desktopId: desktopId,
        name: name,
        icon: String(entry.icon || ""),
        command: extractDesktopCommand(entry),
        runInTerminal: !!entry.runInTerminal,
        subtext: subtext
      }
    })
  }

  scored.sort(function(a, b) {
    if (q && a.score !== b.score) return b.score - a.score
    if (a.sortName < b.sortName) return -1
    if (a.sortName > b.sortName) return 1
    if (a.sortId < b.sortId) return -1
    if (a.sortId > b.sortId) return 1
    return 0
  })

  var result = []
  for (var j = 0; j < scored.length; j++) {
    result.push(scored[j].item)
  }
  return result
}

function validateCustomEntry(name, command, tr) {
  var rawName = String(name === null || name === undefined ? "" : name)
  var rawCommand = String(command === null || command === undefined ? "" : command)

  if (/[\r\n\0]/.test(rawName)) {
    return {
      ok: false,
      error: translate(tr, "err.nameNewlines", "App name cannot contain newlines or null bytes.")
    }
  }
  if (/[\r\n\0]/.test(rawCommand)) {
    return {
      ok: false,
      error: translate(tr, "err.commandNewlines", "Command cannot contain newlines or null bytes.")
    }
  }

  var trimmedName = rawName.trim()
  var trimmedCommand = rawCommand.trim()

  if (trimmedName.length === 0) {
    return {
      ok: false,
      error: translate(tr, "err.nameRequired", "App name is required.")
    }
  }
  if (trimmedCommand.length === 0) {
    return {
      ok: false,
      error: translate(tr, "err.commandRequired", "Command is required.")
    }
  }

  return { ok: true, error: "" }
}
