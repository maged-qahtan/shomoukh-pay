import fs from 'node:fs';
import path from 'node:path';

const EXPECTED_REF = 'zadypjemjmpmzxvwhwag';
const EXPECTED_URL = `https://${EXPECTED_REF}.supabase.co`;

function requiredEnv(name) {
  const value = (process.env[name] ?? '').trim();
  if (!value) {
    throw new Error(`Missing required environment variable: ${name}`);
  }
  return value;
}

function assertSafeKey(keyValue) {
  if (/service_role/i.test(keyValue)) {
    throw new Error('Forbidden service_role key detected in SUPABASE_ANON_KEY');
  }
}

const supabaseUrl = requiredEnv('SUPABASE_URL');
const supabaseAnonKey = requiredEnv('SUPABASE_ANON_KEY');
const appEnv = requiredEnv('APP_ENV');
const expectedProjectRef = requiredEnv('EXPECTED_SUPABASE_PROJECT_REF');

assertSafeKey(supabaseAnonKey);

if (expectedProjectRef !== EXPECTED_REF) {
  throw new Error(
    `EXPECTED_SUPABASE_PROJECT_REF must be "${EXPECTED_REF}", got "${expectedProjectRef}"`
  );
}

if (supabaseUrl !== EXPECTED_URL) {
  throw new Error(
    `SUPABASE_URL must be "${EXPECTED_URL}", got "${supabaseUrl}"`
  );
}

if (appEnv !== 'isolated') {
  throw new Error(`APP_ENV must be "isolated", got "${appEnv}"`);
}

const configPayload = {
  supabaseUrl,
  supabaseAnonKey,
  appEnv,
  expectedSupabaseProjectRef: expectedProjectRef,
};

const outputDir = path.resolve(process.cwd(), 'tools', 'wallet-test');
const outputFile = path.join(outputDir, 'runtime-config.js');

fs.mkdirSync(outputDir, { recursive: true });

const fileContent = `// Auto-generated for isolated preview (${EXPECTED_REF}) - do not commit secrets or service_role
window.__SHOMOUKH_RUNTIME_CONFIG__ = Object.freeze(${JSON.stringify(configPayload, null, 2)});
`;

fs.writeFileSync(outputFile, fileContent, { encoding: 'utf8', mode: 0o644 });
console.log(`Generated ${path.relative(process.cwd(), outputFile)} for project ${EXPECTED_REF}`);
