require 'rails_helper'

describe TeamPolicy do
  let(:team) { create(:team) }
  let(:logingov_admin) { create(:logingov_admin) }
  let(:logingov_readonly) { create(:logingov_readonly) }
  let(:partner_admin) { create(:team_membership, :partner_admin, team:).user }
  let(:partner_developer) { create(:team_membership, :partner_developer, team:).user }
  let(:partner_readonly) { create(:team_membership, :partner_readonly, team:).user }
  let(:other_team_admin) { create(:team_membership, :partner_admin).user }

  context 'with the flag on' do
    before { allow(IdentityConfig.store).to receive(:verifier_agents_enabled).and_return(true) }

    permissions :manage_verifier_agents? do
      it 'allows team admins and Login.gov admins' do
        expect(TeamPolicy).to permit(partner_admin, team)
        expect(TeamPolicy).to permit(logingov_admin, team)
      end

      it 'forbids everyone else' do
        expect(TeamPolicy).to_not permit(partner_developer, team)
        expect(TeamPolicy).to_not permit(partner_readonly, team)
        expect(TeamPolicy).to_not permit(logingov_readonly, team)
        expect(TeamPolicy).to_not permit(other_team_admin, team)
      end
    end

    permissions :view_verifier_agents? do
      it 'allows the team and Login.gov staff' do
        [partner_admin, partner_developer, partner_readonly, logingov_admin, logingov_readonly]
          .each { |user| expect(TeamPolicy).to permit(user, team) }
      end

      it 'forbids other teams' do
        expect(TeamPolicy).to_not permit(other_team_admin, team)
      end
    end
  end

  context 'with the flag off' do
    permissions :manage_verifier_agents?, :view_verifier_agents? do
      it 'forbids everyone' do
        expect(TeamPolicy).to_not permit(logingov_admin, team)
        expect(TeamPolicy).to_not permit(partner_admin, team)
      end
    end
  end
end
