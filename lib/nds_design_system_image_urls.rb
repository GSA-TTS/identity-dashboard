# frozen_string_literal: true

require 'propshaft/compiler'

# Propshaft compiler for the stylesheets compiled from identity-design-system's NDS sources.
#
# The design system's component styles reference its icons and fonts relative to its own
# dist/assets/css/nds/ output, e.g. `url("../../img/nds-icons/library/chevron-down.svg")` or
# `url("../../fonts/inter/InterVariable.woff2")`. The portal serves the bundles from /assets/,
# where those relative URLs resolve to the wrong place and 404, so icons (accordion chevrons,
# checkmarks, ...) and the Inter font would not render.
#
# The design system's dist/assets/{img,fonts} directories are on the asset load path (see
# config/initializers/assets.rb), so those files are available under logical paths such as
# nds-icons/... and inter/... . This compiler runs before Propshaft's CssAssetUrls and rewrites
# the URLs to those logical paths, which CssAssetUrls then resolves to the digested asset.
# No design-system files are copied into the app.
class NdsDesignSystemImageUrls < Propshaft::Compiler
  BUNDLES = %w[application.css print.css dark_mode.css].freeze
  URL_PATTERN = %r{url\(\s*(["']?)\.\./\.\./(?:img|fonts)/([^"'\s)]+)\1\s*\)}

  def compile(asset, input)
    return input unless BUNDLES.include?(asset.logical_path.to_s)

    input.gsub(URL_PATTERN) { %[url("/#{::Regexp.last_match(2)}")] }
  end

  # Lets a bundle's digest change when a referenced icon or font changes.
  def referenced_by(asset, references: Set.new)
    return references unless BUNDLES.include?(asset.logical_path.to_s)

    asset.content.scan(URL_PATTERN).map(&:last).each do |path|
      referenced_asset = load_path.find(path.sub(/[#?].*\z/, ''))
      references << referenced_asset if referenced_asset
    end

    references
  end
end
