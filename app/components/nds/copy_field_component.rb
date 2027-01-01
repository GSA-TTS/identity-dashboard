# frozen_string_literal: true

module NDS
  # A read-only field with a visible label above it and a copy button. The button copies
  # `value` through the design system's `lg-clipboard-button` behavior and shows
  # "Copied" feedback, announced through a polite live region.
  class CopyFieldComponent < ViewComponent::Base
    attr_reader :id, :label, :value, :display_value, :hint, :multiline

    def initialize( # rubocop:disable Metrics/ParameterLists
      id:, label:, value:, display_value: value, hint: nil, multiline: false
    )
      @id = id
      @label = label
      @value = value
      @display_value = display_value
      @hint = hint
      @multiline = multiline
    end

    def hint_id
      "#{id}-hint" if hint.present?
    end
  end
end
