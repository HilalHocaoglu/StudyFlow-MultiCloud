import { defineConfig } from "vite";

export default defineConfig({
  publicDir: "public",
  build: {
    sourcemap: false,
    outDir: "dist",
    emptyOutDir: true
  }
});
