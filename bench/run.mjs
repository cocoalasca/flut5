#!/usr/bin/env node
// Automated Flut5 benchmark, reference-capture, pixel-diff, and CDP profiler runner.
// Zero external dependencies — uses Node.js 24 built-in http, WebSocket, fetch, child_process.
import { spawn, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import http from 'node:http';
import net from 'node:net';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

import { decodePng, diffPngBuffers } from './pixel_diff.mjs';

class WasmOomError extends Error {
  constructor(message) {
    super(message);
    this.name = 'WasmOomError';
  }
}

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
// The checkout to benchmark. `--root=<dir>` points this runner at another one
// (a git worktree of an older commit, say), so two versions of the library are
// always measured by the same runner.
const ROOT_ARG = process.argv.find((a) => a.startsWith('--root='));
const REPO_ROOT = ROOT_ARG
  ? path.resolve(ROOT_ARG.slice('--root='.length))
  : path.resolve(__dirname, '..');
// The harness is an app of its own, so a fresh clone can run it.
const APP_DIR = path.join(REPO_ROOT, 'bench', 'harness');
const CHROME_BIN = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';

const ALL_SCENARIOS = [
  'demo7_chars_10000',
  'demo7_chars_1000',
  'demo11_slime_80000',
  'demo11_slime_40000',
  'mixed_elements_3000',
  'mixed_trail_3000',
  'particles_varied_5000',
  'custom_shapes_2000',
  'images_sprites_2000',
  'text_stress_600',
  'transparent_bg_2000',
  'demo8_trail_arcs',
  'scroll_container_2000',
];

// The parts of the library the scenes above barely touch.
const FEATURE_SCENARIOS = [
  'blur_filters_900',
  'pixelate_filters_1500',
  'dither_filters_1500',
  'physics_particles_2000',
  'physics_bodies_200',
  'text_outlines',
  'shape_runs_2600',
  'plain_fills_7000',
  'small_figures_800',
  'soft_shapes_500',
  'neon_tubes_640',
  'neon_signs_240',
  'neon_turned_300',
  'dither_planets_24',
  'pixel_noodles_24',
  'neon_curves_30',
  'glow_pulse_400',
  'glow_lines_48',
  'glow_outlines_60',
];

// Sketches as they are commonly written: lines, points, recursion, polylines,
// gradients, changing numbers, noise, tints and images from many files.
const WORKLOAD_SCENARIOS = [
  'flow_lines_6000',
  'point_cloud_20000',
  'hue_wheel_12000',
  'tree_branches_4000',
  'polylines_8000',
  'gradient_shapes_600',
  'counter_texts_500',
  'trail_texts_400',
  'noise_grid_9000',
  'tinted_sprites_1500',
  'tile_map_2560',
  'many_images_2000',
  'photo_wall_120',
];

// Text that grows and shrinks, fades, is measured, blended or has a gradient.
const TEXT_SCENARIOS = [
  'pulsing_words_300',
  'rising_words_200',
  'measured_labels_400',
  'blended_words_300',
  'gradient_words_100',
];

// Sketches that draw each of their things whole before the next one, so that
// images, shapes, lines and text take turns.
const COMBINED_SCENARIOS = [
  'game_units_800',
  'graph_nodes_1000',
  'outlined_circles_4000',
  'turned_rects_3000',
  'constellation_450',
  'clipped_cards_300',
  'pixel_plasma_360',
  'varied_shapes_3000',
  'varied_multiply_3000',
  'glow_particles_6000',
  'trail_glow_2000',
];

// Sketches that have the library calculate a lot: vectors, rays, the outlines
// of letters.
const CALCULATION_SCENARIOS = [
  'flock_300',
  'ray_lights_5',
  'letter_contours_120',
  'metaballs_24',
  'text_pulse',
  'flock_steering_300',
  'quadtree_net_1500',
];

// What sketches do with the state of the engine: blend modes, mirrored and
// stretched figures, next to nothing at all.
const ENGINE_SCENARIOS = [
  'glow_cores_2000',
  'mirrored_walkers_800',
  'squash_balls_1500',
  'falling_leaves_2000',
  'one_circle',
];

// Shapes of many corners: ridges, terrains, arcs, and figures that come back.
const FIGURE_SCENARIOS = [
  'ridge_lines_60',
  'turning_figures_1200',
  'motion_paths_300',
  'terrain_strips_5000',
  'terrain_quads_3000',
  'arc_gauges_600',
  'gears_400',
];

// Sprite sheets, flipped and turned images, clips and long lists.
const SURFACE_SCENARIOS = [
  'sheet_heroes_800',
  'sheet_heroes_trail',
  'sheet_heroes_unflipped',
  'file_heroes_unflipped',
  'sheet_spins_1500',
  'file_spins_1500',
  'round_portraits_240',
  'long_list_800',
  'fresh_gradients_400',
];

// Piles, fountains, soft bodies and stacked boxes.
const PHYSICS_SCENARIOS = [
  'physics_pile_1500',
  'physics_fountain_1500',
  'physics_soft_40',
  'physics_boxes_240',
];

// Sketches with a trail and one thing in it that WebGL has trouble with.
const TRAIL_SCENARIOS = [
  'trail_guest_none',
  'trail_guest_gradients',
  'trail_guest_difference',
  'trail_guest_clip',
  'trail_guest_container',
  'trail_guest_blur',
  'trail_guest_neon',
  'trail_guest_pixels',
  'trail_guest_add',
];

// Seeded random sketches, only ever compared pixel by pixel.
const FIDELITY_SCENARIOS = [
  'shape_kinds',
  'contour_kinds',
  'still_shapes',
  'still_shapes_trail',
  'drifting_shapes',
  'trail_ghosts',
  'thin_clips_trail',
  ...['shapes', 'text', 'images', 'everything', 'containers']
    .flatMap((mix) => [1, 2, 3].map((seed) => `random_${mix}_${seed}`)),
  'slow_glows_12',
  'slow_sprites_180',
];

function parseArgs(argv) {
  const opts = {
    mode: 'web_profile_canvaskit',
    action: 'bench',
    out: path.join(__dirname, 'baseline.json'),
    scenarios: null,
    skipBuild: false,
    refFrames: 20,
    warmup: null,
    measured: null,
    minMeasured: null,
    noCoi: false,
    refDir: null,
    headless: false,
    repeat: 1,
    note: null,
    profileDir: null,
    diffDir: null,
    againstExact: false,
    displayHz: null,
    vsync: false,
    pixelRatio: 2,
    params: {},
  };
  for (const arg of argv) {
    if (arg.startsWith('--mode=')) opts.mode = arg.slice('--mode='.length);
    else if (arg.startsWith('--action=')) opts.action = arg.slice('--action='.length);
    else if (arg.startsWith('--out=')) opts.out = path.resolve(REPO_ROOT, arg.slice('--out='.length));
    else if (arg.startsWith('--scenarios=')) {
      opts.scenarios = arg.slice('--scenarios='.length).split(',').map((s) => s.trim()).filter(Boolean);
    } else if (arg === '--skip-build') opts.skipBuild = true;
    else if (arg.startsWith('--ref-frames=')) opts.refFrames = Number(arg.slice('--ref-frames='.length));
    else if (arg.startsWith('--warmup=')) opts.warmup = Number(arg.slice('--warmup='.length));
    else if (arg.startsWith('--measured=')) opts.measured = Number(arg.slice('--measured='.length));
    else if (arg.startsWith('--min-measured=')) opts.minMeasured = Number(arg.slice('--min-measured='.length));
    else if (arg === '--no-coi') opts.noCoi = true;
    else if (arg === '--headless') opts.headless = true;
    else if (arg === '--vsync') opts.vsync = true;
    else if (arg.startsWith('--display-hz=')) opts.displayHz = Number(arg.slice('--display-hz='.length));
    // The browser's device pixel ratio. 2 is what every stored result uses.
    else if (arg.startsWith('--pixel-ratio=')) opts.pixelRatio = Number(arg.slice('--pixel-ratio='.length));
    else if (arg.startsWith('--repeat=')) opts.repeat = Math.max(1, Number(arg.slice('--repeat='.length)));
    else if (arg.startsWith('--profile-dir=')) opts.profileDir = path.resolve(arg.slice('--profile-dir='.length));
    else if (arg.startsWith('--diff-dir=')) opts.diffDir = path.resolve(arg.slice('--diff-dir='.length));
    // Compares live trails with the exact ones rather than with live ones.
    else if (arg === '--against-exact') opts.againstExact = true;
    else if (arg.startsWith('--param=')) {
      // Passed straight to the page, e.g. --param=trailBatch=4.
      const [key, ...value] = arg.slice('--param='.length).split('=');
      opts.params[key] = value.join('=');
    } else if (arg.startsWith('--note=')) opts.note = arg.slice('--note='.length);
    else if (arg.startsWith('--ref-dir=')) opts.refDir = path.resolve(REPO_ROOT, arg.slice('--ref-dir='.length));
  }
  return opts;
}

function getFreePort() {
  return new Promise((resolve, reject) => {
    const srv = net.createServer();
    srv.unref();
    srv.on('error', reject);
    srv.listen(0, '127.0.0.1', () => {
      const { port } = srv.address();
      srv.close(() => resolve(port));
    });
  });
}

function sleep(ms) {
  return new Promise((r) => setTimeout(r, ms));
}

function getGitInfo() {
  const sha = spawnSync('git', ['rev-parse', '--short', 'HEAD'], { cwd: REPO_ROOT, encoding: 'utf8' });
  const dirty = spawnSync('git', ['status', '--short', 'lib/'], { cwd: REPO_ROOT, encoding: 'utf8' });
  const flutter = spawnSync('flutter', ['--version'], { cwd: REPO_ROOT, encoding: 'utf8' });
  return {
    git_sha: (sha.stdout || '').trim(),
    lib_dirty: (dirty.stdout || '').trim().length > 0,
    flutter_version: (flutter.stdout || '').split('\n').slice(0, 4).join(' | ').trim(),
    host_os: `${os.platform()} ${os.release()} (${os.arch()})`,
    timestamp: new Date().toISOString(),
  };
}

const MIME_TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.mjs': 'application/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.wasm': 'application/wasm',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.svg': 'image/svg+xml',
  '.ico': 'image/x-icon',
  '.ttf': 'font/ttf',
  '.otf': 'font/otf',
  '.woff': 'font/woff',
  '.woff2': 'font/woff2',
  '.frag': 'text/plain; charset=utf-8',
};

