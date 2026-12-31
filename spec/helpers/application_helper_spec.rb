require 'rails_helper'

RSpec.describe ApplicationHelper do
  describe '#navigation_link_to' do
    let(:current_page) { true }

    before do
      allow(self).to receive(:current_page?).with('/current').and_return current_page
    end

    describe 'it is the current page' do
      it 'marks the link as the current page' do
        result = navigation_link_to('Current', '/current')
        link = '<a class="account-nav__link account-nav__link--current" ' \
               'aria-current="page" href="/current">Current</a>'

        expect(result).to eq link
      end
    end

    describe 'it is not the current page' do
      let(:current_page) { false }

      it 'returns a plain navigation link' do
        result = navigation_link_to('Current', '/current')
        link = '<a class="account-nav__link" href="/current">Current</a>'

        expect(result).to eq link
      end
    end
  end

  describe '#page_heading' do
    it 'updates the page title content' do
      page_heading('words')

      expect(content_for(:title)).to eq('words')
    end

    it 'provides a full h1 with class' do
      heading = page_heading('words')

      expect(heading).to eq('<h1 class="portal-title">words</h1>')
    end
  end
end
