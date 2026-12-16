Answers from Firecrawl's own `playwright-service` (image
`ghcr.io/firecrawl/playwright-service@sha256:937fd57c1f093a2117d40ce0493bee4c9743ecc37f79564653b67425750903d6`),
recorded Dec 16, 2026 for AI8c step 0. Page HTML is cut to 400 characters.
The stand-in must answer with the same keys and the same refusal shape.
`scrape-redirect-private.json` is the public redirector refusing the redirect
itself (public redirect services won't point at private addresses), so the
stand-in's redirect refusal is tested locally (test/browser-guard.mjs).
