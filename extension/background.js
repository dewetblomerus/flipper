// Saves the eBay cookie to Flipper, and reloads the drafts page when Flipper needs one.
import { token, url } from "./config.js"

const draftsUrl = "https://www.ebay.com/sh/lst/drafts"
const headers = { authorization: `Bearer ${token}`, "content-type": "application/json" }

// Saving: the Cookie header of each drafts page load. eBay gets no extra request.
chrome.webRequest.onSendHeaders.addListener(
  ({ requestHeaders }) => {
    const cookie = requestHeaders.find(header => header.name.toLowerCase() === "cookie")?.value
    if (!cookie) return

    fetch(url, { method: "POST", headers, body: JSON.stringify({ ebay_cookie: cookie }) })
      .then(response => response.ok || console.warn(`Flipper answered ${response.status}`))
      .catch(error => console.warn("Flipper is unreachable", error))
  },
  { urls: [`${draftsUrl}*`], types: ["main_frame"] },
  // Chrome leaves out the Cookie header without extraHeaders.
  ["requestHeaders", "extraHeaders"],
)

// Reloading: Flipper says when, at most once every 5 minutes.
let reachable = true
let running = false

async function check() {
  try {
    const response = await fetch(`${url}/reload`, {
      method: "POST",
      headers,
      signal: AbortSignal.timeout(5000),
    })
    if (!response.ok) throw new Error(`Flipper answered ${response.status}`)
    const { reload } = await response.json()
    if (!reachable) console.info("Flipper is reachable")
    reachable = true
    if (reload) await reloadDrafts()
  } catch (error) {
    if (reachable) console.warn("Flipper is unreachable", error)
    reachable = false
  }
}

async function reloadDrafts() {
  const [tab] = await chrome.tabs.query({ url: `${draftsUrl}*` })
  if (tab) return chrome.tabs.reload(tab.id)

  const windows = await chrome.windows.getAll()
  if (windows.length) return chrome.tabs.create({ url: draftsUrl, active: false })
  return chrome.windows.create({ url: draftsUrl, focused: false })
}

// Each second's extension API call keeps the worker alive. Alarms fire at most every 30
// seconds, so one only restarts the loop after Chrome stops the worker.
async function loop() {
  if (running) return
  running = true

  while (true) {
    await check()
    await chrome.runtime.getPlatformInfo()
    await new Promise(resolve => setTimeout(resolve, 1000))
  }
}

chrome.alarms.create("restart", { periodInMinutes: 0.5 })
chrome.alarms.onAlarm.addListener(loop)
chrome.runtime.onStartup.addListener(loop)
loop()
