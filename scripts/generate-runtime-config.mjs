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

function decodeJwtPayload(token) {
  const parts = token.split('.');
  if (parts.length !== 3 || parts.some((part) => !part)) {
    throw new Error('SUPABASE_ANON_KEY must be a three-part JWT public anon key');
  }

  const encodedPayload = parts[1];
  if (!/^[A-Za-z0-9_-]+$/.test(encodedPayload)) {
    throw new Error('SUPABASE_ANON_KEY contains an invalid Base64URL JWT payload');
  }

  let payload;
  try {
    payload = JSON.parse(Buffer.from(encodedPayload, 'base64url').toString('utf8'));
  } catch {
    throw new Error('SUPABASE_ANON_KEY contains an invalid JWT payload');
  }

  if (!payload || typeof payload !== 'object' || Array.isArray(payload)) {
    throw new Error('SUPABASE_ANON_KEY JWT payload must be a JSON object');
  }

  return payload;
}

function assertSafePublicAnonKey(keyValue) {
  if (/service_role/i.test(keyValue)) {
    throw new Error('Forbidden service_role key detected in SUPABASE_ANON_KEY');
  }

  const payload = decodeJwtPayload(keyValue);

  if (payload.role !== 'anon') {
    throw new Error('SUPABASE_ANON_KEY JWT role must be exactly "anon"');
  }

  if (payload.ref !== EXPECTED_REF) {
    throw new Error(`SUPABASE_ANON_KEY JWT ref must be exactly "${EXPECTED_REF}"`);
  }
}

const supabaseUrl = requiredEnv('SUPABASE_URL');
const supabaseAnonKey = requiredEnv('SUPABASE_ANON_KEY');
const appEnv = requiredEnv('APP_ENV');
const expectedProjectRef = requiredEnv('EXPECTED_SUPABASE_PROJECT_REF');

assertSafePublicAnonKey(supabaseAnonKey);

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
