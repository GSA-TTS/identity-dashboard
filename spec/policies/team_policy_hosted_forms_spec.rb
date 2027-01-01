require 'rails_helper'

describe TeamPolicy do
  let(:team) { create(:team) }
  let(:roles) { %i[partner_admin partner_developer partner_readonly partner_reports_readonly] }
  let(:members) { roles.index_with { |role| create(:team_membership, role, team:).user } }
  let(:others) do
    {
      logingov_admin: create(:logingov_admin),
      logingov_readonly: create(:logingov_readonly),
      other_team_admin: create(:team_membership, :partner_admin).user,
      nobody: create(:user),
    }
  end

  def allowed(action)
    members.merge(others).select { |_, user| described_class.new(user, team).public_send(action) }
      .keys
  end

  context 'with the flag on' do
    before { allow(IdentityConfig.store).to receive(:hosted_forms_enabled).and_return(true) }

    it 'lets the team and Login.gov staff see its forms, and admins change them' do
      expect(allowed(:view_hosted_forms?)).to eq(
        %i[partner_admin partner_developer partner_readonly logingov_admin logingov_readonly],
      )
      expect(allowed(:manage_hosted_forms?)).to eq(%i[partner_admin logingov_admin])
    end

    it 'keeps the keys and the inbox for the team itself' do
      expect(allowed(:change_hosted_form_keys?)).to eq(%i[partner_admin])
      expect(allowed(:view_hosted_form_submissions?))
        .to eq(%i[partner_admin partner_developer partner_readonly])
      expect(allowed(:handle_hosted_form_submissions?)).to eq(%i[partner_admin partner_developer])
    end
  end

  context 'with the flag off' do
    it 'forbids everyone' do
      %i[
        view_hosted_forms? manage_hosted_forms? change_hosted_form_keys?
        view_hosted_form_submissions? handle_hosted_form_submissions?
      ].each { |action| expect(allowed(action)).to be_empty }
    end
  end
end
