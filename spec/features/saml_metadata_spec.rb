require 'rails_helper'

feature 'Creating a SAML app from its metadata file' do
  let(:user) { create(:user, :partner_developer) }
  let(:pem) { build_pem(serial: 11) }
  let(:xml) do
    metadata_xml(
      [
        key_xml(pem, methods: [SamlMetadataHelpers::GCM]),
        logout_xml('https://permits.example.gov/logout'),
        acs_xml('https://permits.example.gov/acs'),
      ],
    )
  end

  before do
    allow(IdentityConfig.store).to receive(:saml_metadata_import_enabled).and_return(true)
    allow(ServiceProviderUpdater).to receive(:post_update).and_return(200)
    login_as(user)
  end

  scenario 'the values are in the guided setup and in the app it creates' do
    visit new_service_config_wizard_path
    click_on 'Next' # settings
    fill_in 'Configuration name', with: 'Permits'
    fill_in 'Friendly name', with: 'City permits'
    select user.teams.first.name, from: 'Team'
    click_on 'Next' # protocol
    choose 'SAML'
    click_on 'Next' # metadata
    fill_in t('saml_metadata.new.text_label'), with: xml
    click_on t('saml_metadata.new.submit')
    fill_in 'Issuer', with: 'urn:example:corrected'
    click_on t('saml_metadata.review.submit')

    expect(page).to have_content(t('saml_metadata.saved'))
    click_on 'Next' # issuer
    expect(page).to have_field('Issuer', with: 'urn:example:corrected')
    click_on 'Next' # logo_and_cert
    click_on 'Next' # redirects
    fill_in 'Return to App URL', with: 'https://permits.example.gov'
    click_on 'Next' # help_text
    click_on 'Create configuration'

    expect(ServiceProvider.find_by(issuer: 'urn:example:corrected')).to have_attributes(
      acs_url: 'https://permits.example.gov/acs',
      assertion_consumer_logout_service_url: 'https://permits.example.gov/logout',
      block_encryption: 'aes256-gcm',
      certs: [pem],
    )
  end
end
