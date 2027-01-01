require 'rails_helper'

describe RedirectsValidator do
  let(:partner_admin) { create(:user, :partner_admin) }
  let(:logingov_admin) { create(:user, :logingov_admin) }

  def production_app_with_localhost(saved_by:)
    build(:service_provider,
          :consistent,
          :with_prod_config,
          redirect_uris: ['http://localhost:3000/callback'],
          current_user_id: saved_by.id)
  end

  it 'checks the role of each person who saves, not only the first one' do
    first_partner_app = production_app_with_localhost(saved_by: partner_admin)
    expect(first_partner_app).to_not be_valid
    expect(first_partner_app.errors[:redirect_uris]).to eq(
      ["'localhost' is not allowed on Production"],
    )

    expect(production_app_with_localhost(saved_by: logingov_admin)).to be_valid
    expect(production_app_with_localhost(saved_by: partner_admin)).to_not be_valid
  end
end
