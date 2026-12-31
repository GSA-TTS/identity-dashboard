require 'rails_helper'

describe 'Teams::VerifierAgents' do
  let(:team) { create(:team) }
  let(:partner_admin) { create(:team_membership, :partner_admin, team:).user }
  let(:partner_developer) { create(:team_membership, :partner_developer, team:).user }
  let(:url) { IdentityConfig.store.idp_verifier_agents_url }
  let(:params) do
    {
      verifier_agent: {
        name: 'Sample Verifier',
        email: 'Verifier@Agency.Example.gov',
        location_id: 'LOC-0042',
        expires_on: 30.days.from_now.to_date.iso8601,
        trained_on: 7.days.ago.to_date.iso8601,
      },
    }
  end

  context 'with the flag off' do
    it 'is not found' do
      login_as(partner_admin)
      get team_verifier_agents_path(team)
      expect(response).to have_http_status(:not_found)
    end
  end

  context 'with the flag on' do
    before do
      allow(IdentityConfig.store).to receive(:verifier_agents_enabled).and_return(true)
      stub_request(:put, url).to_return do |request|
        agents = JSON.parse(request.body)['agents']
        { status: 200, body: { agents: agents.map { |a| { id: a['id'], linked: true } } }.to_json }
      end
    end

    it 'lets a team admin add a verifier and pushes the roster' do
      login_as(partner_admin)

      post team_verifier_agents_path(team), params: params

      agent = team.verifier_agents.sole
      expect(response).to redirect_to(team_verifier_agents_path(team))
      expect(agent.email).to eq('verifier@agency.example.gov')
      expect(agent.created_by).to eq(partner_admin)
      expect(agent.expires_at.to_date).to eq(30.days.from_now.to_date)
      expect(agent.reload.linked).to be(true)
      expect(a_request(:put, url).with(body: hash_including('team_uuid' => team.uuid)))
        .to have_been_made.once

      follow_redirect!
      expect(response.body).to include('Sample Verifier', 'LOC-0042', 'Linked')
    end

    it 'shows the errors and pushes nothing when the form is wrong' do
      login_as(partner_admin)

      post team_verifier_agents_path(team),
params: { verifier_agent: { name: '', expires_on: 'x' } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include('Check the verifier details')
      expect(a_request(:put, url)).to_not have_been_made
    end

    it 'refuses an assessment more than a year old' do
      login_as(partner_admin)
      params[:verifier_agent][:trained_on] = 2.years.ago.to_date.iso8601

      post(team_verifier_agents_path(team), params:)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include('passed the assessment must be within the last year')
      expect(a_request(:put, url)).to_not have_been_made
    end

    it 'records a new assessment for a verifier whose training lapsed, and nothing else' do
      agent = create(:verifier_agent, team:)
      agent.update_column(:trained_on, 2.years.ago.to_date) # rubocop:disable Rails/SkipsModelValidations
      today = Time.zone.today.iso8601
      login_as(partner_admin)

      get team_verifier_agents_path(team)
      expect(response.body).to include('Training out of date')
      get edit_team_verifier_agent_path(team, agent.uuid)
      expect(response.body).to include('Save assessment date')

      patch team_verifier_agent_path(team, agent.uuid),
            params: { verifier_agent: { trained_on: today, location_id: 'LOC-9999' } }

      expect(response).to redirect_to(team_verifier_agents_path(team))
      expect(agent.reload.trained_on).to eq(Time.zone.today)
      expect(agent.location_id).to eq('LOC-0001')
      expect(a_request(:put, url).with(body: /"trained_on":"#{today}"/)).to have_been_made.once
    end

    it 'does not let a developer record an assessment' do
      agent = create(:verifier_agent, team:)
      login_as(partner_developer)

      patch team_verifier_agent_path(team, agent.uuid),
            params: { verifier_agent: { trained_on: Time.zone.today.iso8601 } }

      expect(response).to have_http_status(:unauthorized)
      expect(agent.reload.trained_on).to_not eq(Time.zone.today)
    end

    it 'removes a verifier and pushes the roster at once' do
      agent = create(:verifier_agent, team:)
      login_as(partner_admin)

      get team_verifier_agent_remove_confirm_path(team, agent.uuid)
      expect(response.body).to include('Remove verifier')

      delete team_verifier_agent_path(team, agent.uuid)

      expect(VerifierAgent.exists?(agent.id)).to be(false)
      expect(a_request(:put, url).with(body: hash_including('agents' => []))).to have_been_made.once
    end

    it 'says so when the IdP does not confirm the change' do
      stub_request(:put, url).to_return(status: 503)
      login_as(partner_admin)

      post team_verifier_agents_path(team), params: params

      expect(flash[:error]).to include('did not confirm')
      expect(team.verifier_agents.count).to eq(1)
    end

    it 'lets a developer view but not change the roster' do
      agent = create(:verifier_agent, team:)
      login_as(partner_developer)

      get team_verifier_agents_path(team)
      expect(response).to have_http_status(:ok)
      expect(response.body).to include(agent.name)
      expect(response.body).to_not include('Add verifier')

      post team_verifier_agents_path(team), params: params
      expect(response).to have_http_status(:unauthorized)

      delete team_verifier_agent_path(team, agent.uuid)
      expect(response).to have_http_status(:unauthorized)
      expect(VerifierAgent.exists?(agent.id)).to be(true)
    end

    it 'hides another team' do
      login_as(create(:team_membership, :partner_admin).user)
      get team_verifier_agents_path(team)
      expect(response).to have_http_status(:not_found)
    end
  end
end
