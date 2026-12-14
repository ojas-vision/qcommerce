// Runtime settings for the web app. The Render build overwrites this file from the API_URL
// environment variable (see scripts/write-config.mjs), so one build works in every environment.
window.__NIMBU_CONFIG__ = { apiUrl: 'http://localhost:5116' };
