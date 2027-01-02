require 'rails_helper'

describe LiveSettings do
  subject(:live_settings) { described_class.for(app) }

  let(:app) do
    create(:service_provider, :with_team, :with_oidc_jwt, :with_prod_config, ial: 1,
                                                                             certs: [build_pem])
  end
  let(:live_app) { ServiceProviderSerializer.new(app).as_json }
  let(:body) { { service_provider: live_app }.to_json }
  let(:status) { 200 }
  let(:enabled) { true }
  let(:prod_like_env) { true }

  before do
    allow(IdentityConfig.store).to receive_messages(
      live_settings_check_enabled: enabled,
      prod_like_env: prod_like_env,
    )
    stub_request(:get, IdentityConfig.store.idp_sp_url)
      .with(
        query: { issuer: app.issuer },
        headers: { 'X-LOGIN-DASHBOARD-TOKEN' => IdentityConfig.store.dashboard_api_token },
      )
      .to_return { { status:, body: } }
  end

  describe '.for' do
    it 'checks a production app' do
      expect(live_settings).to be_a(described_class)
    end

    it 'does not check a sandbox app' do
      app.prod_config = false

      expect(live_settings).to be_nil
    end

    it 'does not check an app that was moved to the production portal' do
      app.status = 'moved_to_prod'

      expect(live_settings).to be_nil
    end

    context 'when the setting is off' do
      let(:enabled) { false }

      it { is_expected.to be_nil }
    end

    context 'when in the sandbox portal' do
      let(:prod_like_env) { false }

      it { is_expected.to be_nil }
    end
  end

  context 'when the sign-in service has the same settings' do
    it 'is live' do
      expect(live_settings.state).to eq(:live)
      expect(live_settings.differences).to eq([])
      expect(live_settings.live_changed_at).to eq(app.updated_at.change(usec: 0))
      expect(live_settings.certificate_state(app.certificates.first)).to eq(:live)
    end

    it 'asks the sign-in service once' do
      live_settings.state
      live_settings.differences
      live_settings.live_changed_at

      expect(a_request(:get, /#{Regexp.escape(IdentityConfig.store.idp_sp_url)}/))
        .to have_been_made.once
    end
  end

  context 'when the same settings are stored in a different way' do
    let(:live_app) do
      super().merge(
        ial: nil,
        default_aal: 1,
        push_notification_url: '',
        allow_prompt_login: nil,
        redirect_uris: app.redirect_uris.reverse,
        help_text: {
          sign_in: { en: '<a href=https://example.gov>Help</a>' }, sign_up: {}
        },
      )
    end

    before do
      app.update!(
        redirect_uris: ['https://a.example.gov', 'https://b.example.gov'],
        default_aal: nil,
        help_text: {
          sign_in: { en: '<a href="https://example.gov">Help</a>', es: '' }, sign_up: { en: '' }
        },
      )
    end

    it 'is live' do
      expect(live_settings.differences).to eq([])
      expect(live_settings.state).to eq(:live)
    end
  end

  context 'when only the logo is different' do
    let(:live_app) { super().merge(logo: 'other.png', remote_logo_key: 'other') }

    it 'is live' do
      expect(live_settings.state).to eq(:live)
    end
  end

  context 'when settings are different' do
    let(:live_app) { super().merge(redirect_uris: ['https://old.example.gov'], pkce: true) }

    it 'is waiting, and lists each one' do
      expect(live_settings.state).to eq(:waiting)
      expect(live_settings.differences.map(&:to_a)).to eq(
        [
          [:redirect_uris, ['https://old.example.gov'], app.redirect_uris],
          [:pkce, true, false],
        ],
      )
    end
  end

  context 'when a certificate was added and another removed' do
    let(:old_pem) { build_pem(serial: 111) }
    let(:live_app) { super().merge(certs: [old_pem]) }

    it 'says which certificates are live' do
      old_certificate = OpenSSL::X509::Certificate.new(old_pem)

      expect(live_settings.differences.map(&:to_a)).to eq(
        [[
          :certs,
          ['Serial number 111'],
          ["Serial number #{app.certificates.first.serial}"],
        ]],
      )
      expect(live_settings.certificate_state(app.certificates.first)).to eq(:not_live)
      expect(live_settings.certificate_state(old_certificate)).to eq(:live)
    end
  end

  context 'when a setting that the app does not use is different' do
    let(:live_app) do
      super().merge(acs_url: 'https://old.example.gov', failure_to_proof_url: 'https://old.gov')
    end

    it 'is live' do
      expect(live_settings.state).to eq(:live)
    end

    it 'is waiting for an app that uses them' do
      body
      app.update!(ial: 2, identity_protocol: :saml, acs_url: 'https://new.example.gov',
                  return_to_sp_url: 'https://new.example.gov')

      expect(live_settings.differences.map(&:setting))
        .to include(:ial, :failure_to_proof_url, :acs_url)
    end
  end

  context 'when the sign-in service does not have the app' do
    let(:live_app) { nil }

    it 'is not live' do
      expect(live_settings.state).to eq(:not_live)
      expect(live_settings.differences).to eq([])
      expect(live_settings.live_changed_at).to be_nil
      expect(live_settings.certificate_state(app.certificates.first)).to eq(:not_live)
    end
  end

  shared_examples 'an unknown state' do
    it 'does not guess' do
      expect(NewRelic::Agent).to receive(:notice_error).once

      expect(live_settings.state).to eq(:unknown)
      expect(live_settings.differences).to eq([])
      expect(live_settings.live_changed_at).to be_nil
      expect(live_settings.certificate_state(app.certificates.first)).to eq(:unknown)
    end
  end

  context 'when the sign-in service does not have the endpoint yet' do
    let(:status) { 404 }
    let(:body) { '' }

    it_behaves_like 'an unknown state'
  end

  context 'when the answer is not JSON' do
    let(:body) { '<html>' }

    it_behaves_like 'an unknown state'
  end

  context 'when the answer is about something else' do
    let(:body) { '{"status":"ok"}' }

    it_behaves_like 'an unknown state'
  end

  context 'when the sign-in service is too slow' do
    before { stub_request(:get, /#{IdentityConfig.store.idp_sp_url}/).to_timeout }

    it_behaves_like 'an unknown state'
  end
end
