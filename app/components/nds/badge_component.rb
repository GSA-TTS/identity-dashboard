# frozen_string_literal: true

module NDS
  # NDS badge (`.badge`), a small status label.
  class BadgeComponent < ViewComponent::Base
    VARIANTS = %i[primary secondary tertiary success error warning info].freeze

    attr_reader :variant, :icon, :tag_options

    def initialize(variant: :tertiary, icon: nil, **tag_options)
      @variant = variant.to_sym
      @icon = icon
      @tag_options = tag_options
      raise ArgumentError, "unknown badge variant #{variant}" unless VARIANTS.include?(@variant)
    end

    def call
      tag.span(**tag_options.except(:class),
class: ['badge', "badge--#{variant}", *tag_options[:class]]) do
        safe_join([(render(NDS::IconComponent.new(icon:, size: 16)) if icon), content].compact)
      end
    end
  end
end
