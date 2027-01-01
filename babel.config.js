module.exports = (api) => {
  const isTestEnv = api.env('test');

  let targets;
  if (isTestEnv) {
    targets = 'current node';
  } else {
    targets = '> 1% or IE 11';
  }

  return {
    presets: [
      ['@babel/preset-env', { targets }],
    ],
    overrides: [
      {
        // Sealing and opening forms needs Web Crypto. A browser that has it already has everything
        // these polyfills would add. The syntax is still compiled for older browsers, so that the
        // pages can say that they need a newer one.
        exclude: /app\/javascript\/(hosted_forms\/|packs\/hosted_form_)/,
        plugins: [
          ['polyfill-corejs3', { method: 'usage-global', targets }],
          ['polyfill-regenerator', { method: 'usage-global' }],
        ],
      },
    ],
  };
};
