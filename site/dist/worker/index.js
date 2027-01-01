// Proofpage status Worker entry: wraps the Blood wasm module with the blood-web worker_v2 adapter.
import { createWorker } from "./blood-worker.js";
import wasm from "./status.wasm";

const inner = createWorker(wasm, { envKeys: ["REPORT_TOKEN"] });

export default {
  fetch(request, env, ctx) {
    return inner.fetch(request, env, ctx);
  },
  scheduled(controller, env, ctx) {
    return inner.scheduled(controller, env, ctx);
  },
};