function startStaticServer(rootDir, port, { crossOriginIsolated = false } = {}) {
  return new Promise((resolve, reject) => {
    const server = http.createServer((req, res) => {
      const urlPath = (req.url || '/').split('?')[0];
      let rel = decodeURIComponent(urlPath);
      if (rel === '/' || rel === '') rel = '/index.html';
      const filePath = path.join(rootDir, rel);
      if (!filePath.startsWith(rootDir)) {
        res.writeHead(403);
        res.end('Forbidden');
        return;
      }
      fs.readFile(filePath, (err, data) => {
        if (err) {
          res.writeHead(404);
          res.end('Not found');
          return;
        }
        const ext = path.extname(filePath).toLowerCase();
        const headers = {
          'Content-Type': MIME_TYPES[ext] || 'application/octet-stream',
          'Cache-Control': 'no-store',
        };
        if (crossOriginIsolated) {
          headers['Cross-Origin-Opener-Policy'] = 'same-origin';
          headers['Cross-Origin-Embedder-Policy'] = 'require-corp';
        }
        res.writeHead(200, headers);
        res.end(data);
      });
    });
    server.on('error', reject);
    server.listen(port, '127.0.0.1', () => resolve(server));
  });
}

function startFlutterWebDebugServer(port) {
  return new Promise((resolve, reject) => {
    const proc = spawn(
      'flutter',
      [
        'run',
        '-d',
        'web-server',
        '--web-hostname=127.0.0.1',
        `--web-port=${port}`,
        '-t',
        'lib/main.dart',
      ],
      { cwd: APP_DIR, stdio: ['pipe', 'pipe', 'pipe'] },
    );
    let settled = false;
    let combined = '';
    const onData = (chunk) => {
      const text = chunk.toString();
      combined += text;
      if (!settled && text.includes('is being served at')) {
        settled = true;
        resolve(proc);
      }
    };
    proc.stdout.on('data', onData);
    proc.stderr.on('data', onData);
    proc.on('exit', (code) => {
      if (!settled) {
        settled = true;
        reject(new Error(`flutter web-server exited early (${code}):\n${combined}`));
      }
    });
    setTimeout(() => {
      if (!settled) {
        settled = true;
        proc.kill('SIGTERM');
        reject(new Error(`Timed out waiting for flutter web-server:\n${combined}`));
      }
    }, 180_000);
  });
}

// CanvasKit and skwasm builds live side by side, so either can be run again
// with --skip-build.
function webBuildDir(wasm) {
  return path.join(APP_DIR, 'build', wasm ? 'web_skwasm' : 'web_canvaskit');
}

function buildFlutterWeb({ wasm }) {
  const args = ['build', 'web', '--profile', '-t', 'lib/main.dart', `--output=${webBuildDir(wasm)}`];
  if (wasm) args.push('--wasm');
  console.log(`[build] flutter ${args.join(' ')}`);
  const res = spawnSync('flutter', args, {
    cwd: APP_DIR,
    stdio: 'inherit',
  });
  if (res.status !== 0) {
    throw new Error(`flutter ${args.join(' ')} failed with exit code ${res.status}`);
  }
}

class CdpClient {
  constructor(wsUrl) {
    this.wsUrl = wsUrl;
    this.ws = null;
    this.nextId = 1;
    this.pending = new Map();
    this.listeners = new Map();
  }

