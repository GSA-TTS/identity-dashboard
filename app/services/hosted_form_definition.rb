# Writes a HostedForm in the published form schema, which is what the IdP keeps and the app draws.
# https://slavingia.github.io/gsa/schema/ describes it.
class HostedFormDefinition
  SCHEMA = 'https://slavingia.github.io/gsa/schema/form.v1.json'.freeze

  # Facts come first. Each has the name its value gets in the data, and the words the person sees.
  FACTS = {
    'FullName' => { name: 'name', ask: 'Your full name' },
    'BirthDate' => { name: 'birthDate', ask: 'Your date of birth' },
    'MailingAddress' => { name: 'address', ask: 'Your address' },
    'SocialSecurityNumber' => { name: 'ssn', ask: 'Your Social Security number' },
  }.freeze
  FACT_NAMES = FACTS.values.pluck(:name).freeze

  def initialize(hosted_form)
    @hosted_form = hosted_form
  end

  def to_h
    {
      '$schema': SCHEMA,
      name: hosted_form.name,
      sign: hosted_form.statement,
      notice: hosted_form.notice,
      fields:,
    }.compact
  end

  def to_json(*)
    JSON.generate(to_h)
  end

  def fields
    facts + hosted_form.questions.map(&:to_field)
  end

  private

  attr_reader :hosted_form

  def facts
    HostedForm::SHARES.values_at(*hosted_form.shares).filter_map { |share| share[:fact] }
      .map { |fact| { type: 'fact', fact:, **FACTS.fetch(fact) } }
  end
end
