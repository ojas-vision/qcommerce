declare global {
  interface Window { __NIMBU_CONFIG__?: { apiUrl?: string } }
}

/** Base URL of the Nimbu API, read at runtime from public/config.js. */
export const API_URL: string = (window.__NIMBU_CONFIG__?.apiUrl ?? 'http://localhost:5116').replace(/\/+$/, '');
