require 'rails_helper'
require 'axe-rspec'

feature 'Forms', :js do
  let(:team) { create(:team) }
  let!(:configuration) { create(:service_provider, :with_oidc_pkce, team:, ial: 2) }
  let(:partner_admin) { create(:team_membership, :partner_admin, team:).user }
  let(:idp) { FakeHostedFormsIdp.new }
  let(:downloads) { Dir.mktmpdir }

  before do
    allow(IdentityConfig.store).to receive(:hosted_forms_enabled).and_return(true)
    allow(IdpPublicKeys).to receive(:jwks) { idp.jwks }
    stub_request(:any, /idp.example.com/).to_rack(idp)
    login_as(partner_admin)
    page.driver.browser.download_path = downloads
  end

  after { FileUtils.rm_rf(downloads) }

  # Each step asks the IdP for something and then works with keys in the browser, which takes longer
  # than the usual wait on a busy machine.
  around { |example| Capybara.using_wait_time(20) { example.run } }

  # These checks look for things that most pages don't have, and would wait the whole time for each.
  # The page is there by now, so they don't wait.
  def expect_no_accessibility_violations
    using_wait_time(0) { expect_page_to_have_no_accessibility_violations(page) }
  end

  # Waits for a file that the browser saves, and gives its path.
  def downloaded(pattern)
    path = nil
    Timeout.timeout(15) { sleep 0.1 until (path = Dir[File.join(downloads, pattern)].first) }
    path
  end

  def make_key(role)
    visit edit_team_hosted_form_key_path(team, role)
    expect_no_accessibility_violations
    click_on 'Use this key'
    expect(page).to have_content('Make a key first.')
    click_on 'Make a key'
    expect(page).to have_content('Save the file next')
    click_on 'Use this key'
    expect(page).to have_content('Save the key file first')
    click_on 'Save the key file'
    path = downloaded("*-#{role}-*.json")
    click_on 'Use this key'
    expect(page).to have_content('What people send from now on is sealed')
    path
  end

  def form_with_answers
    form = create(:hosted_form, :verified, service_provider: configuration, name: 'Payment plan')
    create(:hosted_form_question, hosted_form: form, ask: 'How much can you pay?', kind: 'number')
    create(:hosted_form_question, hosted_form: form, ask: 'Anything else?', optional: true)
    visit team_hosted_form_path(team, form.uuid)
    click_on 'Publish'
    expect(page).to have_content('Version 1 is published')
    form
  end

  def send_form(form, **)
    idp.send_form(
      form.uuid,
      answers: { howMuchCanYouPay: 40, anythingElse: '<b>Thanks</b>' },
      identity: {
        given_name: 'FAKEY', family_name: 'MCFAKERSON', social_security_number: '900661234',
        email: 'fakey@example.com'
      }, **
    )
  end

  scenario 'a team makes its keys, opens what someone sent, asks a question and saves it all' do
    key = make_key('current')
    spare = make_key('spare')
    expect(JSON.parse(File.read(key)).keys).to eq(%w[about v kid seal sign])
    expect(HostedFormKey.pluck(:seal, :sign).flatten.map(&:keys)).to all(eq(%w[kty crv x y]))

    form = form_with_answers
    expect(page).to have_content('Login.gov fills in: Full name, Social Security number.')
    expect_no_accessibility_violations
    sent = send_form(form)

    click_on 'Open inbox'
    expect(page).to have_content('Key in use')
    expect_no_accessibility_violations
    click_on 'Open'
    expect(page).to have_content('Choose the key file that this is sealed to')

    attach_file 'Your team’s key file', downloads_junk
    expect(page).to have_content('That file isn’t a key')
    # The spare opens it too, in case the other one is lost.
    attach_file 'Your team’s key file', spare
    expect(page).to have_content('Ready to open what is sealed to')
    received = find(".js-row[data-id='#{sent[:id]}'] th").text
    click_on 'Open'

    within('.js-reader') do
      # The browser wrote this time, and the server wrote the one in the list.
      expect(page).to have_css('h2', exact_text: "Received #{received}")
      expect(page).to have_content('FAKEY')
      expect(page).to have_content('•••-••-1234')
      expect(page).to_not have_content('900-66-1234')
      click_on 'Show'
      expect(page).to have_content('900-66-1234')
      expect(page).to have_content("How much can you pay?\n40")
      # What a person wrote is never markup.
      expect(page).to have_content('<b>Thanks</b>')
      expect(page).to have_content('Login.gov verified who this person is')
    end
    expect_no_accessibility_violations

    within('.js-reader') do
      expect(page).to_not have_css('.usa-error-message')
      click_on 'Seal and send'
      expect(page).to have_css('.usa-error-message', text: 'Write something first')
      fill_in 'Message', with: 'Can you start in May?'
      fill_in 'Choices they can pick from', with: "Yes\nNo"
      click_on 'Seal and send'
      expect(page).to have_content("Your team asked\nCan you start in May?")
    end
    expect(page).to have_content('Login.gov tells them that there is a message')
    expect(idp.read_messages(sent)).to eq(
      [{ kind: 'question', ask: 'Can you start in May?', replies: %w[Yes No] }],
    )

    idp.reply(sent, 'Yes')
    click_on 'Delete Login.gov’s copy', match: :first
    expect(page).to have_content('Save a sealed copy first')

    visit current_path
    expect(page).to have_content('1 reply')
    attach_file 'Your team’s key file', key
    check "select_#{sent[:id]}", allow_label_click: true
    click_on 'Save sealed copies'
    expect(page).to have_content('Saved: 1.')
    copy = downloaded('*-sealed.json')
    expect(File.read(copy)).to_not include('FAKEY', '900661234', 'start in May')

    click_on 'Delete Login.gov’s copies'
    expect(page).to have_css('.js-confirm')
    expect_no_accessibility_violations
    within('.js-confirm') { click_on 'Delete Login.gov’s copies' }
    expect(page).to have_content('Deleted from Login.gov: 1.')
    expect(sent).to include(status: 'acknowledged', envelopes: nil)

    visit team_hosted_form_submissions_path(team, form.uuid, status: 'acknowledged')
    attach_file 'Your team’s key file', key
    attach_file 'Saved file', copy
    click_on 'Open what was received'
    within('.js-reader') do
      expect(page).to have_content("They wrote\nYes")
      expect(page).to have_content('Their phone has it')
      choose 'Tell them what you decided', allow_label_click: true
      choose 'Approve', allow_label_click: true
      fill_in 'Message', with: 'You can start in May.'
      click_on 'Seal and send'
      expect(page).to have_content("Your team decided\nApproved. You can start in May.")
    end
    expect(idp.read_messages(sent)).to eq(
      [{ kind: 'decision', allowed: true, why: 'You can start in May.' }],
    )
  end

  scenario 'a page that was tampered with on the way is not shown' do
    key = make_key('current')
    form = form_with_answers
    sent = send_form(form)
    other = send_form(form)
    sent[:envelopes] = other[:envelopes]

    click_on 'Open inbox'
    attach_file 'Your team’s key file', key
    click_on 'Open', match: :first

    expect(page).to have_content('doesn’t match it, so don’t rely on it')
    expect(page).to_not have_css('.js-reader', visible: :visible)
  end

  scenario 'the other pages have no accessibility violations' do
    visit team_hosted_forms_path(team)
    expect(page).to have_content('This team has no forms yet.')
    expect_no_accessibility_violations

    create(:hosted_form_key, team:)
    form = create(:hosted_form, :verified, :published, service_provider: configuration)
    [
      team_hosted_forms_path(team),
      new_team_hosted_form_path(team),
      edit_team_hosted_form_path(team, form.uuid),
      new_team_hosted_form_question_path(team, form.uuid),
      edit_team_hosted_form_question_path(team, form.uuid, form.questions.first),
      retire_confirm_team_hosted_form_path(team, form.uuid),
      team_hosted_form_keys_path(team),
    ].each do |path|
      visit path
      expect(page).to have_current_path(path)
      expect_no_accessibility_violations
    end

    visit new_team_hosted_form_path(team)
    click_on 'Create form'
    expect(page).to have_css('.usa-alert--error')
    expect_no_accessibility_violations
  end

  def downloads_junk
    File.join(downloads, 'junk.json').tap { |path| File.write(path, '{"v":1}') }
  end
end
