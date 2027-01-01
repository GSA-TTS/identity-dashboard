# What was published, word for word. It never changes, because what a person sends names the version
# and the digest of the definition they filled in. Publishing again makes the next one.
class HostedFormVersion < ApplicationRecord
  CONTENT = %w[definition acr_values prefill retention_days sign_in_again].freeze

  belongs_to :hosted_form, inverse_of: :published_versions
  belongs_to :published_by, class_name: 'User', optional: true

  validates :number, uniqueness: { scope: :hosted_form_id }

  # As the IdP takes it.
  def to_push
    slice('number', *CONTENT)
  end
end