  async connect() {
    this.ws = new WebSocket(this.wsUrl);
    await new Promise((resolve, reject) => {
      this.ws.addEventListener('open', resolve, { once: true });
      this.ws.addEventListener('error', (e) => reject(new Error(`CDP WS error: ${e.message || e}`)), { once: true });
    });
    this.ws.addEventListener('message', (ev) => {
      const msg = JSON.parse(typeof ev.data === 'string' ? ev.data : ev.data.toString());
      if (msg.id !== undefined) {
        const entry = this.pending.get(msg.id);
        if (entry) {
          this.pending.delete(msg.id);
          if (msg.error) entry.reject(new Error(`CDP ${msg.error.code}: ${msg.error.message}`));
          else entry.resolve(msg.result);
        }
      } else if (msg.method) {
        const fns = this.listeners.get(msg.method);
        if (fns) {
          for (const fn of [...fns]) fn(msg.params, msg.sessionId);
        }
      }
    });
  }

  send(method, params = {}, sessionId = undefined) {
    const id = this.nextId++;
    return new Promise((resolve, reject) => {
      this.pending.set(id, { resolve, reject });
      this.ws.send(JSON.stringify({ id, method, params, sessionId }));
    });
  }

  on(event, fn) {
    if (!this.listeners.has(event)) this.listeners.set(event, new Set());
    this.listeners.get(event).add(fn);
  }

  off(event, fn) {
    this.listeners.get(event)?.delete(fn);
  }

  close() {
    try {
      this.ws?.close();
    } catch (_) {}
  }
}

async function launchChrome(cdpPort, { headless = false, pixelRatio = 2, vsync = false } = {}) {
  const userDataDir = fs.mkdtempSync(path.join(os.tmpdir(), 'flut5-bench-chrome-'));
  const args = [
    `--user-data-dir=${userDataDir}`,
    `--remote-debugging-port=${cdpPort}`,
    '--window-size=1280,800',
    `--force-device-scale-factor=${pixelRatio}`,
    // Without a cap in the sketch, frames follow one another as fast as they
    // can. A sketch held at 60 fps has to be timed on a display's clock: the
    // browser would fill the gaps with frames of its own and hold it up.
    ...(vsync ? [] : ['--disable-frame-rate-limit', '--disable-gpu-vsync']),
    '--no-first-run',
    '--no-default-browser-check',
    '--disable-background-timer-throttling',
    '--disable-backgrounding-occluded-windows',
    '--disable-renderer-backgrounding',
    '--autoplay-policy=no-user-gesture-required',
    // Same GPU as a visible window (ANGLE on Metal here), without taking the
    // desktop's focus while a run is going.
    ...(headless
      ? ['--headless=new', '--enable-gpu', '--ignore-gpu-blocklist', ...(process.platform === 'darwin' ? ['--use-angle=metal'] : [])]
      : []),
    'about:blank',
  ];
  const proc = spawn(CHROME_BIN, args, { stdio: ['ignore', 'pipe', 'pipe'] });
  let target = null;
  for (let i = 0; i < 60; i++) {
    try {
      const res = await fetch(`http://127.0.0.1:${cdpPort}/json/list`);
      const list = await res.json();
      target = list.find((t) => t.type === 'page' && t.webSocketDebuggerUrl);
      if (target) break;
    } catch (_) {}
    await sleep(250);
  }
  if (!target) {
    proc.kill('SIGKILL');
    fs.rmSync(userDataDir, { recursive: true, force: true });
    throw new Error('Failed to connect to Chrome DevTools Protocol');
  }
  return { proc, userDataDir, wsUrl: target.webSocketDebuggerUrl };
}

/**
 * Runs in the page before anything else: hands out animation frames on the
 * clock of a display of [hertz], where the benchmark's browser otherwise
 * gives one as soon as the last is done.
 */
function paceAnimationFrames(hertz) {
  const interval = 1000 / hertz;
  const origin = performance.now();
  // Messages to oneself arrive at once; timers come late by a millisecond or
  // more, and the browser's own frames by up to a whole one.
  const self = new MessageChannel();
  const wake = () => self.port2.postMessage(null);
  let waiting = new Map();
  let lastId = 0;
  let due = null;
  self.port1.onmessage = () => {
    const now = performance.now();
    if (now < due) {
      wake();
      return;
    }
    due = null;
    const callbacks = waiting;
    waiting = new Map();
    const frameTime = origin + Math.floor((now - origin) / interval) * interval;
    for (const callback of callbacks.values()) callback(frameTime);
  };
  window.requestAnimationFrame = (callback) => {
    waiting.set(++lastId, callback);
    if (due === null) {
      const now = performance.now();
      due = origin + (Math.floor((now - origin) / interval) + 1) * interval;
      if (due - now > 6) setTimeout(wake, due - now - 5);
      else wake();
    }
    return lastId;
  };
  window.cancelAnimationFrame = (id) => waiting.delete(id);
}

