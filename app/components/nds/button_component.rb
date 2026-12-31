# frozen_string_literal: true

module NDS
  # NDS button (`.usa-button`) rendered as a link, a `button_to` form button, or a plain button.
  # Buttons are never rendered disabled: submit stays enabled and the form validates on submit.
  #
  #   render NDS::ButtonComponent.new(url: new_team_path, variant: :secondary).with_content('Add')
  #   render NDS::ButtonComponent.new(type: :submit).with_content('Save')
  class ButtonComponent < ViewComponent::Base
    VARIANTS = {
      primary: nil,
      secondary: 'usa-button--secondary',
      tertiary: 'usa-button--tertiary',
      quaternary: 'usa-button--quaternary',
      ghost: 'usa-button--ghost',
      destructive: 'usa-button--danger',
      inverse: 'usa-button--inverse',
      unstyled: 'usa-button--unstyled',
    }.freeze

    SIZES = { lg: nil, md: 'usa-button--md', sm: 'usa-button--sm' }.freeze

    attr_reader :url, :method, :icon, :icon_position, :size, :variant, :tag_options

    def initialize( # rubocop:disable Metrics/ParameterLists
      url: nil,
      method: nil,
      icon: nil,
      icon_position: :left,
      size: :lg,
      variant: :primary,
      **tag_options
    )
      @url = url
      @method = method
      @icon = icon
      @icon_position = icon_position.to_sym
      @size = size.to_sym
      @variant = variant.to_sym
      @tag_options = tag_options
    end

    def call
      action.call(**tag_options.except(:class), class: css_class) { safe_join(parts) }
    end

    private

    def css_class
      classes = ['usa-button', VARIANTS.fetch(variant), SIZES.fetch(size), *tag_options[:class]]
      classes << 'usa-button--icon-only' if icon_only?
      classes.compact
    end

    def icon_only?
      icon.present? && content.blank?
    end

    def parts
      return [content] unless icon

      icon_markup = render(NDS::IconComponent.new(icon:, size: 20))
      return [icon_markup] if icon_only?

      label = tag.span(content)
      icon_position == :right ? [label, icon_markup] : [icon_markup, label]
    end

    def action
      if url
        if method && method.to_sym != :get
          ->(**options, &block) { button_to(url, method:, **options, &block) }
        else
          ->(**options, &block) { link_to(url, **options, &block) }
        end
      else
        ->(**options, &block) { button_tag(**options, &block) }
      end
    end
  end
end
