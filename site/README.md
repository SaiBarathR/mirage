# Mirage website

The site at https://saibarathr.github.io/mirage/, built with [Astro](https://astro.build) into plain static files.
The only JavaScript on the pages is a few small scripts (theme, menu, copy buttons, download links, video fallback).

```sh
cd site
npm ci
npm run dev       # http://localhost:4321/mirage/
npm run build     # static site in site/dist
npm run preview   # serve site/dist
```

`.github/workflows/pages.yml` builds and deploys it on every push to `main` that touches `site/` or `docs/`.

## Where the content comes from

| Page | Source |
| --- | --- |
| Home, Download | `site/src/pages/index.astro`, `site/src/pages/download.astro` |
| Getting started, Closed-lid and remote Macs, Troubleshooting and limits | `site/src/guides/*.md` |
| Changelog | `docs/releases/*.md`, newest version first |
| Download button version and size | GitHub's latest-release API at build time (fallback in `src/lib/site.ts`), refreshed in the browser by `src/lib/client.ts` |

Screenshots in `public/images` were rendered with `Mirage --render-docs`, converted to sRGB and saved as WebP, each in
light and dark; the page shows the one that matches the theme. `options-*.webp` is the tall editor render cropped to
the editor pane. The menu bar menu on the home page (`src/components/MenuDemo.astro`) is HTML and CSS, with the menu bar
glyph redrawn from `StatusIcon` in `StatusItemController.swift` (`src/components/StatusGlyph.astro`).

## Design

Neutral stone greys, charcoal and one solid amber accent (`#ffbe36`, from the icon's display; amber text is `#8a5300`
in light mode and `#ffcf6b` in dark). No purple and no gradients anywhere, including images and code highlighting
(`src/lib/code-themes.mjs` recolours GitHub's themes). The site mark (`src/assets/mirage-mark.svg`, also
`public/favicon.svg`) is the app icon's two displays on a full-bleed tile; `apple-touch-icon.png`, `icon-192.png` and
`icon-512.png` come from `scripts/make-icon.swift`.

## Videos

Drop `public/media/demo.mp4` and `public/media/promo.mp4` in and rebuild. Until a file exists, its slot shows the
poster (`demo-poster.webp` / `promo-poster.webp`, 1280×720) with a "Video coming soon" label instead of a player.
The promo plays on the home page and the demo on the download page.

Icons are from [Lucide](https://lucide.dev) (ISC license), drawn inline at build time.
