require 'rails_helper'

describe HostedFormsClient do
  let(:url) { IdentityConfig.store.idp_hosted_forms_url }
  let(:client) { described_class.new('urn:gov:example:forms') }
  let(:id) { SecureRandom.uuid }

  it 'says who is asking and for which configuration' do
    list = stub_request(:get, "#{url}/form_submissions")
      .with(
        query: { issuer: 'urn:gov:example:forms', form: id, status: 'submitted' },
        headers: { 'X-LOGIN-DASHBOARD-TOKEN' => IdentityConfig.store.dashboard_api_token },
      )
      .to_return(body: { submissions: [] }.to_json)
    keys = stub_request(:put, "#{url}/form_keys")
      .with(body: { issuer: 'urn:gov:example:forms', current: { a: 1 }, spare: nil }.to_json)
      .to_return(body: { keys: [] }.to_json)

    expect(client.submissions(form_id: id, status: 'submitted')).to be_success
    expect(client.replace_keys(current: { a: 1 }, spare: nil)).to be_success
    expect(list).to have_been_requested.once
    expect(keys).to have_been_requested.once
  end

  it 'gives the IdP’s word for what went wrong' do
    stub_request(:get, /#{Regexp.escape(url)}/)
      .to_return(status: 410, body: { error: 'acknowledged' }.to_json)

    expect(client.submission(id)).to have_attributes(
      success?: false, status: 410, error: 'acknowledged',
    )
  end

  it 'survives an IdP that is down, or that answers with a page' do
    stub_request(:get, /#{Regexp.escape(url)}/).to_timeout
    expect(NewRelic::Agent).to receive(:notice_error)
    expect(client.submission(id)).to have_attributes(success?: false, status: nil, body: {})

    ['<html>', '', '[1]', 'null'].each do |body|
      stub_request(:get, /#{Regexp.escape(url)}/).to_return(status: 502, body:)
      expect(client.submission(id)).to have_attributes(success?: false, status: 502, body: {})
    end
  end

  # These come from the address bar.
  it 'sends nothing when an ID is not one' do
    ['../forms', "#{id}/../x", "#{id}\n", '', nil, 'messages'].each do |junk|
      expect(client.submission(junk)).to have_attributes(status: 404, error: 'not_found')
      expect(client.delete_message(id, junk)).to have_attributes(status: 404)
    end
    expect(a_request(:any, /#{Regexp.escape(url)}/)).to_not have_been_made
  end
end
