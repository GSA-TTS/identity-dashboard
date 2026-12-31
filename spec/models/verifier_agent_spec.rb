require 'rails_helper'

describe VerifierAgent do
  let(:team) { create(:team) }

  it 'is valid with an email, a location and an expiry within a year' do
    agent = build(:verifier_agent, team:)
    expect(agent).to be_valid
  end

  it 'assigns a uuid for the IdP push' do
    agent = create(:verifier_agent, team:)
    expect(agent.uuid).to match(VerifierAgent::UUID_FORMAT)
  end

  it 'needs an email or a Login.gov account UUID' do
    agent = build(:verifier_agent, team:, email: nil, login_uuid: nil)
    expect(agent).to_not be_valid
    expect(agent.errors[:base]).to include('Give the Login.gov account email or the account UUID')

    agent.login_uuid = SecureRandom.uuid.upcase
    expect(agent).to be_valid
    agent.validate
    expect(agent.login_uuid).to eq(agent.login_uuid.downcase)
  end

  it 'rejects a malformed account UUID and email' do
    expect(build(:verifier_agent, team:, login_uuid: 'not-a-uuid')).to_not be_valid
    expect(build(:verifier_agent, team:, email: 'nope')).to_not be_valid
  end

  it 'needs a location ID of safe characters' do
    expect(build(:verifier_agent, team:, location_id: '')).to_not be_valid
    expect(build(:verifier_agent, team:, location_id: 'LOC 1<')).to_not be_valid
  end

  it 'keeps the expiry after today and at most a year away' do
    expect(build(:verifier_agent, team:, expires_at: 1.minute.ago)).to_not be_valid
    expect(build(:verifier_agent, team:, expires_at: 13.months.from_now)).to_not be_valid
    expect(build(:verifier_agent, team:, expires_at: 1.year.from_now)).to be_valid
  end

  it 'needs an assessment passed within the last year' do
    expect(build(:verifier_agent, team:, trained_on: nil)).to_not be_valid
    expect(build(:verifier_agent, team:, trained_on: 1.day.from_now)).to_not be_valid
    expect(build(:verifier_agent, team:, trained_on: 366.days.ago)).to_not be_valid
    expect(build(:verifier_agent, team:, trained_on: 365.days.ago)).to be_valid
  end

  it 'knows when training lapsed' do
    agent = create(:verifier_agent, team:)
    expect(agent).to_not be_training_expired
    travel_to(agent.trained_until + 1.day) { expect(agent).to be_training_expired }
  end

  it 'lists only unexpired agents as active' do
    active = create(:verifier_agent, team:)
    expired = create(:verifier_agent, team:)
    expired.update_column(:expires_at, 1.day.ago) # rubocop:disable Rails/SkipsModelValidations
    expect(VerifierAgent.active).to eq([active])
    expect(expired.reload).to be_expired
  end

  it 'pushes only what the IdP needs' do
    agent = create(:verifier_agent, team:, login_uuid: nil)
    expect(agent.to_push.keys).to eq(
      %i[id name email login_uuid location_id expires_at trained_on],
    )
    expect(agent.to_push[:id]).to eq(agent.uuid)
    expect(agent.to_push[:login_uuid]).to be_nil
  end

  it 'keeps an audit trail of adds and removals', :versioning do
    agent = create(:verifier_agent, team:)
    agent.destroy!
    expect(PaperTrail::Version.where(item_type: 'VerifierAgent', item_id: agent.id).pluck(:event))
      .to eq(%w[create destroy])
  end
end
