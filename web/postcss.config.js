/**
 * PostCSS pipeline for the nexdev_vehkeys NUI bundle.
 * autoprefixer is mandatory: FiveM CEF is Chromium 103 and still wants the
 * -webkit- prefix for mask-image and a few gradient/clip-path edge cases.
 * Browser targets come from .browserslistrc ("chrome 103").
 */
export default {
  plugins: {
    tailwindcss: {},
    autoprefixer: {},
  },
};
