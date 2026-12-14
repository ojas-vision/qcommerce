declare global {
  interface Window { __OJAS_CONFIG__?: { apiUrl?: string } }
}

/** Base URL of the Ojas API, read at runtime from public/config.js. */
export const API_URL: string = (window.__OJAS_CONFIG__?.apiUrl ?? 'http://localhost:5116').replace(/\/+$/, '');
