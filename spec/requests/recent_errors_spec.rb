require 'rails_helper'

describe 'The recent errors of an app' do
  let(:service_provider) { create(:service_provider, :with_team) }
  let(:enabled) { true }
  let(:status) { 200 }
  let(:errors) { [] }
  let(:body) { { errors: errors, days: 3, checked_at: '2026-12-02T15:04:00Z' }.to_json }
  let(:page) { Capybara.string(response.body) }
  let(:url) { "#{IdentityConfig.store.idp_sp_url}/recent_errors" }
  let(:error) do
    {
      step: 'oidc_request_authorization',
      parameter: 'redirect_uri',
      type: 'redirect_uri_no_match',
      message: 'redirect_uri does not match registered redirect_uri.',
      documentation_url: 'https://developers.login.gov/support/#oidc-redirect-match',
      count: 1200,
      last_seen_at: '2026-12-02T14:30:00Z',
    }
  end

  before do
    allow(IdentityConfig.store).to receive(:recent_errors_enabled).and_return(enabled)
    stub_request(:get, url)
      .with(
        query: { issuer: service_provider.issuer },
        headers: { 'X-LOGIN-DASHBOARD-TOKEN' => IdentityConfig.store.dashboard_api_token },
      )
      .to_return(status:, body:)
  end

  def visit_app(user = create(:team_membership, :partner_readonly,
team: service_provider.team).user)
    login_as user
    get service_provider_path(service_provider)
  end

  context 'when there are errors' do
    let(:errors) do
      [
        error,
        error.merge(step: 'a_new_step', parameter: nil, message: '<b>New</b>',
                    documentation_url: 'https://example.com/'),
      ]
    end

    it 'shows each one to someone on the team' do
      visit_app

      row = page.find('tr', text: 'OpenID Connect sign-in request')
      expect(row).to have_css('code', exact_text: 'redirect_uri')
      expect(row).to have_content('redirect_uri does not match registered redirect_uri.')
      expect(row).to have_link('How to fix it', href: error[:documentation_url])
      expect(row).to have_content('1,200')
      expect(row).to have_content('December 2, 2026 at 2:30 PM UTC')
      expect(page).to have_content('Last checked: December 2, 2026 at 3:04 PM UTC')
    end

    it 'shows an error it does not know, and only links to the developer guide' do
      visit_app

      row = page.find('tr', text: 'Another step')
      expect(row).to have_content('<b>New</b>')
      expect(row).to have_no_link
    end

    it 'does not show them to someone on another team' do
      visit_app(create(:team_membership, :partner_admin).user)

      expect(response).to have_http_status(:unauthorized)
      expect(a_request(:get, /#{Regexp.escape(url)}/)).to_not have_been_made
    end
  end

  it 'says that there are none, and when it checked' do
    visit_app

    expect(page).to have_content('No errors in the last 3 days.')
    expect(page).to have_content('Last checked: December 2, 2026 at 3:04 PM UTC')
  end

  shared_examples 'no answer' do
    it 'does not say that there are none' do
      expect(NewRelic::Agent).to receive(:notice_error).once

      visit_app

      expect(response).to have_http_status(:ok)
      expect(page).to have_content(I18n.t('recent_errors.unavailable'))
      expect(page).to_not have_content('No errors')
      expect(page).to_not have_content('Last checked')
    end
  end

  context 'when the sign-in service does not have the endpoint yet' do
    let(:status) { 404 }
    let(:body) { '' }

    it_behaves_like 'no answer'
  end

  context 'when the answer is not JSON' do
    let(:body) { '<html>' }

    it_behaves_like 'no answer'
  end

  context 'when the answer is about something else' do
    let(:body) { '{"status":"ok"}' }

    it_behaves_like 'no answer'
  end

  context 'when the sign-in service is too slow' do
    before { stub_request(:get, /#{Regexp.escape(url)}/).to_timeout }

    it_behaves_like 'no answer'
  end

  context 'when the setting is off' do
    let(:enabled) { false }

    it 'does not ask the sign-in service' do
      visit_app

      expect(page).to_not have_content('Recent errors')
      expect(a_request(:get, /#{Regexp.escape(url)}/)).to_not have_been_made
    end
  end
end
