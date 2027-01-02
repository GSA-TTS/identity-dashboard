require 'rails_helper'

describe 'Access requests' do
  include ActiveJob::TestHelper

  let(:enabled) { true }
  let(:page) { Capybara.string(response.body) }
  let(:emails) { ['robin@example.com', 'clerk@springfield.example.org'] }
  let(:form) do
    attributes_for(:access_request).except(:email).merge(email: 'clerk@springfield.example.org')
  end

  before do
    allow(IdentityConfig.store).to receive_messages(
      access_requests_enabled: enabled, access_request_usual_wait: '4 business days',
    )
    OmniAuth.config.test_mode = true
    OmniAuth.config.add_mock(
      :logindotgov,
      uid: 'abc',
      info: { email: emails.first, all_emails: emails, uuid: SecureRandom.uuid },
      credentials: { id_token: 'token' },
    )
  end

  after do
    OmniAuth.config.mock_auth.delete(:logindotgov)
    OmniAuth.config.test_mode = false
  end

  # What Login.gov sends back after someone signs in
  def sign_in_with_login_gov
    get '/auth/logindotgov/callback'
  end

  def send_request(**changes)
    post access_request_submission_path, params: { access_request: form.merge(changes) }
  end

  def sent_emails(&)
    perform_enqueued_jobs(&)
    ActionMailer::Base.deliveries
  end

  describe 'the page for someone without an account' do
    it 'has the form, with the addresses Login.gov verified' do
      sign_in_with_login_gov
      expect(response).to redirect_to(users_none_url)
      follow_redirect!

      expect(page).to have_field(t('access_requests.fields.government_name'))
      expect(page).to have_select(
        t('access_requests.fields.email'), options: emails
      )
      expect(page).to have_content('This usually takes 4 business days.')
    end

    it 'only offers the address of an account that is already there without a team' do
      create(:user, email: 'robin@example.com')
      sign_in_with_login_gov
      follow_redirect!

      expect(page).to have_select(
        t('access_requests.fields.email'), options: ['robin@example.com']
      )
    end

    it 'has no form for someone who did not sign in' do
      get users_none_path
      expect(page).to_not have_css('form')

      expect { send_request }.to_not change { AccessRequest.count }
      expect(response).to redirect_to(users_none_path)
    end

    it 'has no form an hour after they signed in' do
      sign_in_with_login_gov
      travel_to(61.minutes.from_now) do
        get users_none_path
        expect(page).to_not have_css('form')
      end
    end

    context 'when the setting is off' do
      let(:enabled) { false }

      it 'is as it was before' do
        sign_in_with_login_gov
        follow_redirect!
        expect(page).to_not have_css('form')
        expect(page).to have_link(href: 'https://login.gov/partners/business-inquiries/')

        expect { send_request }.to_not change { AccessRequest.count }
      end
    end
  end

  describe 'sending a request' do
    before { sign_in_with_login_gov }

    it 'saves it, sends an email, and says what happens next' do
      emails_sent = sent_emails { send_request }

      expect(AccessRequest.sole).to have_attributes(form.merge(status: 'pending', user: nil))
      expect(emails_sent.sole.to).to eq(['clerk@springfield.example.org'])
      follow_redirect!
      expect(page).to have_css('h2', text: t('access_requests.status.pending.heading'))
      expect(page).to_not have_css('form')
      expect(User.find_by(email: form[:email])).to be_nil
    end

    it 'never takes an address that Login.gov did not verify' do
      send_request(email: 'mayor@springfield.example.org')

      expect(AccessRequest.sole.email).to eq('robin@example.com')
    end

    it 'refuses anything that is for staff to decide' do
      send_request(status: 'approved')

      expect(response).to have_http_status(:unauthorized)
      expect(AccessRequest.count).to eq(0)
    end

    it 'shows what needs to be corrected' do
      send_request(website: 'not a website', state: '')

      expect(response).to have_http_status(:unprocessable_content)
      expect(page).to have_css('.usa-error-message', count: 2)
      expect(page).to have_field(
        t('access_requests.fields.government_name'), with: 'City of Springfield'
      )
    end

    it 'takes one request at a time' do
      send_request

      expect { send_request(email: 'robin@example.com') }.to_not change { AccessRequest.count }
    end

    it 'takes the answer to a question' do
      access_request = create(:access_request, :question_asked, email: form[:email])
      get users_none_path
      expect(page).to have_content(access_request.question)
      patch access_request_submission_path, params: { access_request: { answer: 'Finance' } }

      expect(access_request.reload).to have_attributes(status: 'pending', answer: 'Finance')
    end

    it 'shows why a request was declined, and takes no answer' do
      access_request = create(:access_request, :declined, email: form[:email])
      patch access_request_submission_path, params: { access_request: { answer: 'Please' } }
      follow_redirect!

      expect(page).to have_content(access_request.decline_reason)
      expect(access_request.reload).to be_declined
    end

    it "does not show someone else's request" do
      create(:access_request, government_name: 'City of Shelbyville')
      get users_none_path

      expect(page).to_not have_content('Shelbyville')
    end

    it 'lets someone who was approved and then removed ask again' do
      create(:access_request, :approved, email: form[:email]).user.destroy
      sign_in_with_login_gov
      follow_redirect!

      expect(page).to have_field(t('access_requests.fields.government_name'))
    end
  end

  describe 'reviewing' do
    let!(:access_request) { create(:access_request, email: 'clerk@springfield.example.org') }

    def review(action, **)
      post([action, access_request].then { |a| polymorphic_path(a) },
                                      params: { access_request: { ** } })
    end

    context 'with an admin' do
      let(:admin) { create(:user, :logingov_admin) }

      before { login_as(admin) }

      it 'lists requests' do
        create(:access_request, :declined, government_name: 'City of Shelbyville')
        get access_requests_path

        expect(page.all('table').map { |table| table.find('tbody th').text.strip })
          .to eq(['City of Springfield', 'City of Shelbyville'])
      end

      it 'approves, and the person can sign in and open the team form' do
        emails_sent = sent_emails { review(:approve, verification: 'Called') }
        expect(emails_sent.sole.subject).to start_with('You now have access')
        expect(access_request.reload).to have_attributes(status: 'approved', reviewer: admin)

        logout
        get root_path
        sign_in_with_login_gov
        expect(response).to redirect_to(root_path)
        get new_team_path
        expect(response).to have_http_status(:ok)
      end

      it 'does not approve without saying how it was checked' do
        review(:approve, verification: '')

        expect(response).to have_http_status(:unprocessable_content)
        expect(page).to have_css('#approve_form .usa-error-message')
        expect(page).to have_css('#decline_form')
        expect(access_request.reload).to be_pending
      end

      it 'asks a question' do
        emails_sent = sent_emails { review(:ask, question: 'Which <office>?') }

        expect(access_request.reload).to be_question_asked
        expect(emails_sent.sole.html_part.body.to_s).to include('Which &lt;office&gt;?')
        expect(emails_sent.sole.text_part.body.to_s).to include('Which <office>?')
      end

      it 'declines with a reason' do
        emails_sent = sent_emails { review(:decline, decline_reason: 'No such city') }

        expect(access_request.reload).to be_declined
        expect(emails_sent.sole.text_part.body.to_s).to include('No such city')
      end

      it 'says when someone else decided first' do
        access_request.decline(decline_reason: 'No', reviewer: admin)
        emails_sent = sent_emails { review(:approve, verification: 'Called') }
        follow_redirect!

        expect(page).to have_content(t('access_requests.review.already_decided'))
        expect(emails_sent).to be_empty
        expect(User.find_by(email: access_request.email)).to be_nil
      end

      it 'escapes what the person wrote' do
        access_request.update!(project: '<script>alert(1)</script>')
        get access_request_path(access_request)

        expect(response.body).to include('&lt;script&gt;alert(1)')
      end

      it 'is not there when the setting is off' do
        allow(IdentityConfig.store).to receive(:access_requests_enabled).and_return(false)
        review(:approve, verification: 'Called')
        expect(response).to have_http_status(:unauthorized)

        get users_path
        expect(page).to_not have_link(href: access_requests_path)
      end
    end

    it 'lets read-only staff look but not decide' do
      login_as(create(:user, :logingov_readonly))
      get access_request_path(access_request)
      expect(page).to have_content('City of Springfield')
      expect(page).to_not have_css('#approve_form')

      review(:approve, verification: 'Called')
      expect(response).to have_http_status(:unauthorized)
      expect(access_request.reload).to be_pending
    end

    it 'is not for partners' do
      login_as(create(:user, :partner_admin))

      get access_requests_path
      expect(response).to have_http_status(:unauthorized)
      review(:approve, verification: 'Called')
      expect(response).to have_http_status(:unauthorized)
    end
  end
end