async function killChrome({ proc, userDataDir }) {
  try { proc.kill('SIGTERM'); } catch (_) {}
  await sleep(300);
  try { proc.kill('SIGKILL'); } catch (_) {}
  fs.rmSync(userDataDir, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
}

function metricsArrayToMap(metrics) {
  const out = {};
  for (const m of metrics || []) out[m.name] = m.value;
  return out;
}

function summarizeCpuProfile(profile, topN = 25) {
  if (!profile || !profile.nodes || !profile.samples) return null;
  const nodeMap = new Map();
  const parentMap = new Map();
  for (const node of profile.nodes) {
    nodeMap.set(node.id, node);
    if (node.children) {
      for (const childId of node.children) parentMap.set(childId, node.id);
    }
  }
  const selfUs = new Map();
  const totalUs = new Map();
  let totalProfileUs = 0;
  const samples = profile.samples;
  const deltas = profile.timeDeltas || [];
  for (let i = 0; i < samples.length; i++) {
    const dt = deltas[i] || 0;
    if (dt <= 0) continue;
    totalProfileUs += dt;
    const leafId = samples[i];
    selfUs.set(leafId, (selfUs.get(leafId) || 0) + dt);
    const seen = new Set();
    let cur = leafId;
    while (cur !== undefined && !seen.has(cur)) {
      seen.add(cur);
      totalUs.set(cur, (totalUs.get(cur) || 0) + dt);
      cur = parentMap.get(cur);
    }
  }

  function classify(fnName, url) {
    const u = url || '';
    const f = fnName || '';
    if (f === '(idle)' || f === '(program)') return 'browser_idle_or_program';
    if (f === '(garbage collector)') return 'gc';
    if (u.includes('canvaskit') || u.includes('skwasm') || u.endsWith('.wasm') || f.startsWith('wasm-function')) {
      return 'wasm_canvaskit_skwasm';
    }
    if (u.includes('packages/flut5/') || f.includes('Flut5') || f.includes('flut5')) return 'flut5';
    if (u.includes('packages/flut5_bench/') || u.includes('bench_main')) return 'bench_harness';
    if (u.includes('packages/flutter/') || u.includes('dart-sdk') || u.includes('dart_sdk')) return 'flutter_or_dart_sdk';
    return 'app_or_compiled_dart';
  }

  const byKey = new Map();
  const categorySelfUs = {};
  for (const [id, sUs] of selfUs.entries()) {
    const node = nodeMap.get(id);
    const cf = node?.callFrame || {};
    const fn = cf.functionName || '(anonymous)';
    const url = cf.url || '';
    const line = cf.lineNumber ?? -1;
    const cat = classify(fn, url);
    categorySelfUs[cat] = (categorySelfUs[cat] || 0) + sUs;
    const key = `${fn} @ ${url ? path.basename(url) : 'native'}:${line}`;
    const existing = byKey.get(key) || { function: fn, url: url ? path.basename(url) : '', line, category: cat, self_ms: 0, total_ms: 0 };
    existing.self_ms += sUs / 1000;
    byKey.set(key, existing);
  }
  for (const [id, tUs] of totalUs.entries()) {
    const node = nodeMap.get(id);
    const cf = node?.callFrame || {};
    const fn = cf.functionName || '(anonymous)';
    const url = cf.url || '';
    const line = cf.lineNumber ?? -1;
    const key = `${fn} @ ${url ? path.basename(url) : 'native'}:${line}`;
    const existing = byKey.get(key);
    if (existing) existing.total_ms = Math.max(existing.total_ms, tUs / 1000);
  }

  const totalMs = totalProfileUs / 1000;
  const activeUs = totalProfileUs - (categorySelfUs.browser_idle_or_program || 0);
  const topSelf = [...byKey.values()]
    .filter((x) => x.function !== '(idle)' && x.function !== '(program)')
    .sort((a, b) => b.self_ms - a.self_ms)
    .slice(0, topN)
    .map((x) => ({
      function: x.function,
      url: x.url,
      line: x.line,
      category: x.category,
      self_ms: Number(x.self_ms.toFixed(2)),
      self_pct_active: activeUs > 0 ? Number(((x.self_ms * 1000 / activeUs) * 100).toFixed(2)) : 0,
      total_ms: Number(x.total_ms.toFixed(2)),
    }));

  const categories = {};
  for (const [k, v] of Object.entries(categorySelfUs)) {
    categories[k] = {
      self_ms: Number((v / 1000).toFixed(2)),
      pct_total: totalProfileUs > 0 ? Number(((v / totalProfileUs) * 100).toFixed(2)) : 0,
      pct_active: k !== 'browser_idle_or_program' && activeUs > 0 ? Number(((v / activeUs) * 100).toFixed(2)) : 0,
    };
  }
  return {
    total_profile_ms: Number(totalMs.toFixed(2)),
    active_cpu_ms: Number((activeUs / 1000).toFixed(2)),
    categories,
    top_self: topSelf,
  };
}

async function runScenarioInChrome(cdp, { baseUrl, scenarioId, action, opts, backendTag, isDebug, isWasm }) {
  const params = new URLSearchParams();
  params.set('mode', action === 'reference' || action === 'diff' ? 'reference' : 'bench');
  params.set('scenario', scenarioId);
  if (opts.warmup != null) params.set('warmup', String(opts.warmup));
  if (opts.measured != null) params.set('measured', String(opts.measured));
  if (opts.minMeasured != null) params.set('minMeasured', String(opts.minMeasured));
  for (const [key, value] of Object.entries(opts.params)) params.set(key, value);
  if (action === 'reference' || action === 'diff') {
    params.set('refFrames', String(opts.refFrames));
    if (isWasm) params.set('capture', 'cdp');
  }
  const url = `${baseUrl}/?${params.toString()}`;

  let startMetrics = null;
  let endMetrics = null;
  let tracingActive = false;
  let profilerActive = false;
  let cpuProfile = null;
  const gcEvents = [];
  let benchResult = null;
  const refChunks = new Map();
  const completedRefs = new Map();
  const consoleErrors = [];

  const onTraceData = (p) => {
    for (const ev of p.value || []) {
      if (ev.ph === 'X' && (ev.name === 'MinorGC' || ev.name === 'MajorGC')) gcEvents.push(ev);
    }
  };
  let traceCompleteResolve = null;
  const onTraceComplete = () => {
    traceCompleteResolve?.();
  };

  let doneResolve;
  let doneReject;
  const donePromise = new Promise((res, rej) => {
    doneResolve = res;
    doneReject = rej;
  });

  const onConsole = async (p) => {
    const text = (p.args || [])
      .map((a) => (a.value !== undefined ? String(a.value) : a.description || ''))
      .join(' ');
    if (p.type === 'error') consoleErrors.push(text);
    if (text.startsWith('BENCH_ERROR:')) {
      consoleErrors.push(text);
      return;
    }
    if (text.startsWith('BENCH_MEASURE_START:')) {
      try {
        const m = await cdp.send('Performance.getMetrics');
        startMetrics = metricsArrayToMap(m.metrics);
        await cdp.send('Tracing.start', {
          transferMode: 'ReportEvents',
          traceConfig: { includedCategories: ['v8', 'devtools.timeline'], excludedCategories: ['*'] },
        });
        tracingActive = true;
        if (action === 'profile') {
          await cdp.send('Profiler.start');
          profilerActive = true;
        }
      } catch (e) {
        consoleErrors.push(`CDP start hook failed: ${e.message}`);
      }
      return;
    }
    if (text.startsWith('BENCH_MEASURE_END:')) {
      try {
        const m = await cdp.send('Performance.getMetrics');
        endMetrics = metricsArrayToMap(m.metrics);
        if (profilerActive) {
          profilerActive = false;
          const profRes = await cdp.send('Profiler.stop');
          cpuProfile = profRes.profile;
        }
        if (tracingActive) {
          tracingActive = false;
          const waitTrace = new Promise((r) => {
            traceCompleteResolve = r;
          });
          await cdp.send('Tracing.end');
          await Promise.race([waitTrace, sleep(3000)]);
        }
      } catch (e) {
        consoleErrors.push(`CDP end hook failed: ${e.message}`);
      }
      return;
    }
    if (text.startsWith('BENCH_JSON:')) {
      benchResult = JSON.parse(text.slice('BENCH_JSON:'.length));
      return;
    }
    if (text.startsWith('BENCH_REF_START:')) {
      const [, name, pw, ph, byteLen] = text.split(':');
      refChunks.set(name, { pw: Number(pw), ph: Number(ph), byteLen: Number(byteLen), chunks: [] });
      return;
    }
    if (text.startsWith('BENCH_REF_CHUNK:')) {
      const rest = text.slice('BENCH_REF_CHUNK:'.length);
      const colon = rest.indexOf(':');
      const name = rest.slice(0, colon);
      const chunk = rest.slice(colon + 1);
      refChunks.get(name)?.chunks.push(chunk);
      return;
    }
    if (text.startsWith('BENCH_REF_END:')) {
      const name = text.slice('BENCH_REF_END:'.length);
      const entry = refChunks.get(name);
      if (entry) {
        const buf = Buffer.from(entry.chunks.join(''), 'base64');
        completedRefs.set(name, { pw: entry.pw, ph: entry.ph, buf });
        refChunks.delete(name);
      }
      return;
    }
    if (text.startsWith('BENCH_CDP_SCREENSHOT:')) {
      const [, name, xStr, yStr, wStr, hStr] = text.split(':');
      const x = Number(xStr);
      const y = Number(yStr);
      const w = Number(wStr);
      const h = Number(hStr);
      try {
        if (scenarioId === 'transparent_bg_2000') {
          await cdp.send('Emulation.setDefaultBackgroundColorOverride', {
            color: { r: 0, g: 0, b: 0, a: 0 },
          });
        } else {
          await cdp.send('Emulation.setDefaultBackgroundColorOverride');
        }
        let shot = await cdp.send('Page.captureScreenshot', {
          format: 'png',
          fromSurface: true,
          clip: { x, y, width: w, height: h, scale: 1 },
        });
        let buf = Buffer.from(shot.data, 'base64');
        let meta = decodePng(buf);
        if (meta.width === Math.round(w) && meta.height === Math.round(h)) {
          shot = await cdp.send('Page.captureScreenshot', {
            format: 'png',
            fromSurface: true,
            clip: { x, y, width: w, height: h, scale: 2 },
          });
          buf = Buffer.from(shot.data, 'base64');
          meta = decodePng(buf);
        }
        completedRefs.set(name, { pw: meta.width, ph: meta.height, buf });
      } catch (e) {
        consoleErrors.push(`CDP screenshot failed for ${name}: ${e.message}`);
      }
      return;
    }
    if (text.trim() === 'BENCH_ALL_DONE') {
      doneResolve();
    }
  };

  let oomTriggered = false;
  const onException = (p, sessionId) => {
    const desc = p.exceptionDetails?.exception?.description || p.exceptionDetails?.text || 'uncaught exception';
    if (sessionId) {
      // skwasm's render worker: once it has thrown, nothing is drawn anymore,
      // and the page never hears of it.
      if (consoleErrors.length < 20) consoleErrors.push(`WORKER_EXCEPTION: ${desc.split('\n')[0]}`);
      return;
    }
    if (!oomTriggered && (desc.includes('memory access out of bounds') || desc.includes('Out of memory'))) {
      oomTriggered = true;
      consoleErrors.push(`PAGE_EXCEPTION: ${desc}`);
      doneReject(new WasmOomError(desc.split('\n')[0]));
      return;
    }
    if (consoleErrors.length < 20) consoleErrors.push(`PAGE_EXCEPTION: ${desc}`);
  };

  cdp.on('Runtime.consoleAPICalled', onConsole);
  cdp.on('Runtime.exceptionThrown', onException);
  cdp.on('Tracing.dataCollected', onTraceData);
  cdp.on('Tracing.tracingComplete', onTraceComplete);

  const timeoutMs = isDebug ? 300_000 : (action === 'reference' || action === 'diff' ? 90_000 : 45_000);
  const timer = setTimeout(() => {
    doneReject(new Error(`Timeout (${timeoutMs}ms) running ${scenarioId} (${action}); errors: ${consoleErrors.join('; ')}`));
  }, timeoutMs);

  try {
    await cdp.send('Page.navigate', { url });
    await donePromise;
    // Let any in-flight async stop hooks finish.
    await sleep(150);

    // Probe browser WebGL / crossOriginIsolated status.
    let browserEnv = null;
    try {
      const evalRes = await cdp.send('Runtime.evaluate', {
        returnByValue: true,
        expression: `(() => {
          const c = document.createElement('canvas');
          const gl = c.getContext('webgl2') || c.getContext('webgl');
          let renderer = 'none';
          if (gl) {
            const ext = gl.getExtension('WEBGL_debug_renderer_info');
            renderer = ext ? gl.getParameter(ext.UNMASKED_RENDERER_WEBGL) : gl.getParameter(gl.RENDERER);
          }
          return {
            userAgent: navigator.userAgent,
            dpr: window.devicePixelRatio,
            innerWidth: window.innerWidth,
            innerHeight: window.innerHeight,
            crossOriginIsolated: Boolean(self.crossOriginIsolated),
            webglRenderer: String(renderer),
          };
        })()`,
      });
      browserEnv = evalRes.result?.value || null;
    } catch (_) {}

    if (action === 'reference' || action === 'diff') {
      const images = new Map([...completedRefs].map(([name, { buf }]) => [name, buf]));
      const outputs = saveOrCompareImages(images, backendTag, opts);
      return { scenario: scenarioId, browserEnv, outputs, consoleErrors };
    }

    // Aggregate GC + heap metrics.
    let gcMajor = 0;
    let gcMinor = 0;
    let gcTotalUs = 0;
    let gcMaxUs = 0;
    gcEvents.sort((a, b) => a.ts - b.ts);
    for (const ev of gcEvents) {
      const dur = ev.dur || 0;
      gcTotalUs += dur;
      gcMaxUs = Math.max(gcMaxUs, dur);
      if (ev.name === 'MinorGC') gcMinor++;
      else gcMajor++;
    }
    const measuredFrames = benchResult?.frames?.measured || 0;
    const heapStart = startMetrics?.JSHeapUsedSize ?? null;
    const heapEnd = endMetrics?.JSHeapUsedSize ?? null;
    const heapTotalEnd = endMetrics?.JSHeapTotalSize ?? null;
    const heapDelta = (heapStart != null && heapEnd != null) ? heapEnd - heapStart : null;
    // Bytes allocated over the window: what the heap grew by between one
    // collection and the next, since each event reports its size around it.
    let allocated = null;
    if (heapStart != null && heapEnd != null) {
      allocated = 0;
      let prev = heapStart;
      for (const ev of gcEvents) {
        const before = ev.args?.usedHeapSizeBefore;
        const after = ev.args?.usedHeapSizeAfter;
        if (before == null || after == null) continue;
        allocated += Math.max(0, before - prev);
        prev = after;
      }
      allocated += Math.max(0, heapEnd - prev);
    }
    const memory = {
      js_heap_used_start_bytes: heapStart,
      js_heap_used_end_bytes: heapEnd,
      js_heap_total_end_bytes: heapTotalEnd,
      js_heap_delta_bytes: heapDelta,
      js_heap_delta_per_frame_bytes: (heapDelta != null && measuredFrames > 0) ? Math.round(heapDelta / measuredFrames) : null,
      gc_count: gcEvents.length,
      gc_major_count: gcMajor,
      gc_minor_count: gcMinor,
      gc_total_ms: Number((gcTotalUs / 1000).toFixed(3)),
      gc_max_pause_ms: Number((gcMaxUs / 1000).toFixed(3)),
      js_allocated_bytes: allocated,
      js_allocated_per_frame_bytes: allocated != null && measuredFrames > 0 ? Math.round(allocated / measuredFrames) : null,
      script_duration_s: (startMetrics?.ScriptDuration != null && endMetrics?.ScriptDuration != null)
        ? Number((endMetrics.ScriptDuration - startMetrics.ScriptDuration).toFixed(4))
        : null,
      task_duration_s: (startMetrics?.TaskDuration != null && endMetrics?.TaskDuration != null)
        ? Number((endMetrics.TaskDuration - startMetrics.TaskDuration).toFixed(4))
        : null,
    };

    if (benchResult) {
      benchResult.memory_gc = memory;
      benchResult.browser = browserEnv;
      if (consoleErrors.length > 0) benchResult.console_errors = consoleErrors;
    }

    const profileSummary = cpuProfile ? summarizeCpuProfile(cpuProfile) : null;
    return { benchResult, profileSummary, cpuProfile, browserEnv, consoleErrors };
  } finally {
    clearTimeout(timer);
    cdp.off('Runtime.consoleAPICalled', onConsole);
    cdp.off('Runtime.exceptionThrown', onException);
    cdp.off('Tracing.dataCollected', onTraceData);
    cdp.off('Tracing.tracingComplete', onTraceComplete);
    // A page that hangs never answers.
    const answered = (message) => Promise.race([cdp.send(message).catch(() => {}), sleep(2000)]);
    if (profilerActive) await answered('Profiler.stop');
    if (tracingActive) await answered('Tracing.end');
  }
}

/** Keeps captured images as references, or compares them with those kept. */
function saveOrCompareImages(images, backendTag, opts) {
  const refDir = opts.refDir || path.join(__dirname, 'references', backendTag);
  fs.mkdirSync(refDir, { recursive: true });
  const outputs = {};
  for (const [name, png] of images) {
    const refPath = path.join(refDir, `${name}.png`);
    if (opts.action === 'reference') {
      fs.writeFileSync(refPath, png);
      outputs[name] = { bytes: png.length, path: path.relative(REPO_ROOT, refPath) };
      continue;
    }
    const against = opts.againstExact ? refPath.replace('_live', '_exact') : refPath;
    if (!fs.existsSync(against)) {
      throw new Error(`Missing baseline reference image: ${against}`);
    }
    outputs[name] = diffPngBuffers(png, fs.readFileSync(against));
    if (opts.diffDir && outputs[name].differing_pixels > 0) {
      fs.mkdirSync(opts.diffDir, { recursive: true });
      fs.writeFileSync(path.join(opts.diffDir, `${name}.png`), png);
    }
  }
  return outputs;
}

function logImages(outputs, opts) {
  for (const [name, v] of Object.entries(outputs)) {
    if (opts.action === 'reference') {
      console.log(`  captured ${name} (${v.bytes} bytes)`);
    } else {
      console.log(`  diff ${name}: differing_pixels=${v.differing_pixels} max_diff=${v.max_channel_diff}/255 mae=${v.mean_abs_error} psnr=${v.psnr_db ?? 'inf'}`);
    }
  }
}

/** The run in the middle, with every run's throughput beside it. */
function medianRun(runs) {
  const sorted = [...runs].sort((a, b) => a.fps.avg_fps - b.fps.avg_fps);
  const median = sorted[(sorted.length - 1) >> 1];
  if (runs.length > 1) median.fps.runs = runs.map((run) => run.fps.avg_fps);
  return median;
}

function scenariosFor(opts) {
  if (opts.scenarios) return opts.scenarios;
  const scenes = [
    ...ALL_SCENARIOS, ...FEATURE_SCENARIOS, ...WORKLOAD_SCENARIOS, ...TEXT_SCENARIOS, ...COMBINED_SCENARIOS,
    ...CALCULATION_SCENARIOS, ...ENGINE_SCENARIOS, ...FIGURE_SCENARIOS, ...SURFACE_SCENARIOS, ...PHYSICS_SCENARIOS,
    ...TRAIL_SCENARIOS,
  ];
  const comparesPixels = opts.action === 'reference' || opts.action === 'diff';
  return comparesPixels ? [...scenes, ...FIDELITY_SCENARIOS] : scenes;
}

async function runWebMode(mode, opts) {
  const isDebug = mode === 'web_debug';
  const isWasm = mode === 'web_profile_skwasm';
  const backendTag = isWasm ? 'web_skwasm' : 'web_canvaskit';
  const comparesPixels = opts.action === 'reference' || opts.action === 'diff';
  const scenarios = scenariosFor(opts);

  const webPort = await getFreePort();
  let debugProc = null;
  let staticServer = null;
  let chrome = null;
  let cdp = null;

  try {
    if (isDebug) {
      console.log(`[${mode}] starting flutter web-server on 127.0.0.1:${webPort}...`);
      debugProc = await startFlutterWebDebugServer(webPort);
    } else {
      if (!opts.skipBuild) {
        buildFlutterWeb({ wasm: isWasm });
      }
      const webDir = webBuildDir(isWasm);
      const useCoi = isWasm && !opts.noCoi;
      staticServer = await startStaticServer(webDir, webPort, { crossOriginIsolated: useCoi });
      console.log(`[${mode}] serving ${webDir} on 127.0.0.1:${webPort} (COOP/COEP=${useCoi})`);
    }

    const closeBrowser = async () => {
      cdp?.close();
      cdp = null;
      if (!chrome) return;
      await killChrome(chrome);
      chrome = null;
    };
    const openBrowser = async () => {
      await closeBrowser();
      chrome = await launchChrome(await getFreePort(), { headless: opts.headless, pixelRatio: opts.pixelRatio, vsync: opts.vsync });
      cdp = new CdpClient(chrome.wsUrl);
      await cdp.connect();
      await cdp.send('Page.enable');
      await cdp.send('Runtime.enable');
      await cdp.send('Performance.enable');
      if (opts.displayHz) {
        await cdp.send('Page.addScriptToEvaluateOnNewDocument', {
          source: `(${paceAnimationFrames})(${opts.displayHz})`,
        });
      }
      cdp.on('Target.attachedToTarget', ({ sessionId }) => {
        cdp.send('Runtime.enable', {}, sessionId).catch(() => {});
      });
      await cdp.send('Target.setAutoAttach', { autoAttach: true, waitForDebuggerOnStart: false, flatten: true });
      if (opts.action === 'profile') {
        await cdp.send('Profiler.enable');
        await cdp.send('Profiler.setSamplingInterval', { interval: 200 });
      }
    };
    await openBrowser();

    const baseUrl = `http://127.0.0.1:${webPort}`;
    const results = {};
    const profileSummaries = {};
    let browserInfo = null;

    const repeats = opts.action === 'bench' ? opts.repeat : 1;
    const runsOf = {};
    let browserIsFresh = true;
    for (const scenarioId of scenarios.flatMap((id) => Array(repeats).fill(id))) {
      // skwasm rasterizes in a worker that may still be busy with the last
      // scene, and a failed scene can leave the GPU process that way.
      if (!browserIsFresh && !comparesPixels) await openBrowser();
      browserIsFresh = !isWasm;
      console.log(`[${mode}:${opts.action}] running ${scenarioId}...`);
      let res;
      let oomNote = null;
      try {
        res = await runScenarioInChrome(cdp, {
          baseUrl,
          scenarioId,
          action: opts.action,
          opts,
          backendTag,
          isDebug,
          isWasm,
        });
      } catch (err) {
        if (err instanceof WasmOomError && (opts.action === 'bench' || opts.action === 'profile')) {
          console.warn(`  [OOM] ${mode} ${scenarioId} crashed on full run: ${err.message}`);
          console.warn(`  [OOM] retrying ${scenarioId} with short window (warmup=5, measured=15, minMeasured=5)...`);
          oomNote = err.message;
          await cdp.send('Page.navigate', { url: 'about:blank' });
          await sleep(300);
          try {
            res = await runScenarioInChrome(cdp, {
              baseUrl,
              scenarioId,
              action: opts.action,
              opts: { ...opts, warmup: 5, measured: 15, minMeasured: 5 },
              backendTag,
              isDebug,
              isWasm,
            });
          } catch (shortErr) {
            console.warn(`  [OOM] short window also crashed: ${shortErr.message}`);
            results[scenarioId] = {
              scenario: scenarioId,
              status: 'oom_crash',
              baseline_oom_on_full_run: true,
              oom_error: oomNote,
              short_window_error: shortErr.message,
            };
            await cdp.send('Page.navigate', { url: 'about:blank' });
            await sleep(300);
            continue;
          }
        } else {
          // A scene that breaks must not hide the ones after it.
          console.error(`  FAILED ${scenarioId}: ${err.message.slice(0, 400)}`);
          results[scenarioId] ??= { scenario: scenarioId, status: 'failed', error: err.message.slice(0, 2000) };
          await openBrowser();
          browserIsFresh = true;
          continue;
        }
      }
      if (res.browserEnv && !browserInfo) {
        browserInfo = res.browserEnv;
        console.log(`[${mode}] browser: ${browserInfo.webglRenderer} | DPR=${browserInfo.dpr} | COI=${browserInfo.crossOriginIsolated}`);
      }
      if (opts.action === 'reference' || opts.action === 'diff') {
        results[scenarioId] = res.outputs;
        for (const error of new Set(res.consoleErrors)) console.warn(`  [page] ${error.slice(0, 300)}`);
        logImages(res.outputs, opts);
      } else {
        if (oomNote && res.benchResult) {
          res.benchResult.baseline_oom_on_full_run = true;
          res.benchResult.oom_error = oomNote;
        }
        results[scenarioId] = res.benchResult;
        const r = res.benchResult;
        if (r && repeats > 1) {
          const runs = (runsOf[scenarioId] ||= []);
          runs.push(r);
          results[scenarioId] = medianRun(runs);
        }
        if (r) {
          console.log(
            `  fps=${r.fps.avg_fps} (theo=${r.fps.theoretical_fps}${r.fps.ui_fps === undefined ? '' : ` ui=${r.fps.ui_fps}`}) ` +
            `build=${r.timings_ms.build.avg}/${r.timings_ms.build.p95}ms ` +
            `raster=${r.timings_ms.raster.avg}/${r.timings_ms.raster.p95}ms ` +
            `draw=${r.timings_ms.draw.avg}ms ` +
            `draws=${r.draw_calls.total_draw_calls} items=${r.draw_calls.queue_items} ` +
            `gc=${r.memory_gc.gc_count}(${r.memory_gc.gc_total_ms}ms) alloc=${((r.memory_gc.js_allocated_per_frame_bytes || 0) / 1024).toFixed(0)}KB/f` +
            (oomNote ? ' [SHORT_WINDOW_AFTER_OOM]' : '') +
            (res.consoleErrors.some((e) => e.startsWith('WORKER_EXCEPTION')) ? ' [RENDER_WORKER_CRASHED]' : ''),
          );
          // Validate expected build mode flags.
          if (isDebug && !r.env.kDebugMode) {
            throw new Error(`Expected kDebugMode=true for web_debug, got false`);
          }
          if (!isDebug && r.env.kDebugMode) {
            throw new Error(`Expected kDebugMode=false for ${mode}, got true`);
          }
          if (isWasm && !r.env.kIsWasm) {
            throw new Error(`Expected kIsWasm=true for web_profile_skwasm, got false`);
          }
        }
        if (opts.action === 'profile' && res.cpuProfile && opts.profileDir) {
          fs.mkdirSync(opts.profileDir, { recursive: true });
          fs.writeFileSync(path.join(opts.profileDir, `${mode}.${scenarioId}.cpuprofile`), JSON.stringify(res.cpuProfile));
        }
        if (opts.action === 'profile' && res.profileSummary) {
          profileSummaries[scenarioId] = {
            fps: r?.fps,
            timings_ms: r?.timings_ms,
            draw_calls: r?.draw_calls,
            memory_gc: r?.memory_gc,
            ...(oomNote ? { baseline_oom_on_full_run: true, oom_error: oomNote } : {}),
            cpu_profile: res.profileSummary,
          };
          const top3 = res.profileSummary.top_self.slice(0, 3)
            .map((t) => `${t.function}(${t.self_pct_active}%)`)
            .join(', ');
          console.log(`  top hotspots: ${top3}`);
        }
      }
      // Reset tab to about:blank between scenarios to force GC / clean isolate.
      await cdp.send('Page.navigate', { url: 'about:blank' });
      await sleep(200);
    }

    return { browser: browserInfo, results, profileSummaries };
  } finally {
    cdp?.close();
    if (chrome) await killChrome(chrome);
    if (staticServer) {
      await new Promise((r) => staticServer.close(r));
    }
    if (debugProc) {
      try { debugProc.stdin.write('q'); } catch (_) {}
      await sleep(400);
      try { debugProc.kill('SIGTERM'); } catch (_) {}
      await sleep(400);
      try { debugProc.kill('SIGKILL'); } catch (_) {}
    }
  }
}

function macosAppBinary() {
  return path.join(
    APP_DIR,
    'build/macos/Build/Products/Profile/flut5_bench.app/Contents/MacOS/flut5_bench',
  );
}

function buildMacosApp() {
  const project = path.join(APP_DIR, 'macos');
  const flutter = (cwd, ...args) => {
    const result = spawnSync('flutter', args, { cwd, stdio: 'inherit' });
    if (result.status !== 0) throw new Error(`flutter ${args[0]} failed (${result.status})`);
  };
  if (!fs.existsSync(project)) {
    // Made elsewhere, as only its platform folder is wanted.
    const temp = fs.mkdtempSync(path.join(os.tmpdir(), 'flut5-bench-app-'));
    flutter(temp, 'create', '--platforms=macos', '--no-pub', 'flut5_bench');
    fs.cpSync(path.join(temp, 'flut5_bench', 'macos'), project, { recursive: true });
    fs.rmSync(temp, { recursive: true, force: true });
  }
  const ours = path.join(__dirname, 'macos_runner');
  for (const file of fs.readdirSync(ours)) {
    const wanted = fs.readFileSync(path.join(ours, file));
    const target = path.join(project, 'Runner', file);
    // Xcode refuses to build again once the entitlements have been rewritten,
    // even with the same contents.
    if (fs.existsSync(target) && fs.readFileSync(target).equals(wanted)) continue;
    fs.writeFileSync(target, wanted);
  }
  flutter(APP_DIR, 'build', 'macos', '--profile', '-t', 'lib/main.dart');
}

/** Runs one scene in a fresh native app and returns the files it wrote. */
function runSceneInMacosApp(scenarioId, opts) {
  const comparesPixels = opts.action === 'reference' || opts.action === 'diff';
  const settings = new URLSearchParams({
    ...opts.params,
    mode: comparesPixels ? 'reference' : 'bench',
    scenario: scenarioId,
    refFrames: opts.refFrames,
  });
  if (opts.warmup != null) settings.set('warmup', opts.warmup);
  if (opts.measured != null) settings.set('measured', opts.measured);
  if (opts.minMeasured != null) settings.set('minMeasured', opts.minMeasured);
  const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'flut5-bench-native-'));
  return new Promise((resolve, reject) => {
    const app = spawn(macosAppBinary(), [], {
      env: { ...process.env, BENCH_SETTINGS: settings.toString(), BENCH_RESULTS: folder },
    });
    let output = '';
    app.stdout.on('data', (data) => (output += data));
    app.stderr.on('data', (data) => (output += data));
    const timer = setTimeout(() => app.kill('SIGKILL'), 120_000);
    app.on('exit', (code) => {
      clearTimeout(timer);
      const files = new Map(
        fs.readdirSync(folder).map((name) => [name, fs.readFileSync(path.join(folder, name))]),
      );
      fs.rmSync(folder, { recursive: true, force: true });
      if (code === 0 && files.size > 0) resolve(files);
      else reject(new Error(`the app ended with ${code}: ${output.slice(-1500)}`));
    });
  });
}

