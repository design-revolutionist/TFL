/** The only place the product name and colours live. */
export const brand = {
  name: 'TFL', shortName: 'TFL', slogan: { en: 'Your squad. Your league.', sw: 'Kikosi chako. Ligi yako.' },
  colors: { primary: '#102C45', secondary: '#D9B45C', accent: '#16845B', white: '#FFFFFF', grey: '#F3F5F7' },
  defaultLanguage: 'sw', languages: ['en', 'sw'], defaultCompetition: 'NBCPL',
} as const;
