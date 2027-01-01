require 'rails_helper'

describe HostedFormKeyring do
  let(:team) { create(:team) }
  let(:idp) { FakeHostedFormsIdp.new }
  let!(:spare) { create(:hosted_form_key, team:, role: 'spare') }
  let!(:current) { create(:hosted_form_key, team:) }
  let(:forms) { create_list(:hosted_form, 2, :published, team:) }
  let(:issuers) { forms.map { |form| form.service_provider.issuer } }

  before { stub_request(:any, /idp.example.com/).to_rack(idp) }

  def keyring
    described_class.new(team)
  end

  it 'is behind for each configuration with a published form, until the IdP has every key' do
    create(:hosted_form, :with_question, team:)
    issuers

    expect(keyring.behind).to match_array(issuers)
    expect(keyring.push).to be(true)
    expect(keyring.behind).to be_empty
    expect(idp.keys.transform_values { |keys| keys.pluck(:kid) })
      .to eq(issuers.index_with([current.kid, spare.kid]))
    expect([current, spare].map { |key| key.reload.issuers.sort }).to eq([issuers.sort] * 2)
  end

  it 'has nothing to do before a form is published' do
    create(:hosted_form, team:)

    expect(keyring.behind).to be_empty
    expect(keyring.push).to be(true)
    expect(idp.requests).to be_empty
  end

  it 'stays behind for a configuration whose answer got lost' do
    idp.outage = [503, {}]
    issuers

    expect(keyring.push).to be(false)
    expect(keyring.behind).to match_array(issuers)
  end

  it 'is behind again once a key is replaced' do
    issuers
    keyring.push
    current.reload.update!(seal: SealedEnvelopes.jwk(SealedEnvelopes.new_key), issuers: [])

    expect(keyring.behind).to match_array(issuers)
    expect(keyring.current).to eq(current)
    expect(keyring.spare).to eq(spare)
  end

  it 'is behind again when a configuration comes back from a team that used its own key' do
    configuration = forms.first.service_provider
    keyring.push
    other_team = create(:hosted_form_key).team

    configuration.update!(team: other_team)
    expect(described_class.new(other_team).behind).to eq([configuration.issuer])
    expect(keyring.behind).to be_empty
    described_class.new(other_team).push

    configuration.update!(team:)
    expect(keyring.behind).to eq([configuration.issuer])
    expect(current.reload.issuers).to eq([issuers.last])
  end
end
