import type { Metadata } from 'next';
import { brand } from '../config/brand';
import './globals.css';

export const metadata: Metadata = { title: brand.name, description: brand.slogan.en };
export default function RootLayout({ children }: { children: React.ReactNode }) {
  return <html lang={brand.defaultLanguage}><body>{children}</body></html>;
}
