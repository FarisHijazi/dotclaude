---
name: highlight-link
description: When pointing the user to a specific sentence or passage on a webpage (a doc, a source, "where does it say that?"), give a Chrome text-fragment link that scrolls to and highlights it. Use whenever you cite or quote a web page.
---

Link to the exact passage, not just the page: append `#:~:text=` plus the URL-encoded words (copied exactly from the page, spaces as `%20`).

Example: `https://example.com/ha-guide#:~:text=high%20availability%20focuses%20on%20keeping`

- Use 4-8 distinctive consecutive words from a single paragraph.
- Drop any existing `#anchor`: the fragment replaces it.
- Encode `-` `,` `&` as `%2D` `%2C` `%26`.
- Put the link next to the claim it backs up.
