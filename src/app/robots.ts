import type { MetadataRoute } from 'next';

export default function robots(): MetadataRoute.Robots {
  return {
    rules: [
      {
        userAgent: '*',
        allow: '/',
        disallow: ['/dashboard', '/admin', '/settings', '/api', '/start', '/play', '/venues', '/join', '/tv'],
      },
    ],
    sitemap: 'https://pool-league-manager.com/sitemap.xml',
  };
}
