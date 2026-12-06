const { spawn } = require('child_process');
const path = require('path');
const ApiError = require('../../utils/ApiError');

const script = path.resolve(__dirname, '../../../python/chotu_agent/agent.py');
const ACTIONS = new Set([
  'add_items', 'remove_item', 'set_quantity', 'send_kot', 'generate_bill',
  'settle_cash', 'settle_payment', 'clear_draft', 'view_order',
]);

function enabled() {
  return process.env.CHOTU_AGENT_ENABLED !== 'false';
}

const HEALTH_TTL_MS = 30000;
const WORKER_IDLE_MS = process.env.NODE_ENV === 'test' ? 3000 : 30000;
const healthCache = new Map();
let activeWorker = null;
let workerExitHooked = false;

function unavailable() {
  return new ApiError(503, 'Chotu Python planner unavailable. Check CHOTU_PYTHON_BIN and Python 3.11+.', 'CHOTU_RUNTIME_UNAVAILABLE');
}

function getExecutable() {
  return process.env.CHOTU_PYTHON_BIN || (process.platform === 'win32' ? 'python' : 'python3');
}

function validOutput(output, health) {
  if (!output || typeof output !== 'object') return false;
  if (health) return output.available === true;
  return Array.isArray(output.actions) && !output.actions.some((action) => !ACTIONS.has(action));
}

function disposeWorker(worker, reason = null) {
  if (!worker) return;
  if (activeWorker === worker) activeWorker = null;
  if (worker.idleTimer) clearTimeout(worker.idleTimer);
  const err = reason || unavailable();
  for (const pending of worker.pending.values()) {
    clearTimeout(pending.timer);
    pending.reject(err);
  }
  worker.pending.clear();
  try {
    worker.child.kill();
  } catch (_) {}
}

function ensureWorker(executable) {
  if (activeWorker && activeWorker.executable === executable && !activeWorker.closed) {
    return activeWorker;
  }
  if (activeWorker) {
    disposeWorker(activeWorker);
  }
  const child = spawn(executable, [script, '--worker'], {
    shell: false,
    windowsHide: true,
    env: {
      PATH: process.env.PATH,
      SystemRoot: process.env.SystemRoot,
      WINDIR: process.env.WINDIR,
      PYTHONIOENCODING: 'utf-8',
    },
    stdio: ['pipe', 'pipe', 'pipe'],
  });
  child.unref();
  const worker = {
    executable,
    child,
    nextId: 1,
    buffer: '',
    pending: new Map(),
    idleTimer: null,
    closed: false,
  };
  const touchIdle = () => {
    if (worker.idleTimer) clearTimeout(worker.idleTimer);
    worker.idleTimer = setTimeout(() => {
      if (worker.pending.size === 0) disposeWorker(worker);
    }, WORKER_IDLE_MS);
    worker.idleTimer.unref();
  };
  worker.touchIdle = touchIdle;
  touchIdle();

  child.stdout.setEncoding('utf8');
  child.stdout.on('data', (chunk) => {
    worker.buffer += chunk;
    if (Buffer.byteLength(worker.buffer) > 262144) {
      disposeWorker(worker, unavailable());
      return;
    }
    let idx;
    while ((idx = worker.buffer.indexOf('\n')) >= 0) {
      const line = worker.buffer.slice(0, idx).trim();
      worker.buffer = worker.buffer.slice(idx + 1);
      if (!line) continue;
      let msg;
      try {
        msg = JSON.parse(line);
      } catch (_) {
        disposeWorker(worker, unavailable());
        return;
      }
      const entry = worker.pending.get(msg.id);
      if (!entry) continue;
      worker.pending.delete(msg.id);
      clearTimeout(entry.timer);
      touchIdle();
      if (!msg.ok || !validOutput(msg.data, entry.health)) {
        entry.reject(unavailable());
      } else {
        entry.resolve(msg.data);
      }
    }
  });
  child.stderr.on('data', () => {});
  const onFatal = () => {
    worker.closed = true;
    disposeWorker(worker, unavailable());
  };
  child.on('error', onFatal);
  child.stdin.on('error', onFatal);
  child.on('close', onFatal);

  if (!workerExitHooked) {
    workerExitHooked = true;
    process.once('exit', () => {
      if (activeWorker) {
        try { activeWorker.child.kill(); } catch (_) {}
      }
    });
  }
  activeWorker = worker;
  return worker;
}

function invoke(payload, health = false) {
  const executable = getExecutable();
  if (health) {
    const cached = healthCache.get(executable);
    if (cached && cached.expiresAt > Date.now()) {
      return Promise.resolve(cached.value);
    }
  }
  return new Promise((resolve, reject) => {
    const worker = ensureWorker(executable);
    const id = worker.nextId++;
    const timer = setTimeout(() => {
      worker.pending.delete(id);
      disposeWorker(worker, unavailable());
      reject(unavailable());
    }, 5000);
    worker.pending.set(id, {
      health,
      timer,
      resolve: (data) => {
        if (health) {
          healthCache.set(executable, { value: data, expiresAt: Date.now() + HEALTH_TTL_MS });
        }
        resolve(data);
      },
      reject,
    });
    worker.touchIdle();
    const requestLine = JSON.stringify(health ? { id, health: true } : { id, ...payload });
    try {
      worker.child.stdin.write(`${requestLine}\n`);
    } catch (_) {
      worker.pending.delete(id);
      clearTimeout(timer);
      disposeWorker(worker, unavailable());
      reject(unavailable());
    }
  });
}

module.exports = {
  enabled,
  async health() {
    if (!enabled()) return { enabled: false, available: false };
    try {
      return { enabled: true, ...(await invoke(null, true)) };
    } catch (_) {
      return { enabled: true, available: false };
    }
  },
  async plan(command, context) {
    if (!enabled()) throw new ApiError(503, 'Chotu automation agent is disabled.', 'CHOTU_AGENT_DISABLED');
    return invoke({ command, context });
  },
};
