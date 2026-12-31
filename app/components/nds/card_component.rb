# frozen_string_literal: true

module NDS
  # NDS card (`.card`): a bordered container with an optional heading.
  class CardComponent < ViewComponent::Base
    attr_reader :tag_name, :padding, :tag_options

    def initialize(tag: :div, padding: :default, **tag_options)
      @tag_name = tag
      @padding = padding.to_sym
      @tag_options = tag_options
    end

    def call
      classes = ['card', ('card--compact' if padding == :compact), *tag_options[:class]].compact
      content_tag(tag_name, **tag_options.except(:class), class: classes) do
        tag.div(tag.div(content, class: 'card__body'), class: 'card__inner')
      end
    end
  end
end
