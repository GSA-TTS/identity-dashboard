require 'rails_helper'

describe HostedForm do
  let(:form) { create(:hosted_form, :with_question) }

  def problems(**changes)
    form.assign_attributes(changes)
    form.validate
    form.errors.map(&:message)
  end

  it 'gets an ID that can go in a link, and belongs to whichever team has the configuration' do
    expect(form.uuid).to match(ApplicationRecord::UUID_REGEX)
    expect(form.team).to eq(form.service_provider.team)
    expect(form.team.hosted_forms).to eq([form])
  end

  it 'says what is wrong in whole sentences' do
    expect(problems(name: ' ')).to eq(['Give the form a name'])
    expect(problems(name: 'Form', service_provider: nil)).to eq(['Choose a configuration'])
    expect(problems(service_provider: create(:service_provider), retention_days: 91))
      .to eq(['Keep answers for 1 to 90 days'])
    expect(problems(retention_days: 'soon')).to eq(['Keep answers for 1 to 90 days'])
    expect(problems(retention_days: 1.5)).to eq(['Keep answers for 1 to 90 days'])
    expect(problems(retention_days: 1, acr_values: 'urn:acr.login.gov:other'))
      .to eq(['Choose who can send the form'])
  end

  it 'only takes what Login.gov verified from people who verified their identity' do
    expect(problems(shares: %w[email])).to be_empty
    expect(problems(shares: %w[email full_name])).to eq(
      ['Login.gov can only fill in an email address unless people have verified their identity'],
    )
    expect(problems(acr_values: HostedForm::VERIFIED)).to be_empty
  end

  it 'only asks for a verified identity where the configuration can' do
    form.service_provider.ial = 1

    expect(problems(acr_values: HostedForm::VERIFIED))
      .to eq(['This configuration isn’t set up for identity verification. Change its level of ' \
              'service, or let anyone with an account send the form'])
  end

  it 'keeps shares in one order and drops what it does not know' do
    form.update!(acr_values: HostedForm::VERIFIED, shares: ['email', '', 'bogus', 'full_name'])

    expect(form.shares).to eq(%w[full_name email])
    expect(form.prefill).to eq(%w[given_name family_name email])
  end

  describe 'versions' do
    let(:form) { create(:hosted_form, :published) }

    it 'knows when publishing again would give people something new' do
      expect(form).to_not be_changed_since_published

      question = form.questions.first
      question.update!(ask: 'Why did you move?')
      expect(form.reload).to be_changed_since_published

      form.latest_version.update!(form.to_version)
      expect(form.reload).to_not be_changed_since_published

      form.update!(sign_in_again: true)
      expect(form).to be_changed_since_published
    end

    it 'stays with its configuration once people have been told who it is for' do
      other = create(:service_provider, team: form.team)

      expect(problems(service_provider: other))
        .to eq(['The configuration can’t change once the form is published'])
    end

    it 'has a status that follows what the IdP has' do
      expect(build(:hosted_form).status).to eq('draft')
      expect(form.status).to eq('published')

      form.latest_version.update!(confirmed_at: nil)
      expect(form.status).to eq('unconfirmed')

      form.update!(retired_at: Time.zone.now)
      expect(form.status).to eq('retired')
    end

    it 'is in use until nothing that was sent can still be waiting' do
      expect(create(:hosted_form)).to_not be_in_use
      expect(form).to be_in_use

      form.update!(retired_at: 89.days.ago)
      expect(form).to be_in_use

      form.update!(retired_at: 91.days.ago)
      expect(form).to_not be_in_use
    end

    it 'keeps its configuration from being deleted while it is in use' do
      configuration = form.service_provider

      expect(configuration.destroy).to be(false)
      expect(configuration.errors.full_messages.sole).to include('Retire the form')

      form.update!(retired_at: 91.days.ago)
      expect(configuration.reload.destroy).to be_truthy
      expect(described_class.exists?(form.id)).to be(false)
    end
  end

  it 'moves a question up or down, and no further than the end' do
    first = form.questions.first
    second, third = create_list(:hosted_form_question, 2, hosted_form: form)
    form.questions.reset

    form.move_question(third, up: true)
    expect(form.questions).to eq([first, third, second])

    form.move_question(first, up: false)
    expect(form.questions).to eq([third, first, second])

    form.move_question(second, up: false)
    form.move_question(third, up: true)
    expect(form.reload.questions).to eq([third, first, second])
  end
end
