require 'rails_helper'

describe VerifierAgentRosterPusher do
  let(:team) { create(:team) }
  let(:url) { IdentityConfig.store.idp_verifier_agents_url }
  let!(:agent) { create(:verifier_agent, team:) }
  let!(:expired) do
    create(:verifier_agent, team:).tap { |a| a.update_column(:expires_at, 1.day.ago) } # rubocop:disable Rails/SkipsModelValidations
  end

  it 'puts the whole active roster with the dashboard token and records which agents linked' do
    stub = stub_request(:put, url)
      .with(
        headers: { 'X-LOGIN-DASHBOARD-TOKEN' => IdentityConfig.store.dashboard_api_token },
        body: {
          team_uuid: team.uuid,
          agency_id: team.agency_id,
          agents: [agent.reload.to_push],
        }.to_json,
      )
      .to_return(status: 200, body: { agents: [{ id: agent.uuid, linked: true }] }.to_json)

    result = described_class.push(team)

    expect(stub).to have_been_requested
    expect(result).to be_success
    expect(agent.reload.linked).to be(true)
    expect(agent.pushed_at).to be_present
  end

  it 'sends an empty list once everyone is removed, so the IdP drops them' do
    agent.destroy!
    stub = stub_request(:put, url)
      .with(body: hash_including('agents' => []))
      .to_return(status: 200, body: { agents: [] }.to_json)

    expect(described_class.push(team)).to be_success
    expect(stub).to have_been_requested
  end

  it 'reports a failure and keeps the records unchanged' do
    stub_request(:put, url).to_return(status: 503)
    expect(NewRelic::Agent).to receive(:notice_error)

    result = described_class.push(team)

    expect(result).to_not be_success
    expect(agent.reload.pushed_at).to be_nil
  end

  it 'survives a network error' do
    stub_request(:put, url).to_raise(Faraday::ConnectionFailed.new('down'))
    expect(NewRelic::Agent).to receive(:notice_error)

    expect(described_class.push(team).status).to be_nil
  end
end