/**
 * macOS stops the frames of a window it takes for covered, for example while
 * the person at the screen changes spaces. Frames then come at a fraction of
 * the rate their build and raster times allow.
 */
function displayWasPaused(run) {
  const { avg_fps: measured, theoretical_fps: possible } = run.fps;
  return measured < 10 && measured < possible / 3;
}

async function runMacosMode(opts) {
  if (!opts.skipBuild) buildMacosApp();
  const comparesPixels = opts.action === 'reference' || opts.action === 'diff';
  const results = {};
  for (const scenarioId of scenariosFor(opts)) {
    console.log(`[macos_profile:${opts.action}] running ${scenarioId}...`);
    try {
      if (comparesPixels) {
        const images = new Map();
        for (const [file, png] of await runSceneInMacosApp(scenarioId, opts)) {
          images.set(path.basename(file, '.png'), png);
        }
        results[scenarioId] = saveOrCompareImages(images, 'macos', opts);
        logImages(results[scenarioId], opts);
        continue;
      }
      const runs = [];
      let pausedRuns = 0;
      while (runs.length < opts.repeat) {
        const files = await runSceneInMacosApp(scenarioId, opts);
        const r = JSON.parse(files.get(`${scenarioId}.json`));
        if (displayWasPaused(r) && pausedRuns++ < 3) {
          console.log(`  macOS paused the hidden window (${r.fps.avg_fps} fps), running again`);
          continue;
        }
        runs.push(r);
        console.log(
          `  fps=${r.fps.avg_fps} (theo=${r.fps.theoretical_fps}) ` +
          `build=${r.timings_ms.build.avg}/${r.timings_ms.build.p95}ms ` +
          `raster=${r.timings_ms.raster.avg}/${r.timings_ms.raster.p95}ms ` +
          `draw=${r.timings_ms.draw.avg}ms draws=${r.draw_calls.total_draw_calls}`,
        );
      }
      results[scenarioId] = medianRun(runs);
    } catch (err) {
      console.error(`  FAILED ${scenarioId}: ${err.message.slice(0, 1500)}`);
      results[scenarioId] = { scenario: scenarioId, status: 'failed', error: err.message.slice(0, 2000) };
    }
  }
  return { results };
}

