# A request for access from someone at a state or local government without a .gov address.
#
# The email is always one that Login.gov verified for the person who asked. Nobody gets access
# until a Login.gov admin approves the request and writes down how they checked it.
class AccessRequest < ApplicationRecord
  has_paper_trail on: %i[create update destroy]

  # Someone else decided on the request first, or the question was already answered
  class AlreadyDecided < StandardError; end

  UNDECIDED_STATUSES = %w[pending question_asked].freeze
  STATES = [
    'Alabama', 'Alaska', 'American Samoa', 'Arizona', 'Arkansas', 'California', 'Colorado',
    'Connecticut', 'Delaware', 'District of Columbia', 'Florida', 'Georgia', 'Guam', 'Hawaii',
    'Idaho', 'Illinois', 'Indiana', 'Iowa', 'Kansas', 'Kentucky', 'Louisiana', 'Maine',
    'Maryland', 'Massachusetts', 'Michigan', 'Minnesota', 'Mississippi', 'Missouri', 'Montana',
    'Nebraska', 'Nevada', 'New Hampshire', 'New Jersey', 'New Mexico', 'New York',
    'North Carolina', 'North Dakota', 'Northern Mariana Islands', 'Ohio', 'Oklahoma', 'Oregon',
    'Pennsylvania', 'Puerto Rico', 'Rhode Island', 'South Carolina', 'South Dakota', 'Tennessee',
    'Texas', 'U.S. Virgin Islands', 'Utah', 'Vermont', 'Virginia', 'Washington', 'West Virginia',
    'Wisconsin', 'Wyoming'
  ].freeze

  # The person who can sign in once the request is approved
  belongs_to :user, optional: true
  belongs_to :reviewer, class_name: 'User', optional: true

  enum :status, %w[pending question_asked approved declined].index_by(&:itself), validate: true

  normalizes :email, with: ->(email) { email.strip.downcase }
  normalizes :name, :job_title, :government_name, :website, with: :squish.to_proc

  validates :email, format: { with: Devise.email_regexp }
  validates :email, uniqueness: { conditions: -> { undecided } }, if: :undecided?, on: :create
  validates :name, :job_title, :government_name, :website, presence: true, length: { maximum: 200 }
  validates :state, inclusion: { in: STATES }
  validates :project, presence: true, length: { maximum: 2000 }
  validates :question, presence: true, if: :question_asked?
  validates :verification, presence: true, if: :approved?
  validates :decline_reason, presence: true, if: :declined?
  validates :question, :answer, :verification, :decline_reason, length: { maximum: 2000 }
  validate :website_is_web_address, if: :website?

  scope :undecided, -> { where(status: UNDECIDED_STATUSES) }

  # The sandbox is where anyone with a .gov address can start. The production portal doesn't let
  # partners create teams at all.
  def self.enabled?
    IdentityConfig.store.access_requests_enabled && !IdentityConfig.store.prod_like_env
  end

  def undecided?
    UNDECIDED_STATUSES.include?(status)
  end

  # @return [Boolean] false when the question is blank or too long
  def ask(question:, reviewer:)
    change_undecided { update(status: 'question_asked', question:, answer: nil, reviewer:) }
  end

  # @return [Boolean] false when the answer is blank or too long
  def reply(answer:)
    change_undecided do
      raise AlreadyDecided unless question_asked?

      errors.add(:answer, :blank) if answer.blank?
      answer.present? && update(status: 'pending', answer:)
    end
  end

  # Adds the person, who can then sign in and create a team
  # @return [Boolean] false when it doesn't say how the request was checked
  def approve(verification:, reviewer:)
    change_undecided do
      assign_attributes(status: 'approved', verification:, reviewer:, decided_at: Time.current)
      next false unless valid?

      self.user = User.find_by(email:) || User.create!(email:)
      save!
    end
  end

  # @return [Boolean] false when there's no reason
  def decline(decline_reason:, reviewer:)
    change_undecided do
      update(status: 'declined', decline_reason:, reviewer:, decided_at: Time.current)
    end
  end

  private

  # Two admins can have the same request open, so look at its status again while it's locked
  def change_undecided
    with_lock do
      raise AlreadyDecided unless undecided?

      yield
    end
  end

  def website_is_web_address
    uri = URI.parse(website)
    errors.add(:website, :invalid) unless uri.is_a?(URI::HTTP) && uri.host.to_s.include?('.')
  rescue URI::InvalidURIError
    errors.add(:website, :invalid)
  end
end
