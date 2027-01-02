import type { NextConfig } from 'next'

const nextConfig: NextConfig = {
  async redirects() {
    // Old iOS builds allow only their original host for login and API calls.
    // Keep those sessions, callbacks and existing signed media requests intact.
    return ['/', '/business', '/reports/share/:token', '/deliverables/share/:token'].map(source => ({
      source,
      has: [{ type: 'host' as const, value: 'cred\\.profixiq\\.com' }],
      missing: [{ type: 'header' as const, key: 'next-action' }],
      destination: 'https://credinspections.com' + source,
      permanent: false,
    }))
  },
  experimental: {
    serverActions: {
      bodySizeLimit: '32mb',
    },
  },
}

export default nextConfig
