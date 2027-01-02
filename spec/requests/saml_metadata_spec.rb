require 'rails_helper'

describe 'Filling in a SAML app from its metadata' do
  let(:user) { create(:user, :partner_developer) }
  let(:pem) { build_pem(serial: 11) }
  let(:other_pem) { build_pem(serial: 22) }
  let(:xml) do
    metadata_xml(
      [
        key_xml(pem, use: 'signing'),
        key_xml(other_pem, use: 'encryption', methods: [SamlMetadataHelpers::GCM]),
        acs_xml('https://permits.example.gov/acs'),
      ],
    )
  end
  let(:enabled) { true }
  let(:protocol) { 'saml' }
  let(:page) { Capybara.string(response.body) }
  let(:review) do
    {
      encoded_metadata: Base64.strict_encode64(xml),
      issuer: 'urn:example:corrected',
      acs_url: 'https://permits.example.gov/acs',
      assertion_consumer_logout_service_url: '',
      block_encryption: 'aes256-gcm',
      fingerprints: [fingerprint(pem)],
    }
  end

  before do
    allow(IdentityConfig.store).to receive(:saml_metadata_import_enabled).and_return(enabled)
    login_as(user)
    create(:wizard_step, user:, step_name: 'protocol',
                         wizard_form_data: { identity_protocol: protocol })
  end

  def step(name) = WizardStep.find_by(user:, step_name: name)

  def choose_protocol(identity_protocol)
    put service_config_wizard_path('protocol'), params: { wizard_step: { identity_protocol: } }
  end

  describe 'the offer in the guided setup' do
    it 'comes after choosing SAML' do
      choose_protocol('saml')

      expect(response).to redirect_to(new_saml_metadata_path)
    end

    it 'does not come after choosing OpenID Connect' do
      choose_protocol('openid_connect_pkce')

      expect(response).to redirect_to(service_config_wizard_path('authentication'))
    end

    it 'does not come for an app that already exists' do
      app = create(:service_provider, :saml, team: user.teams.first)
      WizardStep.populate_data(app, user)
      choose_protocol('saml')

      expect(response).to redirect_to(service_config_wizard_path('authentication'))
      get new_saml_metadata_path
      expect(response).to redirect_to(service_config_wizard_path('protocol'))
    end

    context 'when the setting is off' do
      let(:enabled) { false }

      it 'does not come, and its pages are not found' do
        choose_protocol('saml')
        expect(response).to redirect_to(service_config_wizard_path('authentication'))

        get new_saml_metadata_path
        expect(response).to have_http_status(:not_found)
        post saml_metadata_path, params: { metadata_text: xml }
        expect(response).to have_http_status(:not_found)
        put saml_metadata_path, params: { saml_metadata_import: review }
        expect(response).to have_http_status(:not_found)
        expect(step('issuer')).to be_nil
      end
    end
  end

  context 'when the app uses OpenID Connect' do
    let(:protocol) { 'openid_connect_pkce' }

    it 'sends the person back to choose a protocol' do
      get new_saml_metadata_path

      expect(response).to redirect_to(service_config_wizard_path('protocol'))
    end
  end

  context 'when the person cannot create apps' do
    let(:user) { create(:user, :partner_readonly) }

    it 'refuses' do
      post saml_metadata_path, params: { metadata_text: xml }

      expect(response).to have_http_status(:unauthorized)
    end
  end

  it 'shows what was read from a file, without saving it' do
    file = Rack::Test::UploadedFile.new(StringIO.new(xml), 'text/xml', original_filename: 'sp.xml')
    post saml_metadata_path, params: { metadata_file: file, metadata_text: 'ignored' }

    expect(response).to have_http_status(:ok)
    expect(page).to have_field('Issuer', with: 'urn:example:city:permits')
    expect(page).to have_field(type: 'checkbox', checked: true, count: 1)
    expect(page).to have_field(type: 'checkbox', checked: false, count: 1)
    expect(page).to have_content(t('saml_metadata.notes.separate_certificates'))
    expect(WizardStep.where(user:).pluck(:step_name)).to eq(['protocol'])
  end

  it 'reads pasted text with space at the start and a wrong encoding' do
    text = "\n  #{xml.sub('version="1.0"', 'version="1.0" encoding="UTF-16"')}"
    post saml_metadata_path, params: { metadata_text: text }

    expect(page).to have_field('Issuer', with: 'urn:example:city:permits')
  end

  it 'escapes text from the file' do
    unsafe = metadata_xml(acs_xml('&lt;script&gt;alert(1)&lt;/script&gt;'))
    post saml_metadata_path, params: { metadata_text: unsafe }

    expect(response.body).to include('&lt;script&gt;alert(1)')
    expect(response.body).to_not include('<script>alert(1)')
  end

  it 'explains why a file cannot be used' do
    post saml_metadata_path, params: { metadata_text: "<!DOCTYPE x>#{xml.lines[1..].join}" }

    expect(response).to have_http_status(:unprocessable_content)
    expect(page).to have_css('.usa-alert--error', text: t('saml_metadata.errors.doctype'))
  end

  it 'refuses a file over the limit' do
    large = StringIO.new('a' * (SamlMetadataReader::MAX_BYTES + 1))
    file = Rack::Test::UploadedFile.new(large, 'text/xml', original_filename: 'sp.xml')
    post saml_metadata_path, params: { metadata_file: file }

    expect(page).to have_content(t('saml_metadata.errors.too_large', limit: 256))
  end

  it 'saves the corrected values to the guided setup, and creates no app' do
    expect { put saml_metadata_path, params: { saml_metadata_import: review } }
      .to_not change { ServiceProvider.count }

    expect(response).to redirect_to(service_config_wizard_path('authentication'))
    expect(step('issuer').issuer).to eq('urn:example:corrected')
    expect(step('redirects').wizard_form_data).to include(
      'acs_url' => 'https://permits.example.gov/acs',
      'block_encryption' => 'aes256-gcm',
    )
    expect(step('logo_and_cert').certs).to eq([pem])
  end

  it 'keeps certificates added by hand, and removes one from the file that is not chosen' do
    by_hand = build_pem(serial: 33)
    create(:wizard_step, user:, step_name: 'logo_and_cert',
                         wizard_form_data: { certs: [by_hand, other_pem, pem] })
    put saml_metadata_path, params: { saml_metadata_import: review }

    expect(step('logo_and_cert').certs).to eq([by_hand, pem])
  end

  it 'lets the person leave values for later' do
    put saml_metadata_path, params: {
      saml_metadata_import: review.merge(issuer: '', acs_url: '').except(:fingerprints),
    }

    expect(response).to redirect_to(service_config_wizard_path('authentication'))
    expect(step('logo_and_cert').certs).to eq([])
  end

  it 'shows errors with what the person typed, and saves nothing' do
    create(:service_provider, issuer: 'taken')
    put saml_metadata_path, params: {
      saml_metadata_import: review.merge(issuer: 'taken', acs_url: 'https://*.example.gov'),
    }

    expect(response).to have_http_status(:unprocessable_content)
    expect(page).to have_field('saml_metadata_import[issuer]', with: 'taken')
    expect(page).to have_css('.usa-error-message', text: 'already in use')
    expect(page).to have_css('.usa-error-message', text: 'invalid wildcards')
    expect(page).to have_field(type: 'checkbox', checked: true, count: 1)
    expect(step('issuer')).to be_nil
  end

  it 'refuses localhost for a production app' do
    create(:wizard_step, :production_ready, user:,
                                            wizard_form_data: { prod_config: 'true' })
    put saml_metadata_path, params: {
      saml_metadata_import: review.merge(acs_url: 'http://localhost/acs'),
    }

    expect(page).to have_css('.usa-error-message', text: "'localhost' is not allowed")
  end
end
