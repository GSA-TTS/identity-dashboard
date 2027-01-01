# One question in a HostedForm, in the shape of a field in the form schema.
class HostedFormQuestion < ApplicationRecord
  # The names of the field types in the schema.
  KINDS = %w[text choice date number yesno].freeze
  MAX_PER_FORM = 200
  MAX_OPTIONS = 100

  # Nobody should learn to type these into a form, so the app won't show a form that asks for one.
  NEVER_ASKED =
    /\bssn\b|social security (number|no)|password|passcode|\bpin\b|(account|routing|card) number/i

  # The app gives a field's name to JavaScript, which has its own use for these.
  NAMES_IN_USE = %w[constructor hasOwnProperty isPrototypeOf propertyIsEnumerable toLocaleString
                    toString valueOf].freeze

  has_paper_trail on: %i[create update destroy]

  belongs_to :hosted_form, inverse_of: :questions

  before_validation :tidy
  before_validation :assign_name, on: :create
  before_validation :assign_position, on: :create

  validates :kind, inclusion: { in: KINDS }
  validates :ask, presence: true, length: { maximum: 300 }
  validates :help, length: { maximum: 500 }
  validates :name, format: { with: /\A[a-zA-Z]\w*\z/ }, uniqueness: { scope: :hosted_form_id }
  validate :asks_nothing_secret
  validate :enough_options
  validate :form_has_room, on: :create

  # How staff write the choices: one on each line.
  def options_text
    options.join("\n")
  end

  def options_text=(text)
    self.options = text.to_s.lines
  end

  def to_field
    {
      name:,
      type: kind,
      ask:,
      help:,
      optional: optional || nil,
      options: (options if kind == 'choice'),
    }.compact
  end

  private

  def tidy
    self.ask = ask.to_s.squish.presence
    self.help = help.to_s.strip.presence
    self.options = kind == 'choice' ? options.map(&:squish).compact_blank.uniq : []
  end

  # What the answer is called in the data. It comes from the first wording and then stays, so an
  # agency's data keeps its columns when the wording changes.
  def assign_name
    return if name.present?

    words = I18n.transliterate(ask.to_s).sub(/\A[^a-z]+/i, '').scan(/[a-z0-9]+/i).first(6)
    base = words.join('_').downcase.camelize(:lower).first(40).presence || 'answer'
    taken = hosted_form.questions.pluck(:name) + NAMES_IN_USE + HostedFormDefinition::FACT_NAMES
    self.name = ([base] + (2..).lazy.map { |n| "#{base}#{n}" }.first(taken.size + 1))
      .find { |candidate| taken.exclude?(candidate) }
  end

  def assign_position
    self.position ||= hosted_form.questions.maximum(:position).to_i + 1
  end

  def asks_nothing_secret
    return if %w[yesno choice date].include?(kind)

    errors.add(:ask, :never_asked) if NEVER_ASKED.match?(ask.to_s)
  end

  def enough_options
    return if kind != 'choice'

    errors.add(:options, :too_few) if options.size < 2
    errors.add(:options, :too_many, count: MAX_OPTIONS) if options.size > MAX_OPTIONS
    errors.add(:options, :too_long_each) if options.any? { |option| option.length > 200 }
  end

  def form_has_room
    return if hosted_form.questions.count < MAX_PER_FORM

    errors.add(:base, :too_many_questions, count: MAX_PER_FORM)
  end
end
