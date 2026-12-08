import type { NextConfig } from "next";

// Static export: FastAPI (admin_ui.serve) serves ./out on 127.0.0.1, same origin as /api.
// Cache Components and Partial Prefetching are not supported with static exports.
const nextConfig: NextConfig = {
  output: "export",
  cacheComponents: false,
  partialPrefetching: false,
  images: { unoptimized: true },
  turbopack: {
    rules: {
      "*.css": {
        loaders: ["@tailwindcss/turbopack"],
        as: "*.css",
      },
    },
  },
};

export default nextConfig;
