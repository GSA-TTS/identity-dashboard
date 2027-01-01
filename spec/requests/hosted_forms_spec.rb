require 'rails_helper'

describe 'Teams::HostedForms' do
  let(:team) { create(:team) }
  let!(:configuration) { create(:service_provider, :with_oidc_pkce, team:, ial: 2) }
  let(:issuer) { configuration.issuer }
  let(:partner_admin) { create(:team_membership, :partner_admin, team:).user }
  let(:partner_developer) { create(:team_membership, :partner_developer, team:).user }
  let(:partner_readonly) { create(:team_membership, :partner_readonly, team:).user }
  let(:logingov_admin) { create(:logingov_admin) }
  let(:idp) { FakeHostedFormsIdp.new }
  let(:form) { create(:hosted_form, :with_question, service_provider: configuration) }
  let(:question) { form.questions.first }
  let(:settings) do
    {
      name: 'Ask for a payment plan', service_provider_id: configuration.id,
      acr_values: HostedForm::VERIFIED, shares: ['', 'full_name'], retention_days: '30',
      sign_in_again: '0', notice: '', statement: ''
    }
  end

  before do
    allow(IdentityConfig.store).to receive(:hosted_forms_enabled).and_return(true)
    allow(IdpPublicKeys).to receive(:jwks) { idp.jwks }
    stub_request(:any, /idp.example.com/).to_rack(idp)
  end

  def publish(form)
    create(:hosted_form_key, team:) if team.hosted_form_keys.none?
    login_as(partner_admin)
    post publish_team_hosted_form_path(team, form.uuid)
  end

  def json
    JSON.parse(response.body, symbolize_names: true)
  end

  def send_json(method, path, body = nil)
    public_send(method, path, params: body, as: :json)
  end

  describe 'with the flag off' do
    it 'is not there' do
      allow(IdentityConfig.store).to receive(:hosted_forms_enabled).and_return(false)
      login_as(partner_admin)

      [
        team_hosted_forms_path(team), team_hosted_form_keys_path(team),
        team_hosted_form_path(team, form.uuid),
        team_hosted_form_submissions_path(team, form.uuid)
      ].each do |path|
        get path
        expect(response).to have_http_status(:not_found), path
      end
      post team_hosted_forms_path(team), params: { hosted_form: settings }
      expect(response).to have_http_status(:not_found)

      get team_path(team)
      expect(response).to have_http_status(:ok)
      expect(response.body).to_not include('Forms:')
    end
  end

  describe 'writing a form' do
    before { login_as(partner_admin) }

    it 'goes from the team page to a form that people can fill in' do
      get team_path(team)
      expect(response.body).to include('Forms: (0)', team_hosted_forms_path(team))

      get team_hosted_forms_path(team)
      expect(response.body).to include('This team has no forms yet', 'Your team needs a key')

      get new_team_hosted_form_path(team)
      expect(response.body).to include(CGI.escapeHTML(configuration.friendly_name))

      post team_hosted_forms_path(team), params: { hosted_form: settings }
      form = team.hosted_forms.sole
      expect(response).to redirect_to(team_hosted_form_path(team, form.uuid))
      expect(form).to have_attributes(
        name: 'Ask for a payment plan', service_provider: configuration, shares: %w[full_name],
        acr_values: HostedForm::VERIFIED, retention_days: 30, notice: nil
      )

      get new_team_hosted_form_question_path(team, form.uuid)
      expect(response).to have_http_status(:ok)
      post team_hosted_form_questions_path(team, form.uuid), params: {
        hosted_form_question: {
          kind: 'choice', ask: 'How often?', options_text: "Weekly\nMonthly", help: '',
          optional: '1'
        },
      }
      follow_redirect!
      expect(response.body).to include('How often?', 'Weekly · Monthly', 'howOften', 'Draft')
      expect(response.body).to_not include(t('teams.hosted_forms.show.link_heading'))

      publish(form)
      follow_redirect!
      expect(response.body).to include(
        'Version 1 is published', "http://localhost:3000/forms/#{form.uuid}", 'Retire this form'
      )
      published = JSON.parse(idp.forms.fetch(form.uuid).dig(:versions, 1, :definition))
      expect(published['fields'].pluck('name')).to eq(%w[name howOften])

      get team_hosted_form_version_path(team, form.uuid, 1)
      expect(response.parsed_body).to eq(published)
      expect(response.headers['Content-Disposition']).to include('ask-for-a-payment-plan-1.json')
    end

    it 'says what is wrong and keeps what was typed' do
      post team_hosted_forms_path(team), params: {
        hosted_form: settings.merge(name: '', notice: 'Kept', acr_values: HostedForm::ACCOUNT),
      }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include(
        'Give the form a name', 'can only fill in an email address', 'Kept', 'aria-invalid="true"'
      )
      expect(team.hosted_forms).to be_empty
    end

    it 'changes, moves and removes questions' do
      first = question
      second = create(:hosted_form_question, hosted_form: form, ask: 'Second?')

      get edit_team_hosted_form_question_path(team, form.uuid, second)
      expect(response.body).to include('Second?')
      patch team_hosted_form_question_path(team, form.uuid, second),
            params: { hosted_form_question: { ask: 'Changed?' } }
      expect(second.reload).to have_attributes(ask: 'Changed?', name: 'second')

      patch team_hosted_form_question_path(team, form.uuid, second),
            params: { hosted_form_question: { ask: 'What is your SSN?' } }
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include('The app won’t ask people to type')

      post move_team_hosted_form_question_path(team, form.uuid, second, direction: 'up')
      expect(form.reload.questions).to eq([second, first])

      delete team_hosted_form_question_path(team, form.uuid, second)
      expect(form.reload.questions).to eq([first])
    end

    it 'never makes a form for another team’s configuration' do
      other = create(:service_provider, :with_team)

      post team_hosted_forms_path(team),
           params: { hosted_form: settings.merge(service_provider_id: other.id) }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include('Choose a configuration')
    end

    it 'changes the settings, which people get after it is published again' do
      publish(form)
      get edit_team_hosted_form_path(team, form.uuid)
      expect(response.body).to include('People get these changes when you publish again')

      patch team_hosted_form_path(team, form.uuid), params: { hosted_form: { retention_days: 7 } }
      follow_redirect!
      expect(response.body).to include('Changes not published')
      expect(idp.forms.fetch(form.uuid)[:versions].keys).to eq([1])

      publish(form)
      expect(idp.forms.fetch(form.uuid).dig(:versions, 2, :retention_days)).to eq(7)
    end

    it 'deletes a draft, and retires a form that people may have sent' do
      draft = create(:hosted_form, service_provider: configuration)
      delete team_hosted_form_path(team, draft.uuid)
      expect(HostedForm.exists?(draft.id)).to be(false)

      publish(form)
      delete team_hosted_form_path(team, form.uuid)
      expect(flash[:error]).to include('can’t be deleted')
      expect(HostedForm.exists?(form.id)).to be(true)

      get retire_confirm_team_hosted_form_path(team, form.uuid)
      expect(response.body).to include('Nobody can start or send it after this')
      post retire_team_hosted_form_path(team, form.uuid)
      follow_redirect!
      expect(response.body).to include('The form is retired', 'Publish again')
      expect(idp.forms.fetch(form.uuid)[:retired]).to be(true)
    end

    it 'says so when the IdP does not answer, and tries again' do
      idp.outage = [503, {}]
      publish(form)
      expect(flash[:error]).to include('didn’t confirm version 1')

      get team_hosted_form_path(team, form.uuid)
      expect(response.body).to include('Version 1 not confirmed')
      post retire_team_hosted_form_path(team, form.uuid)
      expect(flash[:error]).to include('people can still send the form')

      idp.outage = nil
      publish(form)
      expect(flash[:success]).to include('Version 1 is published')
    end

    it 'needs a key first' do
      post publish_team_hosted_form_path(team, form.uuid)

      expect(flash[:error]).to include('Make your team’s key first')
      expect(idp.requests).to be_empty
    end

    it 'explains why a configuration with a form in use can’t be deleted' do
      publish(form)
      delete service_provider_path(configuration)

      expect(flash[:error]).to include('Retire the form')
      expect(ServiceProvider.exists?(configuration.id)).to be(true)
    end
  end

  describe 'keys' do
    let(:key) { SealedEnvelopes.new_key }
    let(:halves) do
      {
        seal: SealedEnvelopes.jwk(key).to_json,
        sign: SealedEnvelopes.jwk(SealedEnvelopes.new_key).to_json,
      }
    end

    def save_key(role, halves)
      put team_hosted_form_key_path(team, role), params: { hosted_form_key: halves }
    end

    it 'takes the public halves and gives them to the IdP wherever a form is published' do
      publish(form)
      old = idp.keys.fetch(issuer).sole[:kid]

      get edit_team_hosted_form_key_path(team, 'current')
      expect(response.body).to include('js-hosted-form-key', 'Keep the old file')
      save_key('current', halves)
      follow_redirect!

      kid = SealedEnvelopes.kid(SealedEnvelopes.jwk(key))
      expect(response.body).to include('sealed to the new key', kid.first(8), partner_admin.email)
      expect(idp.keys.fetch(issuer).sole[:kid]).to eq(kid)
      expect(kid).to_not eq(old)
    end

    it 'never takes a private key' do
      login_as(partner_admin)
      save_key('current', halves.merge(seal: SealedEnvelopes.jwk(key, private_half: true).to_json))

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include('Nothing was saved')
      expect(response.body).to_not include(SealedEnvelopes.jwk(key, private_half: true)[:d])
      expect(team.hosted_form_keys).to be_empty

      save_key('current', { seal: 'not JSON', sign: '[]' })
      expect(response).to have_http_status(:unprocessable_content)
      get edit_team_hosted_form_key_path(team, 'third')
      expect(response).to have_http_status(:not_found)
    end

    it 'warns until the IdP has the new key' do
      publish(form)
      idp.outage = [503, {}]
      save_key('spare', halves)
      expect(flash[:error]).to include('keep the old file')

      get team_hosted_form_path(team, form.uuid)
      expect(response.body).to include('Login.gov still has your old key')
      get team_hosted_form_keys_path(team)
      expect(response.body).to include('Send the key again')

      idp.outage = nil
      post push_team_hosted_form_keys_path(team)
      expect(flash[:success]).to eq('Login.gov has your keys.')
      expect(idp.keys.fetch(issuer).pluck(:role)).to eq(%i[current spare])
    end
  end

  describe 'the inbox' do
    let(:sent) { idp.send_form(form.uuid, answers: { reason: 'Moved house' }) }
    let(:path) { team_hosted_form_submissions_path(team, form.uuid) }

    before do
      publish(form)
      sent
      login_as(partner_developer)
    end

    it 'lists that something came, and nothing that was in it' do
      get path

      expect(response.body).to include(sent[:id], t('teams.hosted_form_submissions.index.open'))
      expect(response.body).to_not include(sent[:subject])
      expect(response.body).to_not include(sent[:envelopes].values.first[:ct])
      inbox = JSON.parse(Nokogiri::HTML(response.body).at('.js-hosted-form-inbox')['data-inbox'])
      expect(inbox).to include('issuer' => issuer, 'jwks' => [include('kid' => 'login-1')])
      expect(inbox['keys'].sole.keys).to eq(%w[kid role seal])

      get path, params: { status: 'acknowledged' }
      expect(response.body).to include('Nothing has been saved yet')
      get path, params: { status: 'started' }
      expect(response.body).to include(sent[:id])
    end

    it 'gives the browser everything it needs for one, still sealed' do
      get "#{path}/#{sent[:id]}", as: :json

      expect(json.keys).to eq(%i[submission messages definition jwks])
      expect(json[:submission]).to include(
        subject: sent[:subject], statement: sent[:statement],
        envelopes: JSON.parse(sent[:envelopes].to_json, symbolize_names: true)
      )
      expect(json[:definition]).to eq(form.latest_version.definition)
      expect(json[:messages]).to eq(messages: [], sent: [])
    end

    it 'deletes the IdP’s copy, and only the messages that were saved' do
      saved = idp.reply(sent, 'Any news?')
      send_json(:put, "#{path}/#{sent[:id]}/acknowledgement", { messages: [saved] })
      expect(response).to have_http_status(:conflict)
      expect(json).to eq(error: 'not_picked_up')

      get "#{path}/#{sent[:id]}", as: :json
      later = idp.reply(sent, 'One more thing')
      send_json(:put, "#{path}/#{sent[:id]}/acknowledgement", { messages: [saved, '../x'] })

      expect(response).to have_http_status(:ok)
      expect(sent).to include(status: 'acknowledged', envelopes: nil)
      expect(sent[:received].select { |message| message[:envelopes] }.pluck(:id)).to eq([later])
      get "#{path}/#{sent[:id]}", as: :json
      expect(response).to have_http_status(:gone)
      expect(json).to eq(error: 'acknowledged')
    end

    it 'passes on a sealed message, and gives back the ones so far' do
      message = { signed_by: 'kid', envelopes: { device: { v: 1 } }, copies: { kid: { v: 1 } } }
      id = SecureRandom.uuid
      send_json(:put, "#{path}/#{sent[:id]}/messages/#{id}", message)
      expect(response).to have_http_status(:created)
      expect(sent[:sent].sole).to include(id:, **message)

      get "#{path}/#{sent[:id]}/messages", as: :json
      expect(json[:sent].sole).to include(id:, copies: { kid: { v: 1 } })
    end

    it 'logs who did what to which one, and nothing sealed' do
      logged = []
      allow(EventLogger).to receive(:new).and_wrap_original do |original, **options|
        original.call(**options).tap do |logger|
          allow(logger).to receive(:track_event) { |name, properties| logged << [name, properties] }
        end
      end

      get "#{path}/#{sent[:id]}", as: :json
      send_json(:put, "#{path}/#{sent[:id]}/acknowledgement", { messages: [] })

      about = { form_id: form.uuid, submission_id: sent[:id], team_id: team.id }
      expect(logged).to include(
        ['partner_portal_hosted_form_picked_up', about],
        ['partner_portal_hosted_form_acknowledged', about],
      )
    end

    it 'says so when the IdP can’t be reached' do
      idp.outage = [503, {}]
      get path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('this list may not be complete')

      stub_request(:any, /idp.example.com/).to_timeout
      get "#{path}/#{sent[:id]}", as: :json
      expect(response).to have_http_status(:bad_gateway)
      get "#{path}/not-an-id", as: :json
      expect(response).to have_http_status(:not_found)
    end

    it 'still lists them when Login.gov’s keys can’t be had' do
      allow(IdpPublicKeys).to receive(:jwks).and_raise(Faraday::ConnectionFailed, 'down')

      get path
      expect(response.body).to include(sent[:id])
      get "#{path}/#{sent[:id]}", as: :json
      expect(json[:jwks]).to eq([])
    end
  end

  describe 'who can do what' do
    let(:sent) { idp.send_form(form.uuid, answers: {}) }

    before do
      publish(form)
      sent
    end

    def statuses(requests)
      requests.map do |method, path|
        public_send(method, path)
        response.status
      end
    end

    def changes
      [
        [:get, new_team_hosted_form_path(team)],
        [:post, team_hosted_forms_path(team)],
        [:get, edit_team_hosted_form_path(team, form.uuid)],
        [:patch, team_hosted_form_path(team, form.uuid)],
        [:delete, team_hosted_form_path(team, form.uuid)],
        [:post, publish_team_hosted_form_path(team, form.uuid)],
        [:get, retire_confirm_team_hosted_form_path(team, form.uuid)],
        [:post, retire_team_hosted_form_path(team, form.uuid)],
        [:get, new_team_hosted_form_question_path(team, form.uuid)],
        [:post, team_hosted_form_questions_path(team, form.uuid)],
        [:patch, team_hosted_form_question_path(team, form.uuid, question)],
        [:delete, team_hosted_form_question_path(team, form.uuid, question)],
        [:post, move_team_hosted_form_question_path(team, form.uuid, question)],
      ]
    end

    def key_changes
      [
        [:get, edit_team_hosted_form_key_path(team, 'current')],
        [:put, team_hosted_form_key_path(team, 'current')],
        [:post, push_team_hosted_form_keys_path(team)],
      ]
    end

    def pages
      [
        [:get, team_hosted_forms_path(team)],
        [:get, team_hosted_form_path(team, form.uuid)],
        [:get, team_hosted_form_version_path(team, form.uuid, 1)],
        [:get, team_hosted_form_keys_path(team)],
      ]
    end

    def handling
      one = team_hosted_form_submission_path(team, form.uuid, sent[:id])
      [
        [:get, one],
        [:put, "#{one}/acknowledgement"],
        [:get, "#{one}/messages"],
        [:put, "#{one}/messages/#{SecureRandom.uuid}"],
      ]
    end

    it 'lets a developer open what people sent, and change nothing else' do
      login_as(partner_developer)

      expect(statuses(pages)).to all(eq(200))
      expect(statuses(changes + key_changes)).to all(eq(401))
      expect(statuses(handling)).to all(be < 300)
    end

    it 'lets someone with read access see that something came, and not open it' do
      login_as(partner_readonly)

      expect(statuses(pages)).to all(eq(200))
      expect(statuses(changes + key_changes + handling)).to all(eq(401))
      get team_hosted_form_submissions_path(team, form.uuid)
      expect(response.body).to include('An admin or developer on this team can open them')
      expect(response.body).to_not include('js-open', 'hosted_form_key_file')
    end

    it 'keeps Login.gov’s admins away from the keys and the inbox' do
      login_as(logingov_admin)

      expect(statuses(pages)).to all(eq(200))
      expect(statuses(key_changes + handling)).to all(eq(401))
      get team_hosted_form_submissions_path(team, form.uuid)
      expect(response).to have_http_status(:unauthorized)
    end

    it 'hides it all from another team' do
      login_as(create(:team_membership, :partner_admin).user)

      expect(statuses(pages + changes + key_changes + handling)).to all(eq(404))
    end

    it 'hides another team’s form behind your own team' do
      membership = create(:team_membership, :partner_admin)
      login_as(membership.user)

      get team_hosted_form_path(membership.team, form.uuid)
      expect(response).to have_http_status(:not_found)
      get team_hosted_form_submission_path(membership.team, form.uuid, sent[:id])
      expect(response).to have_http_status(:not_found)
    end
  end
end
