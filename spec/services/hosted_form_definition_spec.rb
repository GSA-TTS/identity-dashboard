require 'rails_helper'

describe HostedFormDefinition do
  let(:form) do
    create(
      :hosted_form, :verified,
      name: 'Ask for a payment plan', notice: 'Privacy Act statement', statement: 'This is true.'
    )
  end
  let(:definition) { JSON.parse(described_class.new(form).to_json) }

  before do
    create(:hosted_form_question, hosted_form: form, ask: 'How much can you pay?', kind: 'number')
    create(:hosted_form_question, hosted_form: form, ask: 'When?', kind: 'date', optional: true)
  end

  it 'is the form in the published schema, with what Login.gov fills in first' do
    expect(definition).to eq(
      '$schema' => 'https://slavingia.github.io/gsa/schema/form.v1.json',
      'name' => 'Ask for a payment plan',
      'sign' => 'This is true.',
      'notice' => 'Privacy Act statement',
      'fields' => [
        { 'type' => 'fact', 'fact' => 'FullName', 'name' => 'name', 'ask' => 'Your full name' },
        {
          'type' => 'fact', 'fact' => 'SocialSecurityNumber', 'name' => 'ssn',
          'ask' => 'Your Social Security number'
        },
        { 'name' => 'howMuchCanYouPay', 'type' => 'number', 'ask' => 'How much can you pay?' },
        { 'name' => 'when', 'type' => 'date', 'ask' => 'When?', 'optional' => true },
      ],
    )
  end

  # Login.gov sends these beside the answers, because the schema has no fact for them.
  it 'leaves out an email address and a phone number' do
    form.update!(shares: %w[phone email])

    expect(definition['fields'].pluck('type')).to eq(%w[number date])
  end

  it 'leaves out what was left empty' do
    form.update!(notice: '', statement: ' ')

    expect(definition.keys).to eq(%w[$schema name fields])
  end
end
