import { brand } from '../config/brand';

export default function Home() {
  return (
    <main className="min-h-screen p-8 text-white" style={{ background: brand.colors.primary }}>
      <h1 className="text-4xl font-bold">{brand.name}</h1>
      <p>{brand.slogan.sw}</p>
      <p>Inajengwa / Under construction</p>
    </main>
  );
}
