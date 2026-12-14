// Writes public/config.js from environment variables. Used by the Render build:
//   API_URL=https://nimbu-api.onrender.com node scripts/write-config.mjs && ng build
import { writeFileSync } from 'node:fs';

const apiUrl = (process.env.API_URL || 'http://localhost:5116').replace(/\/+$/, '');
writeFileSync(
  new URL('../public/config.js', import.meta.url),
  `window.__NIMBU_CONFIG__ = ${JSON.stringify({ apiUrl })};\n`,
);
console.log(`config.js written with apiUrl=${apiUrl}`);
