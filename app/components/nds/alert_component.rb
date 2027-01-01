# frozen_string_literal: true

module NDS
  # NDS alert (`.usa-alert`). Info alerts use role="status"; errors use role="alert".
  #
  #   render NDS::AlertComponent.new(type: :success).with_content('Saved')
  #   render NDS::AlertComponent.new(type: :error, title: 'Errors found').with_content(list)
  class AlertComponent < ViewComponent::Base
    MODIFIERS = {
      info: 'usa-alert--info',
      success: 'usa-alert--success',
      warning: 'usa-alert--warning',
      error: 'usa-alert--error',
      emergency: 'usa-alert--emergency',
    }.freeze

    attr_reader :type, :title, :text_tag, :wrap_text, :tag_options

    # @param wrap_text [Boolean] false when the content already carries its own
    #   `.usa-alert__text` markup (for example HTML flash messages)
    def initialize(type: :info, title: nil, text_tag: :p, wrap_text: true, **tag_options)
      @type = (type.presence || :info).to_sym
      @title = title
      @text_tag = text_tag
      @wrap_text = wrap_text
      @tag_options = tag_options
    end

    def role
      type == :error ? 'alert' : 'status'
    end

    def css_class
      ['usa-alert', MODIFIERS.fetch(type), *tag_options[:class]]
    end

    def call
      tag.div(role:, **tag_options.except(:class), class: css_class) do
        tag.div(class: 'usa-alert__body') do
          safe_join(
            [
              (tag.p(title, class: 'usa-alert__heading') if title.present?),
              (wrap_text ? content_tag(text_tag, content, class: 'usa-alert__text') : content),
            ].compact,
          )
        end
      end
    end
  end
end
