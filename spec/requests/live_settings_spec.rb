require 'rails_helper'

describe 'Whether a production app is live' do
  let(:service_provider) do
    create(:service_provider, :with_team, :with_oidc_pkce, :with_prod_config, ial: 1)
  end
  let(:live_app) { ServiceProviderSerializer.new(service_provider).as_json }
  let(:enabled) { true }
  let(:prod_like_env) { true }
  let(:page) { Capybara.string(response.body) }

  before do
    allow(IdentityConfig.store).to receive_messages(
      live_settings_check_enabled: enabled,
      prod_like_env: prod_like_env,
    )
    stub_request(:get,
IdentityConfig.store.idp_sp_url).with(query: { issuer: service_provider.issuer })
      .to_return do
      { body: { service_provider: live_app }.to_json }
    end
    stub_request(:post, IdentityConfig.store.idp_sp_url)
    login_as create(:team_membership, :partner_developer, team: service_provider.team).user
  end

  def save_app(attributes)
    put service_provider_path(service_provider), params: {
      service_provider: {
        help_text: { sign_in: { en: '' }, sign_up: { en: '' }, forgot_password: { en: '' } },
      }.merge(attributes),
    }
    follow_redirect!
  end

  describe 'the page of an app' do
    it 'says that the app is live' do
      get service_provider_path(service_provider)

      expect(page).to have_css('h2', exact_text: 'Live')
      expect(page).to have_content('Live settings last changed: ')
      expect(page).to have_content(I18n.t('live_settings.certificate.live'))
      expect(page).to_not have_content(I18n.t('live_settings.table.caption'))
    end

    context 'when a change is waiting' do
      let(:live_app) { super().merge(friendly_name: '<b>Old</b>', certs: [build_pem]) }

      it 'lists what is different and says not to use the new key' do
        get service_provider_path(service_provider)

        expect(page).to have_css('h2', exact_text: I18n.t('live_settings.waiting.heading'))
        expect(page.find('tr', text: 'Friendly name')).to have_content('<b>Old</b>')
        expect(page.find('tr',
text: 'Friendly name')).to have_content(service_provider.friendly_name)
        expect(page).to have_content(I18n.t('live_settings.certificate.not_live'))
      end
    end

    context 'when the app was never deployed' do
      let(:live_app) { nil }

      it 'says so' do
        get service_provider_path(service_provider)

        expect(page).to have_css('h2', exact_text: I18n.t('live_settings.not_live.heading'))
        expect(page).to_not have_content('Live settings last changed')
      end
    end

    it 'still opens when the sign-in service does not answer' do
      stub_request(:get, /#{IdentityConfig.store.idp_sp_url}/).to_timeout

      get service_provider_path(service_provider)

      expect(response).to have_http_status(:ok)
      expect(page).to have_css('h2', exact_text: I18n.t('live_settings.unknown.heading'))
      expect(page).to have_content(I18n.t('live_settings.certificate.unknown'))
    end

    context 'when the setting is off' do
      let(:enabled) { false }

      it 'does not ask the sign-in service' do
        get service_provider_path(service_provider)

        expect(page).to_not have_css('#live-settings-heading')
        expect(a_request(:get, /#{IdentityConfig.store.idp_sp_url}/)).to_not have_been_made
      end
    end
  end

  describe 'the message after saving' do
    it 'says that a production change is not live, and links to the request' do
      save_app(description: 'New')

      expect(page).to have_content("You have saved #{service_provider.issuer}")
      expect(page).to have_content("Your changes aren't live until Login.gov deploys them.")
      expect(page).to have_link('Request a deploy', href: '#production-request')
      expect(page).to have_css('#production-request')
    end

    context 'when in the sandbox portal' do
      let(:prod_like_env) { false }

      it 'says that a production app is not live' do
        save_app(description: 'New')

        expect(page).to have_content("It isn't live in production until Login.gov deploys it.")
        expect(page).to_not have_content(I18n.t('notices.service_providers_refreshed'))
      end

      it 'keeps the message for a sandbox app' do
        service_provider.update!(prod_config: false)

        save_app(description: 'New')

        expect(page).to have_content(I18n.t('notices.service_providers_refreshed'))
        expect(page).to_not have_content('Request a deploy')
      end
    end
  end

  describe 'the list of apps' do
    it 'does not say that every production app is live' do
      get service_providers_path

      expect(page).to_not have_content('These configurations are live')
      expect(page).to have_content(I18n.t('call_to_action.production_list_intro'))
    end
  end
end
