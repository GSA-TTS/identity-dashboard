require 'rails_helper'

describe HostedFormQuestion do
  let(:form) { create(:hosted_form) }

  def question(**)
    described_class.new(hosted_form: form, kind: 'text', **)
  end

  def problems(...)
    question(...).tap(&:validate).errors.map(&:message)
  end

  it 'names its answer after the first wording, and keeps that name' do
    asked = question(ask: '  What is your new   address, if you moved this year? ')
    asked.save!
    expect(asked.ask).to eq('What is your new address, if you moved this year?')
    expect(asked.name).to eq('whatIsYourNewAddressIf')

    asked.update!(ask: 'Where do you live?')
    expect(asked.name).to eq('whatIsYourNewAddressIf')
  end

  it 'gives every answer a name of its own that data and JavaScript can use' do
    names = [
      'Reason', 'Reason?', 'REASON', 'Value of', 'Name', '2 or more people?', '¿Cuántos años?',
      '???'
    ].map { |ask| question(ask:).tap(&:save!).name }

    expect(names).to eq(%w[reason reason2 reason3 valueOf2 name2 orMorePeople cuantosAnos answer])
  end

  it 'puts new questions last' do
    asked = Array.new(3) { |n| question(ask: "Question #{n}").tap(&:save!) }

    expect(form.questions.reload).to eq(asked)
  end

  it 'takes choices one on each line' do
    asked = question(
      kind: 'choice', ask: 'Pick one', options_text: " Yes \r\n\r\nNo\nNo\n Maybe  so",
    )
    asked.save!

    expect(asked.options).to eq(['Yes', 'No', 'Maybe so'])
    expect(asked.options_text).to eq("Yes\nNo\nMaybe so")

    asked.update!(kind: 'text')
    expect(asked.options).to be_empty
  end

  it 'says what is wrong in whole sentences' do
    expect(problems(ask: ' ')).to eq(['Write the question'])
    expect(problems(ask: 'Pick one', kind: 'choice', options_text: 'Only'))
      .to eq(['Write at least two choices, one on each line'])
    expect(problems(ask: 'Pick one', kind: 'choice', options_text: (1..101).to_a.join("\n")))
      .to eq(['Write 100 choices or fewer'])
    expect(problems(ask: 'Draw', kind: 'drawing')).to eq(['Choose a kind of answer'])
  end

  it 'never asks anyone to type a secret' do
    ['What is your SSN?', 'Social Security number', 'Your password', 'Bank account number',
     'Enter your PIN'].each do |ask|
      expect(problems(ask:).sole).to start_with('The app won’t ask people to type')
    end
    expect(problems(ask: 'Do you have a Social Security number?', kind: 'yesno')).to be_empty
    expect(problems(ask: 'Which pin did you wear? Spinning counts too')).to_not be_empty
    expect(problems(ask: 'Is it spinning?')).to be_empty
  end

  it 'stops at as many questions as a form can have' do
    stub_const('HostedFormQuestion::MAX_PER_FORM', 2)
    2.times { |n| question(ask: "Question #{n}").save! }

    expect(problems(ask: 'One more')).to eq(['A form can have up to 2 questions'])
    expect(form.questions.reload.first).to be_valid
  end

  it 'is written the way the form schema has it' do
    asked = question(ask: 'Pick one', kind: 'choice', options_text: "A\nB", help: ' Just one ',
                     optional: true)
    asked.validate

    expect(asked.to_field).to eq(
      name: 'pickOne', type: 'choice', ask: 'Pick one', help: 'Just one', optional: true,
      options: %w[A B]
    )
    expect(question(ask: 'When?', kind: 'date').tap(&:validate).to_field)
      .to eq(name: 'when', type: 'date', ask: 'When?')
  end
end
