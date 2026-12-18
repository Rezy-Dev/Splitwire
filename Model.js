.pragma library

// Pure helpers for Splitwire. No Qt, no state: everything here can be unit
// tested in Node and reasoned about on its own. The Python helper repeats the
// important rules (it is the authority); these keep the form responsive and
// show the operator what the helper will decide before a round trip.

var MODES = ["split", "internet", "isolated", "dhcp"]

function modeMeta() {
  return [
    {
      id: "split",
      glyph: "\u{F0318}",
      title: "Split",
      subtitle: "Wi-Fi internet · cable internal",
      accent: "split"
    },
    {
      id: "internet",
      glyph: "\u{F0200}",
      title: "Internet",
      subtitle: "Cable is the default route",
      accent: "internet"
    },
    {
      id: "isolated",
      glyph: "\u{F0319}",
      title: "Isolated",
      subtitle: "No gateway, direct device",
      accent: "isolated"
    },
    {
      id: "dhcp",
      glyph: "\u{F0337}",
      title: "Automatic",
      subtitle: "Lease the address by DHCP",
      accent: "dhcp"
    }
  ]
}

function modeLabel(mode) {
  switch (mode) {
  case "split": return "Split"
  case "internet": return "Internet"
  case "isolated": return "Isolated"
  case "dhcp": return "DHCP"
  default: return "Unset"
  }
}

function modeForProfile(method, neverDefault, gateway) {
  if (method === "auto") return "dhcp"
  if (neverDefault) return gateway ? "split" : "isolated"
  return "internet"
}

function isIpv4(text) {
  var value = String(text || "").trim()
  var parts = value.split(".")
  if (parts.length !== 4) return false
  for (var i = 0; i < 4; i++) {
    if (!/^\d{1,3}$/.test(parts[i])) return false
    var octet = Number(parts[i])
    if (octet < 0 || octet > 255) return false
  }
  return true
}

function ipToInt(ip) {
  if (!isIpv4(ip)) return null
  var parts = String(ip).trim().split(".")
  var value = 0
  for (var i = 0; i < 4; i++) value = value * 256 + Number(parts[i])
  return value >>> 0
}

function intToIp(value) {
  var number = value >>> 0
  return [
    (number >>> 24) & 255,
    (number >>> 16) & 255,
    (number >>> 8) & 255,
    number & 255
  ].join(".")
}

function maskFor(prefix) {
  var bits = Math.max(0, Math.min(32, Number(prefix)))
  if (bits === 0) return 0
  return (0xFFFFFFFF << (32 - bits)) >>> 0
}

function parseAddress(text) {
  var value = String(text || "").trim()
  if (value === "") return { ok: false, ip: "", prefix: null, error: "" }
  var ip = value
  var prefix = null
  var slash = value.indexOf("/")
  if (slash >= 0) {
    ip = value.slice(0, slash)
    prefix = Number(value.slice(slash + 1))
    if (!Number.isInteger(prefix) || prefix < 0 || prefix > 32) {
      return { ok: false, ip: ip, prefix: null, error: "Prefix must be /0 to /32" }
    }
  }
  if (!isIpv4(ip)) return { ok: false, ip: ip, prefix: prefix, error: "Not an IPv4 address" }
  return { ok: true, ip: ip, prefix: prefix, error: "" }
}

// A gateway is almost always in the host's subnet. The first octet where the
// two differ says how wide the mask is: .12 vs .1 is /24, 10.20 vs 10.10 is
// /16, and only the first octet matching is /8.
function inferPrefix(ip, gateway) {
  if (!isIpv4(ip)) return 24
  var octets = String(ip).trim().split(".").map(Number)
  if (octets[0] === 169 && octets[1] === 254) return 16
  if (!isIpv4(gateway)) return 24
  var other = String(gateway).trim().split(".").map(Number)
  var same = 0
  for (var i = 0; i < 4; i++) {
    if (octets[i] === other[i]) same++
    else break
  }
  if (same === 4) return 32
  if (same === 3) return 24
  if (same === 2) return 16
  if (same === 1) return 8
  return 24
}

function subnetInfo(ip, prefix) {
  var address = ipToInt(ip)
  if (address === null) return null
  var bits = Number(prefix)
  if (!Number.isInteger(bits) || bits < 0 || bits > 32) return null
  var mask = maskFor(bits)
  var network = (address & mask) >>> 0
  var size = Math.pow(2, 32 - bits)
  var broadcast = bits === 32 ? network : (network + size - 1) >>> 0
  var first = bits <= 30 ? network + 1 : network
  var last = bits <= 30 ? broadcast - 1 : broadcast
  return {
    network: intToIp(network) + "/" + bits,
    networkAddress: intToIp(network),
    broadcast: intToIp(broadcast),
    first: intToIp(first),
    last: intToIp(last),
    size: size,
    prefix: bits
  }
}