function mergeJsonOut(outPath, patchFn) {
  let data = {};
  if (fs.existsSync(outPath)) {
    try {
      data = JSON.parse(fs.readFileSync(outPath, 'utf8'));
    } catch (_) {
      data = {};
    }
  }
  patchFn(data);
  fs.mkdirSync(path.dirname(outPath), { recursive: true });
  fs.writeFileSync(outPath, `${JSON.stringify(data, null, 2)}\n`);
  console.log(`[saved] ${path.relative(REPO_ROOT, outPath)}`);
}

async function main() {
  const opts = parseArgs(process.argv.slice(2));
  const modes = opts.mode === 'all'
    ? (opts.action === 'reference' || opts.action === 'diff'
      ? ['web_profile_canvaskit', 'web_profile_skwasm']
      : ['web_debug', 'web_profile_canvaskit', 'web_profile_skwasm'])
    : [opts.mode];

  const meta = getGitInfo();
  if (opts.note) meta.note = opts.note;

  for (const mode of modes) {
    const out = mode === 'macos_profile' ? await runMacosMode(opts) : await runWebMode(mode, opts);

    if (opts.action === 'bench') {
      mergeJsonOut(opts.out, (doc) => {
        doc.meta = meta;
        doc.modes = doc.modes || {};
        const prev = doc.modes[mode]?.scenarios || {};
        doc.modes[mode] = {
          browser: out.browser,
          scenarios: opts.scenarios ? { ...prev, ...out.results } : out.results,
        };
      });
    } else if (opts.action === 'profile') {
      const profPath = opts.profileDir ? path.join(opts.profileDir, 'summary.json') : path.join(__dirname, 'profiles', 'summary.json');
      mergeJsonOut(profPath, (doc) => {
        doc.meta = meta;
        doc.modes = doc.modes || {};
        const prev = doc.modes[mode]?.scenarios || {};
        doc.modes[mode] = {
          browser: out.browser,
          scenarios: opts.scenarios ? { ...prev, ...out.profileSummaries } : out.profileSummaries,
        };
      });
    } else if (opts.action === 'diff') {
      const diffPath = path.join(__dirname, 'last_diff.json');
      mergeJsonOut(diffPath, (doc) => {
        doc.meta = meta;
        doc.modes = doc.modes || {};
        doc.modes[mode] = out.results;
      });
      let failed = false;
      for (const [scenarioId, map] of Object.entries(out.results)) {
        if (map.error) {
          console.error(`SCENE FAILURE in ${mode}/${scenarioId}`);
          failed = true;
          continue;
        }
        for (const [name, d] of Object.entries(map)) {
          // A live trail gives up some resolution on purpose.
          if (!name.includes('_live') && d.differing_pixels > 0) {
            console.error(`PIXEL DIFF FAILURE in ${mode}/${name}: ${d.differing_pixels} differing pixels (max ${d.max_channel_diff}/255)`);
            failed = true;
          }
        }
      }
      if (failed) process.exit(1);
    }
  }
}

// Exits by itself: a connection the browser left open would keep node waiting.
main().then(
  () => process.exit(0),
  (err) => {
    console.error(err);
    process.exit(1);
  },
);
