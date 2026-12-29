import type { MetadataRoute } from 'next';
import { brand } from '../config/brand';

export default function manifest(): MetadataRoute.Manifest {
  return {
    name: brand.name, short_name: brand.shortName, start_url: '/', display: 'standalone',
    background_color: brand.colors.primary, theme_color: brand.colors.primary,
    icons: [192, 512].map((s) => ({ src: `/icon-${s}.png`, sizes: `${s}x${s}`, type: 'image/png' })),
  };
}
