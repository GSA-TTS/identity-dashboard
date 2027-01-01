# A form that people fill in on their phone and send to a team through Login.gov. This is the copy
# that staff edit. What people get is a HostedFormVersion, which publishing makes.
#
# A form belongs to a configuration, because the configuration's issuer is who Login.gov tells a
# person they are dealing with. The team is whichever one has the configuration.
class HostedForm < ApplicationRecord
  ACCOUNT = 'urn:acr.login.gov:auth-only'.freeze
  VERIFIED = 'urn:acr.login.gov:verified'.freeze

  # What a form can take from a person's Login.gov account, if they agree: the attributes it asks
  # for, and the fact that shows them in the form. The form schema has no fact for the last two, so
  # those reach the agency beside the form.
  SHARES = {
    'full_name' => { prefill: %w[given_name family_name], fact: 'FullName' },
    'birth_date' => { prefill: %w[birthdate], fact: 'BirthDate' },
    'address' => { prefill: %w[address], fact: 'MailingAddress' },
    'social_security_number' => {
      prefill: %w[social_security_number], fact: 'SocialSecurityNumber'
    },
    'phone' => { prefill: %w[phone] },
    'email' => { prefill: %w[email] },
  }.freeze

  # Everything else comes from identity verification.
  SHARES_WITHOUT_VERIFICATION = %w[email].freeze

  # The most the IdP allows, which is hosted_forms_max_retention_days there.
  MAX_RETENTION_DAYS = 90

  has_paper_trail on: %i[create update destroy]

  belongs_to :service_provider
  has_one :team, through: :service_provider
  has_many :questions, -> { order(:position, :id) },
           class_name: 'HostedFormQuestion', inverse_of: :hosted_form, dependent: :destroy
  # `versions` is PaperTrail's.
  has_many :published_versions, -> { order(:number) },
           class_name: 'HostedFormVersion', inverse_of: :hosted_form, dependent: :destroy

  before_validation :assign_uuid, on: :create
  before_validation :tidy

  validates :name, presence: true, length: { maximum: 200 }
  validates :notice, :statement, length: { maximum: 4000 }
  validates :acr_values, inclusion: { in: [ACCOUNT, VERIFIED] }
  validates :retention_days, numericality: { only_integer: true, in: 1..MAX_RETENTION_DAYS }
  validate :configuration_stays_once_published
  validate :configuration_allows_verification
  validate :shares_are_available

  def verified?
    acr_values == VERIFIED
  end

  def prefill
    SHARES.values_at(*shares).flat_map { |share| share[:prefill] }
  end

  def latest_version
    published_versions.last
  end

  def published?
    latest_version.present?
  end

  # Whether publishing now would give people anything new.
  def changed_since_published?
    return true if latest_version.nil?

    latest_version.slice(*HostedFormVersion::CONTENT) != to_version
  end

  # What the next version says.
  def to_version
    {
      definition: HostedFormDefinition.new(self).to_json,
      acr_values:,
      prefill:,
      retention_days:,
      sign_in_again:,
    }.with_indifferent_access
  end

  def status
    return 'retired' if retired_at
    return 'draft' unless published?

    latest_version.confirmed_at ? 'published' : 'unconfirmed'
  end

  # Whether the IdP can still have something for it. Once a form has been retired for the longest
  # that anything can wait there, it can't.
  def in_use?
    published? && (retired_at.nil? || retired_at > MAX_RETENTION_DAYS.days.ago)
  end

  def move_question(question, up:)
    ordered = questions.to_a
    from = ordered.index(question)
    to = (from + (up ? -1 : 1)).clamp(0, ordered.size - 1)
    ordered.insert(to, ordered.delete_at(from))
    transaction do
      ordered.each_with_index { |moved, position| moved.update!(position:) }
    end
    questions.reset
  end

  private

  def assign_uuid
    self.uuid ||= SecureRandom.uuid
  end

  def tidy
    self.shares = SHARES.keys & Array(shares)
    %i[name notice statement].each { |field| self[field] = self[field].to_s.strip.presence }
  end

  # The IdP won't let a form change hands, because people agreed to send it to this agency.
  def configuration_stays_once_published
    return if new_record? || !service_provider_id_changed? || !published?

    errors.add(:service_provider, :published)
  end

  def configuration_allows_verification
    return if !verified? || service_provider.nil? || service_provider.ial.to_i >= 2

    errors.add(:acr_values, :verification_not_allowed)
  end

  def shares_are_available
    return if verified? || (shares - SHARES_WITHOUT_VERIFICATION).empty?

    errors.add(:shares, :need_verification)
  end
end
