// Sends the Cookie header of each drafts page load to Flipper. eBay gets no extra request.
import { token, url } from "./config.js"

chrome.webRequest.onSendHeaders.addListener(
  ({ requestHeaders }) => {
    const cookie = requestHeaders.find(header => header.name.toLowerCase() === "cookie")?.value
    if (!cookie) return

    fetch(url, {
      method: "POST",
      headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
      body: JSON.stringify({ ebay_cookie: cookie }),
    })
      .then(response => response.ok || console.warn(`Flipper answered ${response.status}`))
      .catch(error => console.warn("Flipper is unreachable", error))
  },
  { urls: ["https://www.ebay.com/sh/lst/drafts*"], types: ["main_frame"] },
  // Chrome leaves out the Cookie header without extraHeaders.
  ["requestHeaders", "extraHeaders"],
)
