// The visual layer's hook into Starlight. astro.config.mjs spreads this
// object into the Starlight config, so the theme can change the logo,
// stylesheets, fonts or replace whole components without touching site
// structure or content.
//
// Paths are relative to the project root.

/** @type {Partial<import('@astrojs/starlight/types').StarlightUserConfig>} */
export const theme = {
  logo: {
    // One full-colour file for both themes.
    src: './theme/assets/logo.png',
    // The logo has no wordmark, so the name stays beside it as text.
    replacesTitle: false,
  },
  favicon: '/favicon.png',
  customCss: [
    // Order matters: tokens first, then anything that uses them.
    './theme/tokens.css',
    './theme/base.css',
    './theme/status.css',
  ],
  // Replace Starlight's built-in components here, e.g.
  //   components: { Footer: './theme/components/Footer.astro' },
  // The full list: https://starlight.astro.build/reference/overrides/
  components: {
    Header: './theme/components/Header.astro',
  },
};
