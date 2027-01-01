require 'rails_helper'

# A message about the page being shown shouldn't come up again on the next page
describe 'Messages at the top of the page' do
  it 'shows the error from an app form once' do
    app = create(:service_provider, :with_team)
    login_as create(:team_membership, :partner_admin, team: app.team).user

    put service_provider_path(app), params: {
      service_provider: {
        push_notification_url: 'not a URL',
        help_text: { sign_in: { en: '' }, sign_up: { en: '' }, forgot_password: { en: '' } },
      },
    }
    expect(response.body).to include('Error(s) found in these fields')

    get service_provider_path(app)
    expect(response.body).to include('Details for')
    expect(response.body).to_not include('Error(s) found in these fields')
  end

  it 'says that there are no reports once' do
    login_as create(:user, :logingov_admin)

    get analytics_path
    expect(response.body).to include(I18n.t('reports.errors.no_team'))

    get teams_path
    expect(response.body).to include('My teams')
    expect(response.body).to_not include(I18n.t('reports.errors.no_team'))
  end

  it 'says that the SAML tool is not for logout requests once' do
    logout_request = instance_double(SamlIdp::Request, logout_request?: true)
    allow(SamlIdp::Request).to receive(:from_deflated_request).and_return(logout_request)
    login_as create(:user)

    post tools_saml_request_path, params: { validation: { auth_url: 'https://example.gov' } }
    expect(response.body).to include('You have passed a logout request')

    get teams_path
    expect(response.body).to include('My teams')
    expect(response.body).to_not include('You have passed a logout request')
  end
end
