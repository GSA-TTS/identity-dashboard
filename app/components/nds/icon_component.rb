# frozen_string_literal: true

module NDS
  # Renders icons from identity-design-system's NDS icon catalog
  # (dist/assets/img/nds-icons). The portal keeps no icon artwork of its own.
  #
  # Icons are inlined (instead of referenced through <use> or a CSS mask) so they paint with
  # the page and never need an inline `style` attribute, which the portal's CSP blocks.
  # Single-colour icons have their ink replaced with `currentColor` so they follow the text
  # colour in light and dark mode. Multicolour icons render as <img>.
  #
  # Decorative icons are `aria-hidden`; pass `label:` for an icon that carries meaning.
  class IconComponent < ViewComponent::Base
    ICON_ROOT = Rails.root.join(
      'node_modules/@18f/identity-design-system/dist/assets/img/nds-icons',
    ).freeze

    CATALOG = JSON.parse(ICON_ROOT.join('library/catalog.json').read)['icons']
      .index_by { |entry| entry['key'] }.freeze

    # Sprite symbols by id: [viewBox, fill, inner markup].
    SPRITE = ICON_ROOT.join('symbols.svg').read
      .scan(%r{<symbol\b([^>]*)>(.*?)</symbol>}m)
      .to_h do |attrs, inner|
        view_box = attrs[/\bviewBox="([^"]+)"/, 1]
        fill = attrs[/\bfill="([^"]+)"/, 1]
        [attrs[/\bid="([^"]+)"/, 1], [view_box, fill, inner].freeze]
      end.freeze

    # Names used in the portal that differ from the catalog keys.
    ALIASES = {
      add: :plus,
      check: :checkmark,
      content_copy: :copy,
      expand_more: :chevron_down,
      file_download: :download,
      launch: :external_link,
      loop: :refresh,
    }.freeze

    attr_reader :icon, :label, :size, :tag_options

    def initialize(icon:, size: 24, label: nil, **tag_options)
      symbol = icon.to_sym
      @icon = ALIASES.fetch(symbol, symbol)
      @size = size.to_i
      @label = label.presence
      @tag_options = tag_options
    end

    def call
      raise ArgumentError, "`#{icon}` is not in the design system icon catalog" unless entry
      raise ArgumentError, "`#{icon}` has no #{size}px variant" unless variant

      if variant['ink'].nil?
        tag.img(**img_options)
      elsif SPRITE.key?(asset)
        view_box, fill, markup = SPRITE[asset]
        tag.svg(**svg_options, viewBox: view_box, fill:) { helpers.raw(scope_ids(markup)) }
      else
        view_box, markup = self.class.inline_svg(asset, variant['ink'])
        tag.svg(**svg_options, viewBox: view_box) { helpers.raw(markup) }
      end
    end

    # [viewBox, inner markup] of a library SVG with its ink swapped for currentColor.
    def self.inline_svg(asset, ink)
      (@inline_svg ||= {})[[asset, ink]] ||= begin
        content = ICON_ROOT.join('library', "#{asset}.svg").read
        open_tag, inner = content.match(%r{(<svg\b[^>]*>)(.*)</svg>}im)&.captures ||
                          raise(ArgumentError, "Invalid SVG: #{asset}")
        [
          open_tag[/\bviewBox="([^"]+)"/, 1],
          inner.gsub(/(fill|stroke)="#{Regexp.escape(ink)}"/i, '\\1="currentColor"'),
        ].freeze
      end
    end

    private

    def entry
      CATALOG[icon.to_s.tr('_', '-')]
    end

    def variant
      @variant ||= entry['variants'].find do |candidate|
        candidate['size'] == size && candidate['background'] == 'light'
      end
    end

    def asset
      variant.fetch('asset')
    end

    # Sprite ids are made unique per instance so repeated icons never collide.
    def scope_ids(markup)
      return markup unless markup.include?('id="')

      prefix = "#{asset}-#{SecureRandom.hex(3)}-"
      markup.gsub(/\bid="([^"]+)"/) { %(id="#{prefix}#{::Regexp.last_match(1)}") }
        .gsub(/url\(#([^)]+)\)/) { "url(##{prefix}#{::Regexp.last_match(1)})" }
    end

    def svg_options
      tag_options.merge(
        class: helpers.class_names('usa-icon', tag_options[:class]),
        width: size,
        height: size,
        focusable: false,
        **a11y_options,
      )
    end

    def img_options
      tag_options.merge(
        src: helpers.asset_path("nds-icons/library/#{asset}.svg"),
        class: helpers.class_names('usa-icon', tag_options[:class]),
        width: size,
        height: size,
        alt: label.to_s,
      )
    end

    def a11y_options
      if label
        { role: 'img', 'aria-label': label }
      else
        { 'aria-hidden': true }
      end
    end
  end
end
