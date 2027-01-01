require 'rails_helper'
require 'rake'

RSpec.describe 'dashboard:check_certificates' do
  before(:all) do
    Rake.application = Rake::Application.new
    Rake.application.rake_require('tasks/check_certificates', [Rails.root.join('lib').to_s], [])
    Rake::Task.define_task(:environment)
  end

  it 'lists each certificate with its issuer' do
    with_cert = create(:service_provider, :with_team, certs: [build_pem])
    without_cert = create(:service_provider, :with_oidc_pkce, certs: [])

    expect { Rake::Task['dashboard:check_certificates'].execute }
      .to output(satisfy do |text|
        text.include?(with_cert.issuer) && text.exclude?(without_cert.issuer)
      end).to_stdout
  end
end
