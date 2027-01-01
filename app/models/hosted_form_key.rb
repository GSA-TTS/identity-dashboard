# The public halves of a key that a team made in a browser. One half is for sealing what people
# send to the team. The other is for checking what the team writes back. The private halves are in a
# file that only the team has, and this refuses them if they ever come here.
#
# What people send is sealed to both the current key and the spare, so either file opens it.
# `issuers` are the configurations that the IdP has this key for.
class HostedFormKey < ApplicationRecord
  ROLES = %w[current spare].freeze
  PARTS = %w[seal sign].freeze

  has_paper_trail on: %i[create update destroy], ignore: %i[issuers updated_at]

  belongs_to :team, foreign_key: 'group_id', inverse_of: :hosted_form_keys
  belongs_to :created_by, class_name: 'User', optional: true

  validates :role, inclusion: { in: ROLES }, uniqueness: { scope: :group_id }
  validate :public_halves_only
  validate :points_on_the_curve, if: -> { errors.empty? }
  validate :not_used_twice, if: -> { errors.empty? }

  def self.in_order
    all.sort_by { |key| ROLES.index(key.role) }
  end

  # What a file's private half names itself by, and what an envelope is addressed to.
  def kid
    JSON::JWK.new(seal).thumbprint
  end

  def public_halves
    slice(*PARTS)
  end

  private

  def public_halves_only
    return if PARTS.none? { |part| self[part].respond_to?(:key?) && self[part].key?('d') }

    errors.add(:base, :private_key)
  end

  def points_on_the_curve
    errors.add(:base, :not_a_key) if PARTS.any? { |part| !point?(self[part]) }
  end

  def point?(jwk)
    return false unless jwk.is_a?(Hash) && jwk.keys.sort == %w[crv kty x y] &&
                        jwk.values_at('kty', 'crv') == %w[EC P-256]

    JSON::JWK.new(jwk).to_key.public_key.on_curve?
  rescue StandardError
    false
  end

  # NIST SP 800-57 Part 1, 5.2: a key has one purpose. And a spare that is the same key isn't one.
  def not_used_twice
    others = HostedFormKey.where(group_id:).where.not(id:).flat_map { |key| [key.seal, key.sign] }
    points = [seal, sign, *others].map { |jwk| jwk.values_at('x', 'y') }

    errors.add(:base, :used_twice) if points.uniq.size != points.size
  end
end
