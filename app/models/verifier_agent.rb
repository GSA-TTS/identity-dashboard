# A VerifierAgent is one named employee whom a team's agency has authorized to
# verify a person in front of them with the Login with America app. The team's
# full roster is pushed to the IdP after every change (`VerifierAgentRosterPusher`),
# and the IdP refuses an agent as soon as they leave the roster or expire.
class VerifierAgent < ApplicationRecord
  MAX_TERM = 1.year
  # NIST SP 800-63A-4 section 3.12: agents are assessed on comparing faces, and
  # "SHALL be reassessed on an annual basis". The IdP applies the same term.
  TRAINING_TERM = 365.days
  UUID_FORMAT = /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i

  has_paper_trail on: %i[create update destroy], ignore: %i[linked pushed_at updated_at]

  belongs_to :team, foreign_key: 'group_id', inverse_of: :verifier_agents
  belongs_to :created_by, class_name: 'User', optional: true

  before_validation :assign_uuid, on: :create
  before_validation :normalize

  validates :name, presence: true, length: { maximum: 128 }
  validates :location_id, presence: true, length: { maximum: 64 },
                          format: { with: /\A[A-Za-z0-9._-]+\z/, allow_blank: true }
  validates :email, length: { maximum: 255 },
                    format: { with: URI::MailTo::EMAIL_REGEXP, allow_blank: true }
  validates :login_uuid, format: { with: UUID_FORMAT, allow_blank: true }
  validates :expires_at, presence: true
  validates :trained_on, presence: true
  validate :email_or_login_uuid
  validate :training_current, if: -> { trained_on.present? && (new_record? || trained_on_changed?) }
  validate :expiry_in_range, if: -> { expires_at.present? && (new_record? || expires_at_changed?) }

  scope :active, -> { where('expires_at > ?', Time.zone.now) }

  def expired?
    expires_at <= Time.zone.now
  end

  def trained_until
    trained_on + TRAINING_TERM
  end

  # Until a new assessment is recorded, the IdP refuses the agent.
  def training_expired?
    trained_until < Time.zone.today
  end

  # The shape the IdP expects for one agent (CONTRACT section 1).
  def to_push
    {
      id: uuid,
      name:,
      email: email.presence,
      login_uuid: login_uuid.presence,
      location_id:,
      expires_at: expires_at.utc.iso8601,
      trained_on: trained_on.iso8601,
    }
  end

  private

  def assign_uuid
    self.uuid ||= SecureRandom.uuid
  end

  def normalize
    %i[email login_uuid name location_id].each do |field|
      value = self[field].to_s.strip
      value = value.downcase if %i[email login_uuid].include?(field)
      self[field] = value.presence
    end
  end

  def email_or_login_uuid
    return if email.present? || login_uuid.present?

    errors.add(:base, :email_or_login_uuid)
  end

  def training_current
    if trained_on > Time.zone.today
      errors.add(:trained_on, :in_future)
    elsif training_expired?
      errors.add(:trained_on, :too_old)
    end
  end

  def expiry_in_range
    if expires_at <= Time.zone.now
      errors.add(:expires_at, :in_past)
    elsif expires_at > MAX_TERM.from_now.end_of_day
      errors.add(:expires_at, :too_far)
    end
  end
end
