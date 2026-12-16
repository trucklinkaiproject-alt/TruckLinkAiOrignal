import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
import ts from 'typescript';

const ADMIN_ROOT = path.resolve(import.meta.dirname, '..');
const COMPILED_DIR = fs.mkdtempSync(path.join(os.tmpdir(), 'trucklink-admin-qa-'));

// Remove legacy workspace cache dir if present so repo stays clean
fs.rmSync(path.join(ADMIN_ROOT, 'tests', '.compiled'), { recursive: true, force: true });

// Transpile TypeScript utility under test cleanly into OS temp directory
const tsSource = fs.readFileSync(
  path.join(ADMIN_ROOT, 'src', 'utils', 'driverStatus.ts'),
  'utf8'
);
const transpiled = ts.transpileModule(tsSource, {
  compilerOptions: {
    module: ts.ModuleKind.ESNext,
    target: ts.ScriptTarget.ES2022,
  },
});
const outJsPath = path.join(COMPILED_DIR, 'driverStatus.mjs');
fs.writeFileSync(outJsPath, transpiled.outputText, 'utf8');

const driverStatusMod = await import(pathToFileURL(outJsPath).href);
const { evaluateAdminDriverStatus, evaluateBrokerNetworkStatus } = driverStatusMod;

test.after(() => {
  fs.rmSync(COMPILED_DIR, { recursive: true, force: true });
});

test('TC-ADM-01: evaluateAdminDriverStatus enforces On Ride > Online > Offline priority and excludes stale heartbeats', () => {
  const nowMs = Date.UTC(2026, 11, 16, 12, 0, 0);
  const freshHeartbeat = new Date(nowMs - 20_000).toISOString();
  const staleHeartbeat = new Date(nowMs - 180_000).toISOString();

  // 1. Active order forces On Ride even if driver also has fresh heartbeat
  const onRide = evaluateAdminDriverStatus(
    {
      id: 'd1',
      name: 'Driver One',
      status: 'active',
      email_verified: true,
      vehicleType: 'Truck',
      vehicleNumber: 'LHR-101',
      availability_status: 'online',
      vehicle_available: true,
      last_heartbeat: freshHeartbeat,
      driver_latitude: 31.5204,
      driver_longitude: 74.3587,
    },
    { nowMs, hasActiveOrder: true }
  );
  assert.equal(onRide.presenceLabel, 'On Ride');
  assert.equal(onRide.isOnRide, true);

  // 2. No active order + fresh heartbeat + valid GPS => Online
  const online = evaluateAdminDriverStatus(
    {
      id: 'd2',
      name: 'Driver Two',
      status: 'active',
      email_verified: true,
      vehicleType: 'Truck',
      vehicleNumber: 'LHR-102',
      availability_status: 'online',
      vehicle_available: true,
      last_heartbeat: freshHeartbeat,
      driver_latitude: 31.5204,
      driver_longitude: 74.3587,
    },
    { nowMs, hasActiveOrder: false }
  );
  assert.equal(online.presenceLabel, 'Online');
  assert.equal(online.isOnline, true);

  // 3. Stale heartbeat > 120s => Offline (not Online)
  const offline = evaluateAdminDriverStatus(
    {
      id: 'd3',
      name: 'Driver Three',
      status: 'active',
      email_verified: true,
      vehicleType: 'Truck',
      vehicleNumber: 'LHR-103',
      availability_status: 'online',
      vehicle_available: true,
      last_heartbeat: staleHeartbeat,
      driver_latitude: 31.5204,
      driver_longitude: 74.3587,
    },
    { nowMs, hasActiveOrder: false }
  );
  assert.equal(offline.presenceLabel, 'Offline');
  assert.equal(offline.isOnline, false);
});

test('TC-ADM-02: evaluateBrokerNetworkStatus isolates Broker Online/Offline/Active state accurately', () => {
  assert.equal(evaluateBrokerNetworkStatus({ availability_status: 'online' }).label, 'Online');
  assert.equal(evaluateBrokerNetworkStatus({ availability_status: 'offline' }).label, 'Offline');
  assert.equal(evaluateBrokerNetworkStatus({ status: 'active' }).label, 'Active');
});

test('TC-ADM-03: Admin Panel lint (oxlint) & production build (tsc -b && vite build) succeed without Section C', () => {
  const npmCmd = process.platform === 'win32' ? 'npm.cmd' : 'npm';
  const shellOpts = { cwd: ADMIN_ROOT, stdio: 'pipe', shell: process.platform === 'win32' };
  execFileSync(npmCmd, ['run', 'lint'], shellOpts);
  execFileSync(npmCmd, ['run', 'build'], shellOpts);

  const sectionSrc = fs.readFileSync(
    path.join(ADMIN_ROOT, 'src', 'components', 'ml', 'SyntheticEvaluationSection.tsx'),
    'utf8'
  );
  assert.equal(sectionSrc.includes('Validation & Dataset Information'), false);
  assert.equal(sectionSrc.includes('Dataset & Split Provenance'), false);
  assert.equal(sectionSrc.includes('Grouped Cross-Validation'), false);
});

test('TC-ADM-04: Admin Panel MlPipeline dynamically resolves v001 metrics & isolates Real Evaluation N/A', () => {
  const metadataPath = path.resolve(ADMIN_ROOT, '..', 'ml', 'models', 'model_metadata.json');
  const meta = JSON.parse(fs.readFileSync(metadataPath, 'utf8'));
  const evalMetrics = meta.evaluation_metrics;
  assert.ok(evalMetrics.roc_auc > 0.9);
  assert.ok(evalMetrics.average_precision > 0.8);
  assert.ok(evalMetrics['precision@1'] > 0.8);
  assert.ok(evalMetrics['ndcg@3'] > 0.9);
  assert.ok(evalMetrics.mrr > 0.9);
  assert.ok(evalMetrics.map > 0.9);

  const mlPageSrc = fs.readFileSync(
    path.join(ADMIN_ROOT, 'src', 'pages', 'MlPipeline.tsx'),
    'utf8'
  );
  assert.equal(mlPageSrc.includes('Latest Held-Out Real Evaluation'), true);
  assert.equal(mlPageSrc.includes('Model Version Information & Registry'), true);
  assert.equal(mlPageSrc.includes('Rollback History'), true);
  assert.equal(mlPageSrc.includes('extractMetricsFromVersion'), true);
});
