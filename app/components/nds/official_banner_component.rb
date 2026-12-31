# frozen_string_literal: true

module NDS
  # The "official website of the United States government" banner. The info button opens a
  # native modal that explains .gov and HTTPS (design system `officialBanner` behavior).
  class OfficialBannerComponent < ViewComponent::Base
    DIALOG_ID = 'official-banner-modal'

    def dialog_id
      DIALOG_ID
    end
  end
end