function inSubnet(ip, networkCidr) {
  var address = ipToInt(ip)
  if (address === null) return false
  var parts = String(networkCidr || "").split("/")
  var base = ipToInt(parts[0])
  if (base === null) return false
  var bits = parts.length > 1 ? Number(parts[1]) : 32
  return (address & maskFor(bits)) >>> 0 === (base & maskFor(bits)) >>> 0
}

function normalizeRoutes(text) {
  var tokens = String(text || "").split(/[,\n;]+/)
  var routes = []
  for (var i = 0; i < tokens.length; i++) {
    var token = tokens[i].trim()
    if (token === "") continue
    var parts = token.split(/\s+/)
    var cidr = parts[0]
    if (cidr.indexOf("/") < 0) cidr += "/32"
    if (routes.indexOf(cidr) < 0) routes.push(cidr)
  }
  return routes
}

function routeOverlap(routes, otherSubnet) {
  if (!otherSubnet) return null
  var list = normalizeRoutes(routes)
  for (var i = 0; i < list.length; i++) {
    if (inSubnet(otherSubnet.split("/")[0], list[i]) && list[i] !== otherSubnet) return list[i]
  }
  return null
}

function formatSpeed(mbps) {
  if (!mbps || mbps <= 0) return ""
  if (mbps >= 10000) return "10G"
  if (mbps >= 1000) return (mbps % 1000 === 0 ? mbps / 1000 : (mbps / 1000).toFixed(1)) + "G"
  return mbps + "M"
}

function shortAddress(cidr) {
  var value = String(cidr || "")
  return value.replace(/\/(24|32)$/, "")
}

function fitName(value, fallback) {
  var clean = String(value || "").trim().replace(/[^A-Za-z0-9._-]+/g, "-").replace(/^[-._]+|[-._]+$/g, "").slice(0, 40)
  if (clean === "") clean = String(fallback || "ethernet")
  return clean.indexOf("splitwire/") === 0 ? clean : "splitwire/" + clean
}

function defaultRoute(routes) {
  var best = null
  for (var i = 0; i < (routes || []).length; i++) {
    var route = routes[i]
    if (route.dst !== "default" || !route.dev) continue
    if (best === null || Number(route.metric || 0) < Number(best.metric || 0)) best = route
  }
  return best
}

function routeSummary(routes, iface) {
  var list = routes || []
  var result = []
  for (var i = 0; i < list.length; i++) {
    var route = list[i]
    if (route.dst === "default" || route.scope === "link") continue
    if (iface && route.dev !== iface) continue
    result.push({ dst: route.dst, dev: route.dev, gateway: route.gateway || "" })
  }
  return result
}

function profileFor(interfaces, iface) {
  for (var i = 0; i < (interfaces || []).length; i++) {
    if (interfaces[i].name === iface) return interfaces[i]
  }
  return null
}

function describeState(device) {
  if (!device) return "No ethernet port"
  if (device.connected) return "Connected"
  if (device.carrier === false) return "Cable unplugged"
  if (device.state === "unavailable") return "Link down"
  return "Disconnected"
}

function pluralRoutes(count) {
  return count === 1 ? "1 route" : count + " routes"
}

function wifiSignalGlyph(signal) {
  var value = Number(signal || 0)
  var glyphs = ["\u{F092F}", "\u{F091F}", "\u{F0922}", "\u{F0925}", "\u{F0928}"]
  if (value >= 60) return glyphs[4]
  if (value >= 50) return glyphs[3]
  if (value >= 40) return glyphs[2]
  if (value >= 15) return glyphs[1]
  return glyphs[0]
}

// Map nmcli's advertised security string to the key-mgmt Splitwire writes.
function wifiSecurityKey(text) {
  var value = String(text || "").toUpperCase()
  if (value === "" || value === "--") return "none"
  if (value.indexOf("802.1X") >= 0 || value.indexOf("WPA-EAP") >= 0 || value.indexOf("ENTERPRISE") >= 0) return "wpa-eap"
  if (value.indexOf("WPA3") >= 0 && value.indexOf("WPA2") < 0) return "sae"
  if (value.indexOf("SAE") >= 0 && value.indexOf("WPA2") < 0) return "sae"
  return "wpa-psk"
}
