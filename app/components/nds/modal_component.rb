# frozen_string_literal: true

module NDS
  # NDS modal: a native `<dialog class="modal">` opened by any element with
  # `data-open-modal="<id>"` and closed by any `[data-close-modal]` element (design system
  # `nativeModal` behavior). Focus is trapped and restored by the browser.
  #
  #   <button data-open-modal="my-modal" class="usa-button">Open</button>
  #   render NDS::ModalComponent.new(id: 'my-modal', title: 'Title') { ... }
  class ModalComponent < ViewComponent::Base
    renders_one :footer

    attr_reader :id, :title, :description, :wide, :dialog_class

    def initialize(id:, title:, description: nil, wide: false, dialog_class: nil)
      @id = id
      @title = title
      @description = description
      @wide = wide
      @dialog_class = dialog_class
    end

    def title_id
      "#{id}-title"
    end

    def description_id
      "#{id}-description"
    end

    def css_class
      ['modal', ('modal--wide' if wide), dialog_class].compact
    end
  end
end
