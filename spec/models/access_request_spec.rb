require 'rails_helper'

describe AccessRequest do
  let(:reviewer) { create(:user, :logingov_admin) }
  let(:access_request) { create(:access_request) }

  before { allow(IdentityConfig.store).to receive(:access_requests_enabled).and_return(true) }

  describe 'validations' do
    it 'requires each part of the form' do
      empty = described_class.new
      empty.valid?

      expect(empty.errors.attribute_names).to contain_exactly(
        :email, :name, :job_title, :government_name, :state, :website, :project
      )
    end

    it 'accepts only a web address as the website' do
      %w[javascript:alert(1) springfield.example.org http://localhost https://].each do |website|
        expect(build(:access_request, website:)).to_not be_valid, website
      end
      expect(build(:access_request, website: 'http://ci.springfield.or.us')).to be_valid
    end

    it 'allows one undecided request for each address' do
      expect(build(:access_request, email: access_request.email.upcase)).to_not be_valid

      access_request.decline(decline_reason: 'No', reviewer:)
      expect(build(:access_request, email: access_request.email)).to be_valid
    end
  end

  describe '#approve' do
    it 'adds the person, who can then create a team' do
      expect(access_request.approve(verification: 'Called', reviewer:)).to be(true)

      user = User.find_by!(email: access_request.email)
      expect(access_request.reload).to have_attributes(
        status: 'approved', user:, reviewer:, verification: 'Called',
      )
      expect(TeamPolicy.new(user, Team).create?).to be(true)
    end

    it 'uses the account of a person who already has one' do
      user = create(:user, email: access_request.email)
      access_request.approve(verification: 'Called', reviewer:)

      expect(access_request.user).to eq(user)
    end

    it 'needs to say how it was checked' do
      expect(access_request.approve(verification: ' ', reviewer:)).to be(false)

      expect(access_request.errors).to be_added(:verification, :blank)
      expect(access_request.reload).to be_pending
      expect(User.find_by(email: access_request.email)).to be_nil
    end

    it 'does not undo a decision that someone else just made' do
      opened_earlier = described_class.find(access_request.id)
      access_request.decline(decline_reason: 'No', reviewer:)

      expect { opened_earlier.approve(verification: 'Called', reviewer:) }
        .to raise_error(described_class::AlreadyDecided)
      expect(User.find_by(email: access_request.email)).to be_nil
    end
  end

  describe '#ask and #reply' do
    it 'waits for the answer, then for a review' do
      expect(access_request.ask(question: 'Which office?', reviewer:)).to be(true)
      expect(access_request).to be_question_asked

      expect(access_request.reply(answer: ' ')).to be(false)
      expect(access_request.reply(answer: 'Finance')).to be(true)
      expect(access_request.reload).to have_attributes(status: 'pending', answer: 'Finance')
    end

    it 'takes an answer only when there is a question' do
      expect { access_request.reply(answer: 'Hi') }.to raise_error(described_class::AlreadyDecided)
    end

    it 'needs a question' do
      expect(access_request.ask(question: '', reviewer:)).to be(false)
    end
  end

  it 'needs a reason to decline' do
    expect(access_request.decline(decline_reason: '', reviewer:)).to be(false)
    expect(access_request.reload).to be_pending
  end

  describe 'who can create a team' do
    def can_create?(user) = TeamPolicy.new(user, Team).create?

    it 'is only someone whose request is approved' do
      expect(can_create?(create(:access_request, :approved).user)).to be(true)

      user = create(:restricted_ic)
      expect(can_create?(user)).to be(false)
      create(:access_request, :declined, user:)
      create(:access_request, :question_asked, user:)
      expect(can_create?(user)).to be(false)
    end

    it 'is nobody new when the setting is off, or in production' do
      user = create(:access_request, :approved).user

      allow(IdentityConfig.store).to receive(:prod_like_env).and_return(true)
      expect(can_create?(user)).to be(false)
      allow(IdentityConfig.store).to receive_messages(
        prod_like_env: false, access_requests_enabled: false,
      )
      expect(can_create?(user)).to be(false)
    end
  end
end
