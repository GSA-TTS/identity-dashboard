# Be sure to restart your server when you modify this file.

# Version of your assets, change this if you want to expire all your assets.
Rails.application.config.assets.version = '1.0'

# Add additional assets to the asset load path
Rails.application.config.assets.paths.push(
  'node_modules/@18f/identity-design-system/dist/assets/img',
  'node_modules/@18f/identity-design-system/dist/assets/fonts',
  'node_modules/@18f/identity-design-system/dist/assets/js',
)

# The design system's compiled CSS references its icons and fonts relative to its own dist/
# directory; rewrite those to logical asset paths so Propshaft can resolve and digest them.
require Rails.root.join('lib/nds_design_system_image_urls')
Rails.application.config.assets.compilers.unshift(['text/css', NdsDesignSystemImageUrls])
