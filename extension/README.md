# eBay cookie extension

A Chrome extension, loaded unpacked, that saves the eBay cookie to Flipper each time the Seller Hub drafts page loads. While Flipper needs a cookie, it reloads that page, or opens it, at most once every 5 minutes.

## Install

1. Set `EXTENSION_TOKEN` in `mise.local.toml` and restart the server.
2. Copy `config.example.js` to `config.js` and set the same token.
3. Open `chrome://extensions`, turn on Developer mode, click Load unpacked, and pick this folder.

Click the extension's reload button after changing `config.js`.
