import { bindings, defineConfig } from "cf/config";

const name = "tower-worker-fetch-smoke";
export default defineConfig({
  worker: {
    name,
    compatibilityDate: "2026-09-02",
    workersDev: false,
    entrypoint: "build/index.js",
    env: { SELF: bindings.worker({ worker: name }) },
  },
});
