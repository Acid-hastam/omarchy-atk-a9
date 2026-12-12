// Pure helpers for the ATK Dragonfly A9 panel.

var DEBOUNCE_MS = [0, 1, 2, 4, 8, 15, 20]
var SLEEP_SECONDS = [30, 60, 120, 180, 300, 600, 900, 1200, 1800]
var STAGE_COLORS = ["#ff0000", "#00ff00", "#0000ff", "#ff00ff", "#00ffff", "#ffff00", "#ff8000", "#ffffff"]

function sanitizeText(s) {
  return String(s === undefined || s === null ? "" : s)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
}

function clampDpi(v, minDpi, maxDpi, step) {
  var lo = Number(minDpi) > 0 ? Number(minDpi) : 100
  var hi = Number(maxDpi) > 0 ? Number(maxDpi) : 18000
  var st = Number(step) > 0 ? Number(step) : 50
  var n = Math.round(Number(v) / st) * st
  return Math.max(lo, Math.min(hi, n))
}

function parseStatus(text) {
  try {
    var s = JSON.parse(String(text || "").trim())
    return (s && typeof s === "object") ? s : null
  } catch (e) {
    return null
  }
}

function batteryIcon(status) {
  if (!status || !status.connected) return "󰍾"
  if (status.online === false) return "󰍾"
  if (status.link === "wired") return "󰍽"
  var bat = status.battery || {}
  var pct = Number(bat.percent)
  if (bat.charging) return "󰂄"
  if (!isFinite(pct) || bat.percent === null || bat.percent === undefined) return "󰍽"
  if (pct >= 90) return "󰁹"
  if (pct >= 70) return "󰂁"
  if (pct >= 50) return "󰁿"
  if (pct >= 30) return "󰁽"
  if (pct >= 10) return "󰁻"
  return "󰂎"
}

function sleepLabel(seconds, sLabel, minLabel) {
  var s = Number(seconds)
  if (s < 60) return s + " " + sLabel
  var m = s / 60
  return (m === Math.floor(m) ? m : m.toFixed(1)) + " " + minLabel
}

function sleepOptions(sLabel, minLabel) {
  return SLEEP_SECONDS.map(function (s) {
    return { value: String(s), label: sleepLabel(s, sLabel, minLabel) }
  })
}

function debounceOptions() {
  return DEBOUNCE_MS.map(function (ms) {
    return { value: String(ms), label: ms + " ms" }
  })
}

function lodOptions() {
  return [
    { value: "0.7", label: "0.7 mm" },
    { value: "1.0", label: "1.0 mm" },
    { value: "2.0", label: "2.0 mm" }
  ]
}
