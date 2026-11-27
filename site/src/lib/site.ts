import fs from 'node:fs';
import path from 'node:path';

/** The app version in ../Resources/Info.plist at build time. */
export const APP_VERSION: string = (() => {
  try {
    const plist = fs.readFileSync(path.resolve(process.cwd(), '..', 'Resources', 'Info.plist'), 'utf8');
    return plist.match(/<key>CFBundleShortVersionString<\/key>\s*<string>([0-9.]+)<\/string>/)?.[1] ?? '0.1.0';
  } catch {
    return '0.1.0';
  }
})();

export const SITE = {
  name: 'Mirage',
  url: 'https://saibarathr.github.io/mirage/',
  repo: 'https://github.com/SaiBarathR/mirage',
  releases: 'https://github.com/SaiBarathR/mirage/releases',
  latestRelease: 'https://github.com/SaiBarathR/mirage/releases/latest',
  releasesApi: 'https://api.github.com/repos/SaiBarathR/mirage/releases/latest',
  description:
    'Mirage is a macOS menu bar app that creates virtual displays: any size, HiDPI, 24 to 240 Hz, mirrored or arranged, with a Keep Awake switch. Free and open source.',
};

export interface ReleaseInfo {
  version: string;
  /** Direct link to the zip, or the latest-release page when it isn't known. */
  zipUrl: string;
  zipName: string;
  /** "1.4 MB", or null when the size isn't known. */
  size: string | null;
  sumsUrl: string;
  notesUrl: string;
}

// Used when GitHub's API can't be reached at build time. The page script refreshes these from the API in the
// browser, so a stale fallback only shows until the request comes back.
const FALLBACK: ReleaseInfo = {
  version: '0.1.0',
  zipUrl: SITE.latestRelease,
  zipName: 'Mirage-0.1.0-macos-universal.zip',
  size: '1.4 MB',
  sumsUrl: SITE.latestRelease,
  notesUrl: SITE.latestRelease,
};

type Asset = { name: string; browser_download_url: string; size: number };
type Release = { tag_name: string; html_url: string; assets: Asset[] };

let pending: Promise<ReleaseInfo> | null = null;

/** The latest release's version, zip and size, read from GitHub once per build. */
export function latestRelease(): Promise<ReleaseInfo> {
  pending ??= (async () => {
    try {
      const headers: Record<string, string> = { Accept: 'application/vnd.github+json', 'User-Agent': 'mirage-site-build' };
      if (process.env.GITHUB_TOKEN) headers.Authorization = `Bearer ${process.env.GITHUB_TOKEN}`;
      const res = await fetch(SITE.releasesApi, { headers, signal: AbortSignal.timeout(8000) });
      if (!res.ok) throw new Error(`GitHub API ${res.status}`);
      const r = (await res.json()) as Release;
      const zip = r.assets.find((a) => /^Mirage-.*-macos-universal\.zip$/i.test(a.name)) ?? r.assets.find((a) => /\.zip$/i.test(a.name));
      if (!zip) throw new Error('no zip in the latest release');
      const sums = r.assets.find((a) => /^SHA256SUMS/i.test(a.name));
      return {
        version: r.tag_name.replace(/^v/, ''),
        zipUrl: zip.browser_download_url,
        zipName: zip.name,
        size: `${(zip.size / 1048576).toFixed(1)} MB`,
        sumsUrl: sums?.browser_download_url ?? r.html_url,
        notesUrl: r.html_url,
      };
    } catch (error) {
      console.warn(`[mirage-site] using the fallback release info: ${(error as Error).message}`);
      return FALLBACK;
    }
  })();
  return pending;
}

/** "Version 0.1.0 · 1.4 MB · universal", the same text the page script writes. */
export function versionLine(r: ReleaseInfo): string {
  return ['Version ' + r.version, r.size, 'universal'].filter(Boolean).join(' · ');
}

/** Prefix a site path with the base path (/mirage/). */
export function url(p = ''): string {
  const base = import.meta.env.BASE_URL.replace(/\/?$/, '/');
  return base + p.replace(/^\//, '');
}
