# A team's public keys, and which of its configurations the IdP has them for. People's phones seal
# to whatever the IdP has, so a new key isn't in use until the IdP has it.
class HostedFormKeyring
  def initialize(team)
    @team = team
  end

  # @return [Array<HostedFormKey>] the current one first
  def keys
    @keys ||= team.hosted_form_keys.in_order
  end

  def current
    keys.find { |key| key.role == 'current' }
  end

  def spare
    keys.find { |key| key.role == 'spare' }
  end

  # @return [Array<String>] the issuers that have a published form, where the IdP still has an
  #   older key
  def behind
    published_issuers.reject { |issuer| keys.all? { |key| key.issuers.include?(issuer) } }
  end

  # @return [Boolean] whether the IdP has these keys everywhere that it should
  def push
    behind.map { |issuer| push_to(issuer) }.all?(&:success?)
  end

  # @return [HostedFormsClient::Response]
  def push_to(issuer)
    halves = keys.to_h { |key| [key.role.to_sym, key.public_halves] }
    response = HostedFormsClient.new(issuer).replace_keys(current: nil, spare: nil, **halves)
    note_keys_at(issuer) if response.success?
    response
  end

  private

  attr_reader :team

  # The IdP has one team's keys for a configuration. It may have had another's, if the configuration
  # has moved.
  def note_keys_at(issuer)
    HostedFormKey.where('? = ANY(issuers)', issuer).where.not(id: keys.map(&:id)).find_each do |key|
      key.update!(issuers: key.issuers - [issuer])
    end
    keys.each { |key| key.update!(issuers: key.issuers | [issuer]) }
  end

  def published_issuers
    team.hosted_forms.includes(:service_provider, :published_versions).select(&:published?)
      .map { |form| form.service_provider.issuer }.uniq
  end
end
